# AI Subtitle Mini 2.0 — User-Hosted Server Setup Guide

AI Subtitle Mini 2.0 works **100% offline locally** on Android. If you optionally want faster GPU transcription or larger Whisper models (`medium` / `large-v3`), you can connect the app to your own server on a PC, Termux, LAN workstation, or a Google Colab GPU session.

---

## Option 1: PC / Linux / Windows Workstation (LAN)

1. Install Python 3.10+ and create a virtual environment:
   ```bash
   cd server
   python -m venv .venv
   # Windows: .venv\Scripts\activate
   # Linux/macOS: source .venv/bin/activate
   pip install -r requirements.txt
   ```
2. (Optional) Set a secret bearer token so only your phone can access the server:
   ```bash
   export AISUB_API_TOKEN="choose-a-strong-token"
   ```
3. Start the server:
   ```bash
   python app.py
   ```
4. Find your PC's LAN IP (`ipconfig` on Windows, `ip addr` on Linux) — e.g. `http://192.168.1.42` with port `8000`.
5. In AI Subtitle Mini 2.0 → **Cloud & Server Settings** → Add **User Server** → set URL, port `8000`, your bearer token, and tap **Test Connection**.

---

## Option 2: Termux on Another Android Device or Localhost

1. Inside Termux:
   ```bash
   pkg update && pkg install python clang cmake ffmpeg
   pip install fastapi uvicorn python-multipart faster-whisper pydantic
   ```
2. Copy `server/app.py` and run:
   ```bash
   AISUB_WHISPER_MODEL=tiny python app.py
   ```
3. Connect to `http://127.0.0.1` (port `8000`) if running on the same phone, or its LAN IP.

---

## Option 3: Google Colab GPU Session (Temporary Endpoint)

> **Important Note**: Google Colab notebooks do **not** provide a permanent public URL. Each time your Colab runtime restarts, you must re-run the server cell and paste the new tunnel URL into AI Subtitle Mini 2.0.

In a Colab notebook with GPU runtime enabled:
```python
!pip install -q fastapi uvicorn python-multipart faster-whisper pyngrok
```
Write `app.py` (from `server/app.py`), start uvicorn in the background on port `8000`, and expose it with `cloudflared` or `ngrok`:
```python
!nohup uvicorn app:app --host 0.0.0.0 --port 8000 &
# Example with Cloudflare quick tunnel (no account required):
!wget -q https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64 -O cloudflared
!chmod +x cloudflared
!./cloudflared tunnel --url http://localhost:8000
```
Copy the printed `https://*.trycloudflare.com` URL into **Cloud & Server Settings** (leave Port empty for HTTPS 443), set `AISUB_API_TOKEN` before launching uvicorn, and test the connection.

> **Termux Note**: On some Android Termux environments, `ctranslate2` / `faster-whisper` prebuilt wheels may not be available on PyPI for Bionic libc. If `pip install faster-whisper` fails to compile `ctranslate2`, use Termux `tur-repo` or run the server on a Linux/Windows PC or Colab session instead.

---

## API Protocol (v2.0)

| Endpoint | Method | Description |
| :--- | :--- | :--- |
| `/health` or `/api/v1/health` | `GET` | Health status, device accelerator, loaded/available models |
| `/v1/capabilities` | `GET` | Async job support, SSE support, models, translation capability |
| `/v1/jobs` | `POST` | Multipart media upload; creates async job and returns `job_id` |
| `/v1/jobs/{job_id}` | `GET` | Real server-side job status, progress `[0..1]`, and result segments |
| `/v1/jobs/{job_id}/events` | `GET` | Server-Sent Events (SSE) stream of job progress updates |
| `/v1/jobs/{job_id}/cancel` | `POST` | Cooperative cancellation of running/queued remote job |
| `/v1/translate` or `/api/v1/translate` | `POST` | Batch text translation (`texts`, `source_lang`, `target_lang`) |
| `/v1/audio/transcriptions` | `POST` | OpenAI-compatible multipart transcription endpoint |

