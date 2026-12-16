# Privacy Policy — AI Subtitle Mini

**Effective Date:** December 16, 2026  
**Application:** AI Subtitle Mini (Android / Cross-platform source)  
**Maintainer:** `@margacis2`  
**Repository:** [https://github.com/margacis2/AI_Subtitle_mini](https://github.com/margacis2/AI_Subtitle_mini)

---

## 1. Overview & Local-First Design

AI Subtitle Mini is an open-source, local-first subtitle creation, translation, and editing application. We do **not** require user accounts, do **not** run third-party advertising networks, and do **not** embed analytics, telemetry, or crash-tracking SDKs.

By default (**Local AI mode**), audio extraction, Whisper speech-to-text transcription, and offline neural subtitle translation run **entirely on your device**. Your video and audio files do not leave your device unless you explicitly choose a remote server, cloud API, or external cloud/browser transcription workflow.

---

## 2. Information Stored on Your Device

All application state is stored locally on your device:

- **Projects, Subtitle Cues & Processing History:** Stored in a local SQLite database (`sqflite`), including file references (paths or Android Storage Access Framework content URIs), subtitle cues, formatting settings, and measured processing statistics.
- **Preferences & Settings:** Stored locally in `SharedPreferences` (theme brightness, Liquid Glass toggle, haptic preference, app language, performance profile, update notification suppression, and online translation privacy acknowledgment).
- **Downloaded AI Models & Language Packs:** Whisper GGML/GGUF models and ONNX translation models/tokenizers are saved locally so inference works offline.
- **Optional Remote Credentials:** If you configure an API key or bearer token for a user-hosted server or Cloud API endpoint, that secret is stored on Android using Android Keystore-backed encrypted storage (`SecureStorageService`), separate from normal logs and UI displays.

We have no access to any data stored locally on your device.

---

## 3. Network Requests & Third-Party Services

The app uses internet access only for the specific features below:

### A. AI Model & Language Pack Downloads
When you explicitly choose to download a Whisper speech recognition model or an offline neural translation pack (OPUS-MT / NLLB-200), the app downloads model weights and tokenizer metadata directly from **Hugging Face** (`https://huggingface.co`). Hugging Face receives standard HTTP request metadata (such as your IP address and requested file path) subject to Hugging Face's Privacy Policy.

### B. Daily GitHub Release Update Check
When internet access is available, the app checks GitHub Releases at most once every 24 hours via:
- `https://api.github.com/repos/margacis2/AI_Subtitle_mini/releases/latest`

No personal files, device identifiers, or media metadata are included in this request. GitHub receives standard HTTP request headers (such as IP address and `User-Agent`). You can disable automatic daily update prompts at any time via the **"Don't show again"** checkbox in the update dialog or via **Settings → About & Updates → Daily GitHub Update Popups**.

### C. Optional Free Online Subtitle Translation
If you explicitly choose online subtitle translation (after acknowledging the in-app privacy prompt), the app sends **only the subtitle text strings** — **never audio or video files** — to the provider you select:
- Google Translate public GTX endpoint (`translate.googleapis.com`)
- MyMemory Free Public API (`api.mymemory.translated.net`)
- A custom or public **LibreTranslate** server URL configured by you

Any text you submit to these third-party services is processed according to their respective privacy policies.

### D. Optional Self-Hosted Server or Custom Cloud API
If you configure and select a remote **User-Hosted Server** (such as `server/app.py` running on your PC, Termux, LAN device, or private GPU server) or an **OpenAI-compatible Cloud API**, the app uploads extracted audio and/or subtitle text solely to the endpoint URL you configured, only when you start a remote job or click Test Connection.

### E. Optional External Browser Workflows (Colab, Kaggle & Browser Tools)
In **Cloud Transcription**, selecting providers such as **Google Colab**, **Kaggle Notebooks**, **EarScribe**, **Whisper Web**, **Whisper Online**, or **SoundTools** opens their official `https://` website in your device's external web browser.
- AI Subtitle Mini **never** automatically uploads your files to those websites.
- Any media you choose to upload inside your browser is governed exclusively by that provider's terms and privacy policy.

---

## 4. Android Permissions Explained

Depending on your Android version and actions inside the app, the APK requests only functional permissions declared in `AndroidManifest.xml`:

- **Network (`INTERNET`, `ACCESS_NETWORK_STATE`):** Used for model downloads, GitHub update checks, optional online translation, and user-configured server inference.
- **Media & Document Access (`READ_MEDIA_VIDEO`, `READ_MEDIA_AUDIO`, legacy `READ_EXTERNAL_STORAGE` / `WRITE_EXTERNAL_STORAGE` on older Android versions, and Android Storage Access Framework `ACTION_OPEN_DOCUMENT` / `ACTION_OPEN_DOCUMENT_TREE`):** Used strictly to let you browse, select, and transcribe your own media/subtitle files and save exported `.srt`, `.vtt`, `.ass`, or `.txt` files to user-selected folders or Downloads.
- **Background Execution & Status (`FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_DATA_SYNC`, `POST_NOTIFICATIONS`, `WAKE_LOCK`):** Used to keep active transcriptions or model downloads running reliably without system interruption and display progress notifications.

---

## 5. Logs, Credentials & Security

- Optional server authentication tokens and API keys are encrypted via Android Keystore and are excluded from UI diagnostics and logs.
- Crash or error diagnostic logs stored locally record technical errors only. You should still avoid sharing screenshots or logs containing sensitive filenames, private URLs, or credentials when filing public GitHub issues.

---

## 6. Children's Privacy

AI Subtitle Mini is a general-purpose utility and does not knowingly collect personal information from children or any other users.

---

## 7. Data Retention & Your Control

Because all data lives on your device (unless sent to a third-party/user-configured endpoint you chose):
- You can delete subtitle projects, processing queue entries, downloaded Whisper models, translation packs, temporary cache, and configured server profiles directly inside the app.
- Clearing the app's storage or uninstalling AI Subtitle Mini permanently removes the local database, settings, cached files, downloaded app-private models, and stored Keystore secrets.
- Subtitle files you explicitly exported to Downloads or SAF-selected folders remain on your device until you delete them.

---

## 8. Changes to This Policy

Updates to this Privacy Policy will be published directly in this file in the GitHub repository with an updated effective date.

---

## 9. Contact

For privacy questions, bug reports, or security disclosures, please open an issue on the project repository:  
[https://github.com/margacis2/AI_Subtitle_mini/issues](https://github.com/margacis2/AI_Subtitle_mini/issues)
