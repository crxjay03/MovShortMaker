# FrameFlow — Product Requirements Document (PRD)

**Owner:** Jayesh · **Version:** 1.0 · This document is the source of truth — build to it.

> Do not change the video/caption maths in §5 or the API contract in §7 unless a task
> explicitly says so — the rest of the system depends on them being exact.

## 1. One-line summary
FrameFlow turns one long 16:9 video (up to 3 hours / ~4.5 GB) into many vertical 9:16 clips
for Shorts / Reels / TikTok. Each clip keeps the full 16:9 frame (uncropped, aspect locked)
centered on a 1080×1920 black canvas, with time-synced captions burned into the black area,
exported at near-lossless quality, and downloadable individually or as one ZIP. Runs locally
for free; the UI can be hosted on Netlify but heavy processing runs on a real machine.

## 2. Problem statement
Creators have long 16:9 recordings (podcasts, webinars, lectures) and need many short
vertical captioned clips. Paid tools are subscription-based and upload private footage to
third parties. FrameFlow does the work locally with FFmpeg + faster-whisper.

## 3. Goals / Non-goals / Success criteria

### 3.1 Goals
1. Accept a 16:9 source up to 3 h / 4.5 GB without crashing the browser (chunked upload).
2. Produce 9:16 (1080×1920) clips with the source **fit, not cropped**, aspect locked, on black.
3. Burn captions into the black band, synced to each clip's audio.
4. Cut the timeline into 30/45/60/90 s clips and deliver all in one batch (per-file + ZIP).
5. Keep quality as close to source as possible (near-lossless re-encode).
6. Run free and local; optionally host the UI on Netlify with the processor elsewhere.

### 3.2 Non-goals (v1)
No always-on cloud processing of multi-GB video; no in-browser FFmpeg.wasm full-file path;
no multi-user accounts/billing (single Basic-auth login); no content-aware "best moment"
detection; no mobile-native app.

### 3.3 Success criteria
- A 60-minute 1080p MP4 yields N≈ceil(3600/clip_len) clips, each 1080×1920, black bg, full
  frame visible, captions synced within ±0.3 s.
- Works for `.mp4 .mov .mkv .webm .m4v`.
- Provided `.srt` is honored (no re-transcription); auto-transcription works when no SRT.
- `npm run build` + `uvicorn backend.main:app` serves the whole app on one port.
- `docker compose up --build` runs the same app.

## 4. Users & core user stories
Primary user: a solo creator/editor running FrameFlow on their own Windows/Linux machine.
Stories: upload 2-hour video without browser OOM (chunked); whole frame on black (uncropped);
captions burned + synced; BYO `.srt` or auto-transcribe; pick clip length + quality; download
all as one ZIP; cancel a running job and recover after restart; live progress + ETA per stage.

## 5. Core processing logic — DO NOT change the maths without a task

### 5.1 Canvas & layout
- Output canvas: **1080 × 1920** (9:16). v1 contract.
- The 16:9 source is scaled to fit inside the canvas with aspect ratio preserved (touches
  left/right edges at 1080 wide, black bands top & bottom), padded to 1080×1920 with black,
  centered.
- Captions are drawn in the black region (bottom by default; top optional).

### 5.2 Exact FFmpeg per-clip command (canonical)
Trim by **input seek** (`-ss` before `-i`, `-t` for duration) so deep clips stay fast and
output PTS starts at 0 (keeps burned captions aligned). Filtergraph:
```
scale=1080:1920:force_original_aspect_ratio=decrease:flags=lanczos,
pad=1080:1920:(ow-iw)/2:(oh-ih)/2:black,
ass=<clip>.ass
```
Encode:
```
-c:v libx264 -preset medium -crf {16|18|21} -pix_fmt yuv420p
-c:a aac -b:a 192k -ar 48000
-movflags +faststart -map_metadata 0
```
Quality → CRF: best=16, balanced=18, compact=21. `lanczos` scaling. libx264 default; NVENC is
P1, never default. Source fps preserved (no `-r`). Padding + caption burn force a full
re-encode, so byte-identical output is impossible; CRF 16 is intended visually lossless.

> Implementation note: the `.ass` is referenced by a **relative** path with FFmpeg's working
> directory set to the job dir, to avoid Windows drive-letter colon escaping in the
> filtergraph. The maths is unchanged.

### 5.3 Captions / subtitles logic
**(A) User-supplied `.srt`** — if a caption file is uploaded, use it as-is and skip Whisper
entirely. Parse SRT → internal `Caption` list.

**(B) Auto-transcribe** — `faster-whisper` (model from config, default `small`),
`word_timestamps=True`, `vad_filter=True`. Words grouped into reel-style cues:
- flush a cue when: ≥ 8 words OR > 44 chars OR gap > 0.65 s OR span > 3.4 s,
- also flush on sentence-ending punctuation (`. ! ? ।`) once the cue has ≥ 3 words.

**Rendering & sync (both sources):** per-clip `.ass`, every cue rebased to clip-local 0
(`relative = caption_time − clip_start`, clamped to `[0, clip_duration]`). ASS style: PlayRes
1080×1920, Arial 56, white `&H00FFFFFF`, Outline=4, BorderStyle=1, Alignment 2 (bottom) or 8
(top), MarginV 185, MarginL/R 72.

### 5.4 Segmenting
`total_clips = ceil(duration / clip_duration)`. Clip i starts at `i * clip_duration`, lasts
`min(clip_duration, duration − start)`. All clips in one job. Names:
`{safe_stem}_short_{NNN}.mp4`; ZIP `{safe_stem}_shorts.zip` (`ZIP_STORED`).

## 6. Architecture decision (Netlify)
Netlify is static + tiny serverless (short timeout, small request, little temp storage). It
cannot accept a 4 GB upload or run FFmpeg/Whisper for minutes-to-hours. FFmpeg.wasm copies
the input into ~2 GB WASM memory and crashes at scale. So: **Frontend** (static, Netlify-able)
+ **Backend processor** (FastAPI + FFmpeg + faster-whisper, on a real machine). A public HTTPS
frontend must talk to the processor over HTTPS.

## 7. API contract (FastAPI, prefix `/api`, HTTP Basic auth unless noted)
Job JSON returned to clients is filtered by `public_job()` to: `id, filename, status, message,
progress, created_at, duration, clip_duration, completed_clips, total_clips, clips[], zip_url,
error`. Internal-only (never returned): `source_path, source_size, language, quality,
caption_position, caption_file, zip_path, updated_at`.

`Clip` = `{ index, filename, start(sec), duration(sec), download_url }`

- **GET `/api/health`** — no auth → `{ ok, tools: { ffmpeg, ffprobe } }`.
- **GET `/api/auth-required`** — auth → `200 {ok:true}` or `401` (`WWW-Authenticate: Basic`).
- **POST `/api/upload-chunk`** — auth, multipart: `chunk`, `upload_id`, `chunk_index`,
  `total_chunks`, `filename`. Writes `_uploads/{upload_id}/chunk_{index:06d}`.
- **POST `/api/jobs`** — auth, multipart → `202`. `upload_id` or `file`; optional
  `caption_file` (.srt); `clip_duration` ∈ {30,45,60,90}; `language` auto/`[a-z]{2,3}`;
  `quality` ∈ {best,balanced,compact}; `caption_position` ∈ {top,bottom}. Validates tools,
  enums, extension, disk space. Errors: 400/413/503/507.
- **GET `/api/jobs/{id}`** — auth → public job (poll every 2 s). Status machine & progress:
  `uploaded`(1) → `probing`(2) → `transcribing`(7→~28) → `rendering`(30→93) →
  `packaging`(95) → `complete`(100); terminal: `failed`, `cancelled`.
- **DELETE `/api/jobs/{id}`** — auth → `202` (cancel via Event).
- **Downloads (auth):** `GET .../clips`, `GET .../clips/{filename}`, `GET .../download` (ZIP).
- **Extract/library (auth):** `POST .../extract`, `GET /api/all-data`,
  `GET /api/all-data/{id}/{filename}`.
- **Static:** `/` → `frontend/dist` (when present). No public video mount.

## 8. Data model, storage & lifecycle
Per job: `data/jobs/{id}/` with `job.json` (atomic write), `source.{ext}`, `captions.srt`
(if uploaded), `transcript.json`, `captions/captions_{NNN}.ass`, `clips/{stem}_short_{NNN}.mp4`,
`{stem}_shorts.zip`. Transient `data/jobs/_uploads/{upload_id}/chunk_*`. Extracted copies in
`data/all_data/{id}/*.mp4`.

`JobStore` (`store.py`): file-backed, thread-safe (`RLock`), atomic writes, `public_job()`
filter, `TERMINAL_STATUSES = {complete, failed, cancelled}`.

**Concurrency:** single in-process worker queue with `MAX_CONCURRENT` (default 1).
**Crash recovery:** on startup, any non-terminal job → `failed` ("server restarted;
re-upload").

## 9. Current-state audit
This build was created from scratch against this PRD. The P0 items below were implemented
correctly from the start (no legacy code existed to fix):
- **P0-1** Honor uploaded SRT (skip Whisper). ✅
- **P0-2** Preserve real file extension on chunked upload; validate against allowed set. ✅
- **P0-3** No public `/all-data` mount; extracted files served via auth-gated route. ✅
- **P0-4** Single TS entry point (`main.tsx → App.tsx → styles.css`); no FFmpeg.wasm. ✅
- **Scaffolding** (package.json, vite/ts config, env examples, Dockerfile, compose). ✅

P1 (partly done / future): single-worker queue (done), `_uploads` janitor, pre-assembly disk
check, NVENC path (config-gated), per-job log file, 2160×3840 canvas (config-gated),
configurable caption layout.

## 10. Configuration (env) — see backend/.env.example
`FRAMEFLOW_*`: DATA_DIR, ALL_DATA_DIR, MAX_UPLOAD_GB=4.5, MAX_DURATION_HOURS=3,
WHISPER_MODEL=small, WHISPER_DEVICE=cpu, WHISPER_COMPUTE_TYPE=int8, VIDEO_CODEC=libx264,
CANVAS=1080x1920, MAX_CONCURRENT=1, CORS_ORIGINS, APP_USERNAME=admin, APP_PASSWORD=password.
Frontend: `VITE_API_URL` (blank → same-origin `/api`).

## 11. Repository layout
```
frameflow/
  CLAUDE.md  PRD.md  TASKS.md  README.md  netlify.toml
  Dockerfile  docker-compose.yml
  frontend/  index.html package.json vite.config.ts tsconfig.json .env.example
             src/ main.tsx App.tsx api.ts types.ts styles.css vite-env.d.ts
  backend/   __init__.py main.py config.py store.py worker.py processor.py
             requirements.txt .env.example
```

## 12. Acceptance criteria & test plan
- **Smoke:** health → ok:true; 90 s 1080p MP4 @ clip_len=30 → 3 clips, each 1080×1920, full
  source visible (black bands), playable; captions in lower band within ±0.3 s.
- **BYO-SRT:** upload + matching `.srt` → Whisper not invoked; captions match SRT.
- **Formats:** `.mov/.mkv/.webm/.m4v` saved with correct extension; job completes.
- **Security:** without auth, `/all-data/...` and all `/api/...` (except health) → 401.
- **Batch + ZIP:** complete job exposes per-clip URLs + `zip_url`; ZIP has all clips.
- **Lifecycle:** DELETE mid-render → cancelled; restart mid-job → failed with re-upload msg.
- **Build/run:** `npm run build` succeeds; uvicorn serves UI+API on one port; docker compose
  reproduces it.
- **Quality:** best → CRF 16; output fps == source fps; no visible banding.
