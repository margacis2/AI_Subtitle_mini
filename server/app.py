"""Optional self-hosted AI Subtitle Mini 2.0 inference server.

Supports Faster-Whisper (CTranslate2 GPU/CPU) and optional HuggingFace/CTranslate2
translation for PC, LAN, Termux, or Google Colab sessions.
"""

from __future__ import annotations

import os
import tempfile
from typing import List, Optional

from fastapi import Depends, FastAPI, File, Form, Header, HTTPException, UploadFile
from pydantic import BaseModel

app = FastAPI(title="AI Subtitle Mini 2.0 Remote Server", version="2.0.0")

API_TOKEN = os.environ.get("AISUB_API_TOKEN", "").strip()
DEFAULT_WHISPER_MODEL = os.environ.get("AISUB_WHISPER_MODEL", "small")
_whisper_cache = {}
_translator_cache = {}


def _detect_device() -> tuple[str, str]:
    try:
        import torch  # type: ignore

        if torch.cuda.is_available():
            return ("cuda", "float16")
    except Exception:
        pass
    return ("cpu", "int8")


def _verify_auth(authorization: Optional[str] = Header(default=None)) -> None:
    if not API_TOKEN:
        return
    if not authorization:
        raise HTTPException(status_code=401, detail="Missing Authorization header")
    token = authorization.replace("Bearer ", "", 1).strip()
    if token != API_TOKEN:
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


@app.get("/api/v1/health")
def health(_: None = Depends(_verify_auth)):
    device, compute_type = _detect_device()
    return {
        "status": "ok",
        "version": "2.0.0",
        "device": f"{device} ({compute_type})",
        "models": ["tiny", "base", "small", "medium", "large-v3"],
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
            detail="transformers package not installed on server for /api/v1/translate",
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
    uvicorn.run(app, host="0.0.0.0", port=port)
