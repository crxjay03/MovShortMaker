# --- Stage 1: build the frontend ---------------------------------------------
FROM node:20-slim AS frontend
WORKDIR /app/frontend
COPY frontend/package.json ./
RUN npm install
COPY frontend/ ./
RUN npm run build

# --- Stage 2: python runtime with FFmpeg -------------------------------------
FROM python:3.11-slim AS runtime
WORKDIR /app

# FFmpeg + ffprobe
RUN apt-get update \
    && apt-get install -y --no-install-recommends ffmpeg \
    && rm -rf /var/lib/apt/lists/*

COPY backend/requirements.txt ./backend/requirements.txt
RUN pip install --no-cache-dir -r backend/requirements.txt

COPY backend/ ./backend/
# Built static frontend served by the one-server prod mount.
COPY --from=frontend /app/frontend/dist ./frontend/dist

# Persisted at runtime via a volume (see docker-compose.yml).
ENV FRAMEFLOW_DATA_DIR=/app/data/jobs \
    FRAMEFLOW_ALL_DATA_DIR=/app/data/all_data

EXPOSE 8000
CMD ["uvicorn", "backend.main:app", "--host", "0.0.0.0", "--port", "8000"]
