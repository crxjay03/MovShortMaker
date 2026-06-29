# TASKS.md — FrameFlow build backlog

Status legend: `[x]` done & verified · `[~]` partial · `[ ]` not started.
This repo was built from scratch against `PRD.md`; the P0 correctness items were
implemented correctly from the start rather than patched onto legacy code.

## Phase 0 — Make it build & run
- [x] **S-1** Repo layout per PRD §11 (`frontend/src/`, `backend/`).
- [x] **S-2** `frontend/package.json` (react, react-dom, vite, typescript, lucide-react,
      @types/*), `vite.config.ts` (dev proxy `/api` → :8000), `tsconfig*.json`.
      *Verified:* `npm install && npm run build` succeeds.
- [x] **S-3** `frontend/.env.example` (`VITE_API_URL=`) and `backend/.env.example`
      (all `FRAMEFLOW_*`).
- [x] **S-4** `Dockerfile` (Node build stage → Python+FFmpeg runtime) + `docker-compose.yml`
      (volumes for `data/` and Whisper cache).
- [x] **S-5** One-server static mount points at `frontend/dist` in `main.py`.

## Phase 1 — P0 correctness fixes (PRD §9.1)
- [x] **P0-1** Honor uploaded `.srt`: `processor.process_job` parses SRT and skips
      `transcribe()` when a caption file exists. *Verified:* BYO-SRT job rendered with an
      import-guard asserting faster_whisper is never loaded.
- [x] **P0-2** Preserve real extension on chunked upload: original `filename` carried from
      `/upload-chunk` to `create_job`, suffix validated against `ALLOWED_EXTENSIONS`,
      rejected otherwise. *Verified:* `.mov` saved as `source.mov`; `.exe` → 400.
- [x] **P0-3** No public `/all-data` `StaticFiles`; extracted files served via auth-gated
      `/api/all-data/{id}/{filename}`. *Verified:* `/api/all-data` unauth → 401.
- [x] **P0-4** Single frontend entry point (`main.tsx → App.tsx → styles.css`); no
      FFmpeg.wasm path ever created.

## Phase 2 — P1 robustness (PRD §9.2)
- [x] **P1-1** Single-worker job queue with `MAX_CONCURRENT` (default 1) — `backend/worker.py`.
- [~] **P1-2** `_uploads` janitor: chunk-count check before assembly is done; TTL cleanup of
      orphan sessions is **not yet** implemented.
- [x] **P1-3** Disk-space check (~2.2× source) in `create_job` before processing.
- [x] **P1-4** Optional `VIDEO_CODEC=h264_nvenc` config path (libx264 stays default; CRF→`-cq`).
- [~] **P1-5** FFmpeg error tail surfaced to the UI (done). Dedicated per-job log file: not yet.
- [x] **P1-6** `CANVAS=2160x3840` config option (default 1080×1920).
- [ ] **P1-7** Configurable caption layout (video pinned higher / larger band).

## Phase 3 — P2 later (PRD §9.3)
- [ ] **P2-1** Resume interrupted renders. **P2-2** Soft-sub (mov_text) toggle.
      **P2-3** Translation. **P2-4** Completion webhook. **P2-5** GPU autodetect.

## Phase 4 — Verification
- [x] **V-1/V-2** Smoke + integration checks run manually (see below); all green.
- [x] **V-3** `README.md` reflects commands/env/layout.

### Verification run (2026-06-29, FFmpeg 8.1, Node 20, Python 3.13)
- health → `{ok:true, tools:{ffmpeg:true, ffprobe:true}}`
- 65 s 1280×720 source @ clip_len=30 → 3 clips, each **1080×1920 yuv420p 30fps**; ZIP built.
- Caption band luma: 244 (white text) while a cue is active, 16 (black) when none → synced.
- BYO-SRT: rendered without loading faster_whisper.
- `.mov` chunked upload → saved as `source.mov`; full job completed via the queue.
- Auth: clip/zip/all-data unauth → 401, auth → 200. No internal fields leaked in job JSON.

---

## Open questions — `TODO(owner)`
- TODO(owner): For remote deploy, what HTTPS host will run the processor (so we can set
  `VITE_API_URL` + `FRAMEFLOW_CORS_ORIGINS`)? Local-only is assumed until you answer.
- TODO(owner): Keep the "all-data library" feature, or drop it now that ZIP download exists?
  (It is currently auth-gated, so it is safe either way.)
- TODO(owner): Any caption font/branding requirement, or is Arial 56 white-on-black fine?
- TODO(owner): faster-whisper is pinned but not installed/auto-tested here (model download +
  CPU transcription is slow); install it (`pip install -r backend/requirements.txt`) to
  exercise the auto-transcription path. The BYO-SRT path is fully verified.
