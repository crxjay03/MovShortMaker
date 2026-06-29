# CLAUDE.md — FrameFlow project memory

You are working on **FrameFlow**: long 16:9 video → many vertical 9:16 captioned clips.
Read `PRD.md` for full detail and `TASKS.md` for the ordered work. This file is the short
list of rules you must never break.

## What this app is
React/TypeScript (Vite) frontend + FastAPI/FFmpeg/faster-whisper backend. The frontend can
be static-hosted (Netlify); the backend does the heavy processing on a real machine.
Netlify alone cannot process the video — never propose that.

## Hard invariants (do not change without an explicit task)

1. **Output is 1080×1920 (9:16).** The 16:9 source is scaled fit-to-width with aspect ratio
   locked (never cropped/stretched), padded with black, centered. Filtergraph stays:
   `scale=1080:1920:force_original_aspect_ratio=decrease:flags=lanczos,pad=1080:1920:(ow-iw)/2:(oh-ih)/2:black,ass=<clip>.ass`
   (the `.ass` is referenced by a relative path with FFmpeg run from the job dir, to avoid
   Windows drive-letter colon escaping — keep that.) The graph is built via
   `-filter_complex` so an **optional logo overlay** can sit between `pad` and `ass`
   (`pad…[bg];[logo]scale…[lg];[bg][lg]overlay=top-center[ov];[ov]ass=…[vout]`). Order is
   fixed: scale → pad → (logo) → ass. No logo ⇒ plain `scale,pad,ass`.
2. **Captions are burned and synced.** Per-clip `.ass`, every cue rebased to clip-local time
   (`caption_time − clip_start`, clamped to `[0, clip_duration]`). Audio is cut at the same
   `clip_start` via input seek (`-ss` before `-i`, `-t` duration) — keeps A/V/caption in
   sync. **Optional audio copyright-cleaning** (`audio_mode` ∈ {none,tweak,remove_music,both})
   runs ONCE on the full track (`backend/audio.py`: Demucs vocal isolation + pitch/tempo/EQ
   tweak); the cleaned full-length track is then seeked with the same `-ss/-t`, so sync is
   preserved. If cleaning is unavailable/fails it transparently falls back to source audio.
3. **Quality map:** `best=CRF16, balanced=CRF18, compact=CRF21`; `lanczos`, `yuv420p`,
   AAC 192k, `+faststart`, source fps preserved. **Encoder auto-selects** `h264_nvenc` (NVIDIA
   GPU, CRF→`-cq`) when FFmpeg reports it, else `libx264` (`veryfast` preset). `FRAMEFLOW_VIDEO_CODEC`
   forces a specific one. Whisper auto-selects CUDA(float16)→CPU(int8) fallback.
4. **Captions come from an uploaded `.srt` if provided (skip Whisper), else auto-transcribe.**
   Never ignore a supplied SRT. Auto-transcription defaults to Whisper `task=translate`
   (`FRAMEFLOW_WHISPER_TASK`), so captions are **English regardless of the spoken language**;
   `transcribe` keeps the original language. An uploaded SRT is always used verbatim.
5. **Never expose private footage without auth.** All `/api/*` (except `/api/health`) and any
   served clips require Basic auth. There is no public static mount for video; extracted
   clips are served via the auth-gated `/api/all-data/...` route. Media/download routes
   (`clips/{file}`, `download`, `all-data/{job}/{file}`) additionally accept a `?token=`
   query param holding the same base64 `user:pass` blob (`require_media_auth`) — required so
   `<video src>` and `<a download>` can stream/range-download natively (they can't send an
   Authorization header). The token is still validated; a missing/wrong token ⇒ 401.
6. **One frontend entry point:** `src/main.tsx → App.tsx → styles.css`. No FFmpeg.wasm path.
7. **Enums are fixed:** clip_duration ∈ {30,45,60,90}; quality ∈ {best,balanced,compact};
   caption_position ∈ {top,bottom}; language = `auto` or `[a-z]{2,3}`.
8. **API shape is a contract.** Client-facing job fields are exactly the `public_job()` set
   (PRD §7). Don't leak `source_path`, `zip_path`, etc.

## Repo layout
`frontend/` (Vite app, source under `frontend/src/`) and `backend/` (FastAPI).
`netlify.toml` builds only the frontend. One-server prod mounts `frontend/dist` at `/`.

## Commands

```bash
# Backend (terminal 1)
python -m venv .venv && source .venv/bin/activate   # Windows: .\.venv\Scripts\Activate.ps1
pip install -r backend/requirements.txt
uvicorn backend.main:app --reload                   # API on :8000

# Frontend (terminal 2)
cd frontend && npm install && npm run dev            # UI on :5173, proxies /api -> :8000

# One-server prod
cd frontend && npm run build
uvicorn backend.main:app --host 0.0.0.0 --port 8000  # serves UI + API on :8000

# Docker
docker compose up --build                            # http://localhost:8000

# Health
curl localhost:8000/api/health
```

Requires FFmpeg + ffprobe on PATH, Node 20+, Python 3.10+.

## Working agreement
- Pick up tasks from `TASKS.md` in order (P0 → P1 → P2). After each P0, run the matching
  acceptance check in PRD §12 and report pass/fail.
- Make small, reviewable commits referencing the task id (e.g. `P0-2: …`).
- If something needed isn't specified, add `TODO(owner): <question>` under Open Questions in
  `TASKS.md` and proceed with the safest assumption — don't stall.
- Update `README.md` whenever a command, env var, or layout changes.
