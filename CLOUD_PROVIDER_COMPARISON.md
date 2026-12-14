# Cloud & Browser Transcription Provider Comparison

All providers listed below are integrated into `CloudTranscriptionProvider.registry` ([cloud_transcription_providers.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/domain/services/cloud_transcription_providers.dart)) and accessible from **Cloud & Browser Transcription** (`/colab`). None of them upload media automatically from AI Subtitle Mini.

| Provider | Type | Official URL | HTTP Check | Processing Method | Inputs | Outputs | Registration | Free-Tier Limits & Privacy |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Google Colab** | Cloud Notebook | https://colab.research.google.com/github/margacis2/AI_Subtitle_mini/blob/main/colab/AI_Subtitle_Mini_2_Colab.ipynb | Reachable | Cloud GPU/CPU (`faster-whisper`) | MP4, MKV, AVI, MOV, WEBM, MP3, WAV, M4A, AAC, FLAC, OGG | SRT, VTT | Google Account | GPU availability & session duration depend on Google quotas; default 300 MB upload limit. Media uploaded to Colab runtime. |
| **Kaggle Notebooks** | Cloud Notebook | https://www.kaggle.com/code | Reachable | Cloud GPU/CPU (`faster-whisper` via `kaggle/AI_Subtitle_Mini_2_Kaggle.ipynb`) | MP4, MKV, AVI, MOV, WEBM, MP3, WAV, M4A, AAC, FLAC, OGG | SRT, VTT | Verified Kaggle Account | Weekly free GPU quota & idle session timeouts apply. Upload media to a private Kaggle Dataset. |
| **EarScribe** | External Browser | https://earscribe.app/ | HTTP 200 | In-browser WebGPU / WASM Whisper | Audio & Video | SRT, VTT, JSON, TXT | No | Up to 1 GB file; duration bounded by browser RAM/GPU. Client-side processing. |
| **Whisper Web** | External Browser | https://whisperweb.dev/ | HTTP 200 | In-browser WASM Whisper (optional paid cloud tier) | Audio & Video | SRT, VTT, TXT, JSON | No (local mode) | Free local browser mode capped at 200 MB / 30 min per file. Cloud tier is paid/limited. |
| **Whisper Online** | External Browser | https://whisper.niclasberger.de/ | HTTP 200 | In-browser WASM Whisper | Audio & Video | SRT, VTT, TXT | No | Bounded by browser memory & device CPU/WebGPU. Client-side execution. |
| **SoundTools** | External Browser | https://soundtools.io/speech-to-text/ | HTTP 403 (bot filter to `curl`; opens in browser) | In-browser Transformers.js / WASM Whisper | Audio & Video | SRT, TXT | No | Best for short-to-medium clips due to browser memory limits. Client-side execution. |
