# FrameFlow

Turn one long **16:9 video** (up to 3 h / ~4.5 GB) into many **vertical 9:16 clips**
for Shorts / Reels / TikTok. Each clip keeps the full 16:9 frame **uncropped** on a
1080×1920 black canvas, with **time-synced captions burned in**, an optional **logo**
watermark, **copyright-safe audio cleaning**, exported near-lossless, and downloadable
individually or as one ZIP.

It runs **locally and free** (FFmpeg + faster-whisper + Demucs) and is **GPU-accelerated**:
on an NVIDIA card it transcribes on CUDA and encodes with NVENC — dramatically faster than
the old CPU path. The browser UI can be hosted on Netlify, but the heavy processing always
runs on a real machine.

---

## How it works

```
1080 x 1920 canvas
┌───────────────────────┐
│        black          │
│ ┌───────────────────┐ │
│ │   16:9 source      │ │  scaled fit-to-width, aspect locked, centered
│ └───────────────────┘ │
│        black          │
│   CAPTIONS (synced)   │  burned via ASS, bottom (or top)
└───────────────────────┘
       ▲ optional logo overlaid top-center
```

- **Aspect locked, never cropped.** `scale=...:force_original_aspect_ratio=decrease` +
  black `pad` to 1080×1920. An optional logo is overlaid top-center, then captions are burned.
- **Captions in sync by construction.** Each clip is trimmed by input seek
  (`-ss` before `-i`), and captions are rebased to clip-local time, so audio and
  captions are cut at the same point.
- **Captions: BYO or auto.** Upload an `.srt` and it's used as-is (no transcription);
  otherwise faster-whisper transcribes and groups words into short reel-style cues.
- **Near-lossless, GPU-fast.** `lanczos`, `yuv420p`, AAC 192k, `+faststart`. Quality →
  CRF: **best = 16**, **balanced = 18**, **compact = 21**. The encoder is auto-selected:
  **h264_nvenc** (NVIDIA GPU) when available, else **libx264** at the `veryfast` preset.
  Padding + caption burn force a full re-encode, so byte-identical output is impossible;
  "Best" is visually lossless.
- **Optional logo.** Upload a small square PNG; it's scaled to ~16% width and burned at
  the top-center of every clip.
- **Copyright-safe audio (optional).** Strip background music with **Demucs** (open-source
  source separation) and/or apply a subtle pitch/tempo/EQ shift, run once on the full track
  then re-used per clip so A/V stay in sync. This *reduces* the odds of a YouTube Content ID
  match — it cannot **guarantee** zero claims, and on-screen brand logos are **not**
  auto-removed (that needs manual editing).

---

## Why not "just host it all on Netlify"?

Netlify is a static host + tiny serverless functions (short timeouts, small request
size, little temp storage). It **cannot** accept a 4 GB upload or run FFmpeg/Whisper for
the minutes-to-hours a 3-hour job needs, and in-browser FFmpeg.wasm crashes at this scale
(~2 GB WASM memory ceiling). So the architecture is split:

- **Frontend** (React/TS, Vite) → static, hostable on Netlify.
- **Backend processor** (FastAPI + FFmpeg + faster-whisper) → runs on a real machine.

Free ways to run it: (1) all-local on your PC (recommended), (2) `docker compose`,
(3) Netlify frontend + a self-hosted **HTTPS** processor (a public HTTPS page can't call
an HTTP API on another host).

---

## Prerequisites

- **FFmpeg + ffprobe** on `PATH` (`ffmpeg -version` should work). For GPU encoding, the
  build needs **NVENC** (`ffmpeg -encoders | grep nvenc`) — most full builds have it.
- **Python 3.10+**
- **Node 20+**
- **Optional — NVIDIA GPU** for fast transcription + music removal (see *GPU + audio* below).

---

## Run it locally

### Backend (terminal 1)

```bash
python -m venv .venv
# macOS/Linux:
source .venv/bin/activate
# Windows PowerShell:
#   .\.venv\Scripts\Activate.ps1

pip install -r backend/requirements.txt
cp backend/.env.example backend/.env   # then edit credentials
uvicorn backend.main:app --reload      # API on http://localhost:8000
```

#### GPU + audio (optional but recommended)

For GPU transcription and Demucs music removal:

```bash
# NVIDIA GPU build of PyTorch (Demucs) — pick the CUDA version your driver supports:
pip install torch torchaudio --index-url https://download.pytorch.org/whl/cu124
# CUDA libs for GPU Whisper + Demucs:
pip install -r backend/requirements-extra.txt
```

The backend auto-detects all of this: Whisper uses CUDA (float16) when usable and falls
back to CPU; the encoder uses `h264_nvenc` when FFmpeg reports it. No config needed.
CPU-only? A plain `pip install torch torchaudio` still enables Demucs (just slower).

### Frontend (terminal 2)

```bash
cd frontend
npm install
cp .env.example .env                    # VITE_API_URL blank = use dev proxy
npm run dev                             # UI on http://localhost:5173 (proxies /api -> :8000)
```

Sign in with the credentials from `backend/.env`
(`FRAMEFLOW_APP_USERNAME` / `FRAMEFLOW_APP_PASSWORD`, default `admin` / `password`).

### One-server production mode

```bash
cd frontend && npm run build            # outputs frontend/dist
cd ..
uvicorn backend.main:app --host 0.0.0.0 --port 8000   # serves UI + API on :8000
```

`backend/main.py` mounts `frontend/dist` at `/` when it exists.

### Docker

```bash
docker compose up --build               # http://localhost:8000
```

Override auth via env: `FRAMEFLOW_APP_USERNAME=me FRAMEFLOW_APP_PASSWORD=secret docker compose up --build`.

### Health check

```bash
curl localhost:8000/api/health          # -> {"ok": true, "tools": {"ffmpeg": true, "ffprobe": true}}
```

---

## Configuration

All backend settings are `FRAMEFLOW_*` env vars — see [`backend/.env.example`](backend/.env.example):

| Var | Default | Notes |
| --- | --- | --- |
| `FRAMEFLOW_DATA_DIR` | `data/jobs` | Per-job storage |
| `FRAMEFLOW_ALL_DATA_DIR` | `data/all_data` | "Extracted" clip library |
| `FRAMEFLOW_MAX_UPLOAD_GB` | `4.5` | Upload cap |
| `FRAMEFLOW_MAX_DURATION_HOURS` | `3` | Source duration cap |
| `FRAMEFLOW_WHISPER_MODEL` | `small` | `tiny\|base\|small\|medium\|large-v3` |
| `FRAMEFLOW_WHISPER_DEVICE` | `auto` | `auto` (GPU if usable) `\|cpu\|cuda` |
| `FRAMEFLOW_WHISPER_COMPUTE_TYPE` | _(auto)_ | blank → `float16` (cuda) / `int8` (cpu) |
| `FRAMEFLOW_WHISPER_CPU_THREADS` | `0` | CPU threads (0 = all cores) |
| `FRAMEFLOW_WHISPER_TASK` | `translate` | `translate` (English captions for any language) `\|transcribe` (original language) |
| `FRAMEFLOW_VIDEO_CODEC` | `auto` | `auto` (NVENC if present) `\|libx264\|h264_nvenc` |
| `FRAMEFLOW_X264_PRESET` | `veryfast` | libx264 preset (CPU fallback) |
| `FRAMEFLOW_NVENC_PRESET` | `p4` | NVENC preset `p1`(fast)…`p7`(slow) |
| `FRAMEFLOW_AUDIO_MODE` | `both` | `none\|tweak\|remove_music\|both` (UI overrides per job) |
| `FRAMEFLOW_DEMUCS_MODEL` | `htdemucs` | Demucs separation model |
| `FRAMEFLOW_LOGO_SCALE` | `0.16` | Logo width as fraction of canvas width |
| `FRAMEFLOW_LOGO_MARGIN` | `48` | Logo top margin (px) |
| `FRAMEFLOW_CANVAS` | `1080x1920` | `1080x1920` (contract) / `2160x3840` |
| `FRAMEFLOW_MAX_CONCURRENT` | `1` | Worker-queue concurrency |
| `FRAMEFLOW_APP_USERNAME` / `FRAMEFLOW_APP_PASSWORD` | `admin` / `password` | **Change for any non-local deploy** |
| `FRAMEFLOW_CORS_ORIGINS` | _(blank)_ | Comma-separated origins for a remote frontend |

Frontend: `VITE_API_URL` (blank → same-origin `/api`).

---

## Speed: transcription + rendering

The two slow stages were CPU transcription and CPU encoding. Both are now GPU-accelerated
and auto-detected:

- **Transcription** runs on **CUDA (float16)** when a usable NVIDIA GPU + CUDA libs are
  present — typically **5–15× faster** than CPU — and falls back to CPU `int8` (all cores)
  otherwise. Decoding is greedy (`beam_size=1`, `condition_on_previous_text=False`). The UI
  shows live progress (`Transcribing audio on GPU… 12:30 / 66:00`).
- **Rendering** auto-selects **h264_nvenc** (GPU) over `libx264`; the libx264 fallback uses
  the `veryfast` preset instead of `medium`. Either way this is a large speedup over the old
  `libx264 -preset medium` path.

Multilingual (Korean, Japanese, English, …) works via Whisper's `language=auto` detection,
or set a code (`ko`, `ja`, `en`) in the UI. By default captions are **translated to English**
regardless of the spoken language (`FRAMEFLOW_WHISPER_TASK=translate`); set it to `transcribe`
to caption in the original language instead. For best accuracy on hard languages, bump
`FRAMEFLOW_WHISPER_MODEL` to `medium`/`large-v3` (GPU makes this affordable). Or **bring your
own `.srt`** to skip transcription entirely (the SRT is always used as-is, never translated).

## Audio copyright-cleaning

Per job (UI **Audio** tab, or `FRAMEFLOW_AUDIO_MODE`):

| Mode | What it does |
| --- | --- |
| `none` | Keep the original audio. |
| `tweak` | Subtle pitch/tempo/EQ shift (fast) to perturb the audio fingerprint. |
| `remove_music` | **Demucs** isolates speech and drops background music/songs. |
| `both` (default) | Demucs music removal, then the tweak. |

Demucs runs **once** on the full track (GPU when available), and the cleaned audio is
re-used for every clip with the same input-seek, so A/V/captions stay in sync.

> **Honest limits.** This *reduces* the chance of a YouTube Content ID match; it cannot
> *guarantee* no claims. Automatic detection/removal of **on-screen brand logos** is not
> something any tool does reliably — that still needs manual editing.

## Logo watermark

Upload a small square logo (PNG/JPG/WebP) in the UI **Logo** tab. It's scaled to
`FRAMEFLOW_LOGO_SCALE` (default 16%) of the canvas width and burned at the top-center of
every clip, under the captions.

## Security

All `/api/*` routes (except `/api/health`) and **every served clip / extracted file**
require HTTP Basic auth. There is **no public static mount** for video — extracted clips
are served through the auth-gated `/api/all-data/...` route. For any deploy beyond
localhost, change the default credentials and put the processor behind HTTPS.

---

## API (prefix `/api`, Basic auth unless noted)

| Method & path | Notes |
| --- | --- |
| `GET /api/health` | No auth. Tool availability. |
| `GET /api/auth-required` | Credential check. |
| `POST /api/upload-chunk` | 5 MB chunk; carries original `filename`. |
| `POST /api/jobs` | Create job (`upload_id` or `file`); `202`. |
| `GET /api/jobs/{id}` | Poll status (every 2 s while running). |
| `DELETE /api/jobs/{id}` | Cancel. |
| `GET /api/jobs/{id}/clips` | Per-clip URLs + `zip_url` (when complete). |
| `GET /api/jobs/{id}/clips/{filename}` | One MP4. |
| `GET /api/jobs/{id}/download` | ZIP of all clips. |
| `POST /api/jobs/{id}/extract` | Copy clips into the library. |
| `GET /api/all-data` | List extracted entries. |
| `GET /api/all-data/{id}/{filename}` | One extracted MP4 (auth-gated). |

Client-facing job JSON is filtered to the contract fields only; internal paths are never
returned.

---

## Project layout

```
frameflow/
  CLAUDE.md  PRD.md  TASKS.md  README.md  netlify.toml
  Dockerfile  docker-compose.yml
  frontend/
    index.html  package.json  vite.config.ts  tsconfig.json  .env.example
    src/  main.tsx  App.tsx  api.ts  types.ts  styles.css
  backend/
    __init__.py  main.py  config.py  store.py  worker.py  processor.py  audio.py
    requirements.txt  requirements-extra.txt  .env.example
```

See `PRD.md` for the full spec and `TASKS.md` for the build backlog.
