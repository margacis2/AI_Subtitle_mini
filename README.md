# AI Subtitle Mini 2.0

<p align="center">
  <img src="assets/images/app_logo.png" width="120" alt="AI Subtitle Mini 2.0 logo" />
</p>

<h3 align="center">Hybrid Native Android Subtitle Studio — Flutter · C++17 · Rust · Kotlin</h3>

<p align="center">
  On-device Whisper AI transcription, offline &amp; free online subtitle translation, synchronized Media3 video editing, SAF/MediaStore file browsing, and optional Cloud/User-Hosted GPU server inference.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Version-2.0.0-6366F1" alt="Version 2.0.0" />
  <img src="https://img.shields.io/badge/Flutter-Dart-02569B?logo=flutter" alt="Flutter" />
  <img src="https://img.shields.io/badge/Native-C%2B%2B17_whisper.cpp-00599C" alt="C++17 whisper.cpp" />
  <img src="https://img.shields.io/badge/Orchestrator-Rust-DEA584" alt="Rust" />
  <img src="https://img.shields.io/badge/Android-Kotlin_SAF_%26_Media3-7F52FF" alt="Kotlin" />
  <img src="https://img.shields.io/badge/License-MIT-10B981" alt="License" />
</p>

---

## Screenshots (v2.0.0)

| Home | Media Library | Create | Processing | Settings |
| :---: | :---: | :---: | :---: | :---: |
| <img src="screenshot/v2_ux_home.png" width="165" alt="Home Screen" /> | <img src="screenshot/v2_ux_library.png" width="165" alt="Media Library" /> | <img src="screenshot/v2_ux_create.png" width="165" alt="New Transcription" /> | <img src="screenshot/v2_ux_processing.png" width="165" alt="Processing Queue" /> | <img src="screenshot/v2_ux_settings.png" width="165" alt="Settings" /> |

---

## What's New in 2.0.0

- **Hybrid Native Engine**:
  - **C++17 (`whisper.cpp`)**: Local speech recognition with ARM64 NEON optimization, VAD silence skipping, chunked processing, and cached model loading (`tiny`, `base`, `small`, `medium`, quantized `Q5_1`/`INT8`).
  - **Rust (`libai_sub_rust.so`)**: Memory-safe batch queue scheduling, adaptive thermal/battery policies, SHA-256 verification, and crash recovery.
  - **Kotlin**: MediaStore indexing, Storage Access Framework (`ACTION_OPEN_DOCUMENT` / `ACTION_OPEN_DOCUMENT_TREE` with persistable permissions), `content://` URI materialization, Android Keystore-backed secret storage, foreground service, and thermal/RAM diagnostics.
  - **Flutter + Riverpod + GoRouter**: Adaptive 5-tab Studio Shell (`Home`, `Library`, `Create`, `Processing`, `Settings`) with **Liquid Glass (Glossy)** and **Material Studio** themes, dark/light modes, warm route transitions, and first-launch App Language selection.
- **In-App Media Library**: Browse device videos (with thumbnails, duration, resolution), audio files, subtitle files (`SRT`, `VTT`, `ASS`, `TXT`), and SAF-granted folders with search, sort, filters, grid/list view, and multi-select batch queuing.
- **Rebuilt Video Player (`StudioVideoPlayer`)**: Backed by AndroidX Media3 ExoPlayer (`video_player`), supporting both file paths and `content://` URIs, `-5s`/`+5s` seek, `0.5x`–`2.0x` playback speed, mute toggle, subtitle CC visibility toggle, buffering/error retry UI, immersive fullscreen, and isolated playhead updates.
- **Genuine Weighted Real-Time Progress**: Event-driven `PipelineProgressTracker` across inspection, FFmpeg extraction, Whisper chunks, translation cues, and subtitle formatting — no hardcoded stage jumps.
- **Expanded Speech & Translation Support**:
  - **99-language Whisper catalogue** with native names, search, recent history, and `.en` model restrictions.
  - **Offline Neural Packs**: Quantized ONNX OPUS-MT pairs and multilingual NLLB-200 (`ko → ta`, `ja → hi`, etc.).
  - **Free Online Translation**: Built-in zero-API-key online translation directly inside the Subtitle Editor.
- **Cloud API & User-Hosted Server (`server/app.py`)**: Async job protocol (`/health`, `/v1/capabilities`, `/v1/jobs`, `/v1/jobs/{job_id}`, `/v1/jobs/{job_id}/events`, `/v1/jobs/{job_id}/cancel`, `/v1/translate`) plus OpenAI-compatible endpoints, with upload consent prompts and streaming multipart uploads.

---

## Architecture

```text
lib/
├── app/            # Theme (Studio & Liquid Glass), GoRouter transitions, 5-tab MainShell
├── core/           # Platform bridges, device diagnostics, Keystore secure storage
├── data/           # SQLite v5 migrations, serializers (SRT/VTT/ASS/TXT), remote client
├── domain/         # Entities, JobScheduler, PipelineProgressTracker, LanguageCatalogueService
├── features/       # Home, Library, Create, Processing, Subtitle Editor, Models, Cloud AI, Settings
└── native/         # FFI bindings (C++ Whisper, Rust scheduler), FFmpeg extractor, MediaLibraryService

android/
├── app/src/main/kotlin/.../   # MainActivity, MediaLibraryService, ForegroundService
└── native/
    ├── cpp/                   # C++17 whisper.cpp + VAD + JNI bridge
    └── rust/                  # Rust queue & SHA-256 FFI library

server/
├── app.py                     # Optional FastAPI server (Faster-Whisper + CTranslate2)
└── requirements.txt           # Pinned Python dependencies
```

---

## Build & Installation

### Prebuilt APKs
Download the matching APK from the [GitHub Releases](https://github.com/margacis2/AI_Subtitle_mini/releases) page:
- `app-arm64-v8a-release.apk` (Recommended for modern 64-bit Android phones)
- `app-armeabi-v7a-release.apk` (32-bit ARM devices)
- `app-x86_64-release.apk` (Emulators / x86_64 devices)

> **Upgrading from v1.x (Important)**: If you encounter **`INSTALL_FAILED_UPDATE_INCOMPATIBLE`** or **"App not installed as package conflicts with an existing package"** when installing `v2.0.0` over a previous `v1.x` build, export any `.srt` files you need, uninstall the previous version once, and then install `v2.0.0`:
>
> **`adb uninstall com.aisubtitle.ai_subtitle_studio`**
>
> *(Or uninstall the existing **AI Subtitle Mini** app from your phone's Settings before opening the `v2.0.0` APK.)*

### Build from Source
```bash
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter build apk --release --split-per-abi
```

For optional PC/LAN/Colab remote GPU inference setup, see [docs/SERVER_SETUP_GUIDE.md](docs/SERVER_SETUP_GUIDE.md).  
For the full v2.0 verification and test matrix, see [docs/UX_REPAIR_REPORT.md](docs/UX_REPAIR_REPORT.md).
