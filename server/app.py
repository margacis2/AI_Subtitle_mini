"""Optional self-hosted AI Subtitle Mini 2.0 inference server.

Supports Faster-Whisper (CTranslate2 GPU/CPU) and optional HuggingFace/CTranslate2
translation for Windows, Linux, Termux (CPU), or Google Colab temporary sessions.
"""

from __future__ import annotations

import asyncio
import hmac
import json
import os
import tempfile
import threading
import time
import uuid
from typing import Any, Dict, List, Optional

from fastapi import Depends, FastAPI, File, Form, Header, HTTPException, UploadFile
from fastapi.responses import StreamingResponse
from pydantic import BaseModel

app = FastAPI(title="AI Subtitle Mini 2.0.4 Remote Server", version="2.0.4")

API_TOKEN = os.environ.get("AISUB_API_TOKEN", "").strip()
BIND_HOST = os.environ.get("AISUB_HOST", "0.0.0.0").strip()
ALLOW_UNAUTHENTICATED = (
    os.environ.get("AISUB_ALLOW_UNAUTHENTICATED", "").strip() == "1"
)
DEFAULT_WHISPER_MODEL = os.environ.get("AISUB_WHISPER_MODEL", "small")
_whisper_cache: Dict[str, Any] = {}
_translator_cache: Dict[str, Any] = {}
_jobs: Dict[str, Dict[str, Any]] = {}
_jobs_lock = threading.Lock()


def _detect_device() -> tuple[str, str]:
    try:
        import torch  # type: ignore

        if torch.cuda.is_available():
            return ("cuda", "float16")
    except Exception:
        pass
    return ("cpu", "int8")


def _is_localhost_bind(host: str) -> bool:
    return host in ("127.0.0.1", "localhost", "::1")


def _verify_auth(authorization: Optional[str] = Header(default=None)) -> None:
    if not API_TOKEN:
        if _is_localhost_bind(BIND_HOST) or ALLOW_UNAUTHENTICATED:
            return
        raise HTTPException(
            status_code=503,
            detail=(
                "AISUB_API_TOKEN is required when binding to a non-localhost interface. "
                "Configure AISUB_API_TOKEN or bind to 127.0.0.1 (or explicitly set "
                "AISUB_ALLOW_UNAUTHENTICATED=1 for trusted LAN testing)."
            ),
        )
    if not authorization or not authorization.startswith("Bearer "):
        raise HTTPException(status_code=401, detail="Missing Bearer Authorization header")
    token = authorization[len("Bearer ") :].strip()
    if not hmac.compare_digest(token, API_TOKEN):
        raise HTTPException(status_code=403, detail="Invalid authentication token")


def _get_whisper_model(model_name: str):
    from faster_whisper import WhisperModel  # type: ignore

    key = model_name or DEFAULT_WHISPER_MODEL
    if key not in _whisper_cache:
        device, compute_type = _detect_device()
        _whisper_cache[key] = WhisperModel(key, device=device, compute_type=compute_type)
    return _whisper_cache[key]


class TranslateRequest(BaseModel):
    texts: List[str]
    source_lang: str = "auto"
    target_lang: str = "en"
    model: str = "default"


@app.get("/health")
@app.get("/api/v1/health")
def health(_: None = Depends(_verify_auth)):
    device, compute_type = _detect_device()
    return {
        "status": "ok",
        "version": "2.0.0",
        "device": f"{device} ({compute_type})",
        "models": ["tiny", "base", "small", "medium", "large-v3"],
    }


@app.get("/v1/capabilities")
def capabilities(_: None = Depends(_verify_auth)):
    device, compute_type = _detect_device()
    translation_available = False
    try:
        import transformers  # type: ignore # noqa: F401

        translation_available = True
    except Exception:
        translation_available = False

    return {
        "version": "2.0.0",
        "device": f"{device} ({compute_type})",
        "async_jobs": True,
        "sse_events": True,
        "transcription_models": ["tiny", "base", "small", "medium", "large-v3"],
        "translation_supported": translation_available,
        "max_upload_mb": 2048,
    }


@app.get("/v1/models")
def list_models(_: None = Depends(_verify_auth)):
    return {
        "object": "list",
        "data": [
            {"id": m, "object": "model"}
            for m in ["tiny", "base", "small", "medium", "large-v3"]
        ],
    }


def _run_transcription_job(job_id: str, tmp_path: str, model: str, language: Optional[str]) -> None:
    try:
        with _jobs_lock:
            _jobs[job_id]["status"] = "transcribing"
            _jobs[job_id]["message"] = f"Loading Whisper ({model})..."

        whisper = _get_whisper_model(model)
        lang_arg = None if (not language or language == "auto") else language
        segments_iter, info = whisper.transcribe(
            tmp_path,
            language=lang_arg,
            vad_filter=True,
        )

        duration = float(getattr(info, "duration", 0.0) or 0.0)
        segments: List[Dict[str, Any]] = []
        full_text_parts: List[str] = []

        for seg in segments_iter:
            with _jobs_lock:
                if _jobs[job_id].get("cancel_requested"):
                    _jobs[job_id]["status"] = "cancelled"
                    _jobs[job_id]["message"] = "Cancelled by client"
                    return

            text = seg.text.strip()
            if not text:
                continue
            full_text_parts.append(text)
            segments.append(
                {
                    "start": seg.start,
                    "end": seg.end,
                    "start_ms": int(round(seg.start * 1000)),
                    "end_ms": int(round(seg.end * 1000)),
                    "text": text,
                }
            )
            progress = min(0.99, (seg.end / duration)) if duration > 0 else 0.5
            with _jobs_lock:
                _jobs[job_id]["progress"] = round(progress, 4)
                _jobs[job_id]["segments_count"] = len(segments)
                _jobs[job_id]["message"] = f"Transcribed {len(segments)} segments..."

        with _jobs_lock:
            _jobs[job_id]["status"] = "completed"
            _jobs[job_id]["progress"] = 1.0
            _jobs[job_id]["message"] = "Completed"
            _jobs[job_id]["result"] = {
                "language": getattr(info, "language", lang_arg or "auto"),
                "text": " ".join(full_text_parts),
                "segments": segments,
            }
    except Exception as exc:
        with _jobs_lock:
            _jobs[job_id]["status"] = "failed"
            _jobs[job_id]["error"] = str(exc)
            _jobs[job_id]["message"] = f"Failed: {exc}"
    finally:
        if tmp_path and os.path.exists(tmp_path):
            try:
                os.remove(tmp_path)
            except OSError:
                pass


@app.post("/v1/jobs")
async def create_job(
    file: UploadFile = File(...),
    model: str = Form(default=DEFAULT_WHISPER_MODEL),
    language: Optional[str] = Form(default=None),
    _: None = Depends(_verify_auth),
):
    suffix = os.path.splitext(file.filename or "audio.wav")[1] or ".wav"
    with tempfile.NamedTemporaryFile(delete=False, suffix=suffix) as tmp:
        tmp_path = tmp.name
        while True:
            chunk = await file.read(1024 * 1024)
            if not chunk:
                break
            tmp.write(chunk)

    job_id = str(uuid.uuid4())
    with _jobs_lock:
        _jobs[job_id] = {
            "job_id": job_id,
            "status": "queued",
            "progress": 0.0,
            "segments_count": 0,
            "message": "Queued on server",
            "cancel_requested": False,
            "created_at": time.time(),
            "result": None,
            "error": None,
        }

    worker = threading.Thread(
        target=_run_transcription_job,
        args=(job_id, tmp_path, model, language),
        daemon=True,
    )
    worker.start()

    return {"job_id": job_id, "status": "queued"}


@app.get("/v1/jobs/{job_id}")
def get_job(job_id: str, _: None = Depends(_verify_auth)):
    with _jobs_lock:
        job = _jobs.get(job_id)
        if not job:
            raise HTTPException(status_code=404, detail="Job not found")
        return dict(job)


@app.get("/v1/jobs/{job_id}/events")
async def stream_job_events(job_id: str, _: None = Depends(_verify_auth)):
    with _jobs_lock:
        if job_id not in _jobs:
            raise HTTPException(status_code=404, detail="Job not found")

    async def event_gen():
        last_payload = None
        while True:
            with _jobs_lock:
                job = dict(_jobs[job_id])
            payload = json.dumps(
                {
                    "job_id": job["job_id"],
                    "status": job["status"],
                    "progress": job["progress"],
                    "segments_count": job["segments_count"],
                    "message": job["message"],
                    "error": job["error"],
                }
            )
            if payload != last_payload:
                yield f"data: {payload}\n\n"
                last_payload = payload
            if job["status"] in ("completed", "failed", "cancelled"):
                break
            await asyncio.sleep(0.5)

    return StreamingResponse(event_gen(), media_type="text/event-stream")


@app.post("/v1/jobs/{job_id}/cancel")
def cancel_job(job_id: str, _: None = Depends(_verify_auth)):
    with _jobs_lock:
        job = _jobs.get(job_id)
        if not job:
            raise HTTPException(status_code=404, detail="Job not found")
        job["cancel_requested"] = True
        if job["status"] == "queued":
            job["status"] = "cancelled"
        return {"job_id": job_id, "status": job["status"], "cancel_requested": True}


@app.post("/api/v1/transcribe")
@app.post("/v1/audio/transcriptions")
async def transcribe(
    file: UploadFile = File(...),
    model: str = Form(default=DEFAULT_WHISPER_MODEL),
    language: Optional[str] = Form(default=None),
    _: None = Depends(_verify_auth),
):
    suffix = os.path.splitext(file.filename or "audio.wav")[1] or ".wav"
    tmp_path = None
    try:
        with tempfile.NamedTemporaryFile(delete=False, suffix=suffix) as tmp:
            tmp_path = tmp.name
            while True:
                chunk = await file.read(1024 * 1024)
                if not chunk:
                    break
                tmp.write(chunk)

        whisper = _get_whisper_model(model)
        lang_arg = None if (not language or language == "auto") else language
        segments_iter, info = whisper.transcribe(
            tmp_path,
            language=lang_arg,
            vad_filter=True,
        )

        segments = []
        full_text_parts = []
        for seg in segments_iter:
            text = seg.text.strip()
            if not text:
                continue
            full_text_parts.append(text)
            segments.append(
                {
                    "start": seg.start,
                    "end": seg.end,
                    "start_ms": int(round(seg.start * 1000)),
                    "end_ms": int(round(seg.end * 1000)),
                    "text": text,
                }
            )

        return {
            "language": getattr(info, "language", lang_arg or "auto"),
            "text": " ".join(full_text_parts),
            "segments": segments,
        }
    finally:
        if tmp_path and os.path.exists(tmp_path):
            try:
                os.remove(tmp_path)
            except OSError:
                pass


@app.post("/v1/translate")
@app.post("/api/v1/translate")
def translate(req: TranslateRequest, _: None = Depends(_verify_auth)):
    if not req.texts:
        return {"translations": []}
    if req.source_lang == req.target_lang:
        return {"translations": req.texts}

    try:
        from transformers import pipeline  # type: ignore
    except ImportError as exc:
        raise HTTPException(
            status_code=501,
            detail="transformers package not installed on server for /v1/translate",
        ) from exc

    model_id = (
        req.model
        if req.model and req.model != "default"
        else f"Helsinki-NLP/opus-mt-{req.source_lang}-{req.target_lang}"
    )
    if model_id not in _translator_cache:
        device, _ = _detect_device()
        _translator_cache[model_id] = pipeline(
            "translation",
            model=model_id,
            device=0 if device == "cuda" else -1,
        )

    translator = _translator_cache[model_id]
    outputs = translator(req.texts, batch_size=8)
    translated = [item.get("translation_text", "") for item in outputs]
    return {"translations": translated}


if __name__ == "__main__":
    import uvicorn

    port = int(os.environ.get("PORT", "8000"))
    if not API_TOKEN and not _is_localhost_bind(BIND_HOST) and not ALLOW_UNAUTHENTICATED:
        print(
            "[WARNING] Binding to "
            f"{BIND_HOST}:{port} without AISUB_API_TOKEN. "
            "Protected endpoints will reject requests (HTTP 503) until AISUB_API_TOKEN is set "
            "or AISUB_HOST=127.0.0.1 is used."
        )
    uvicorn.run(app, host=BIND_HOST, port=port)
