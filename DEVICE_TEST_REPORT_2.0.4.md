# AI Subtitle Mini 2.0.4 — Device & Verification Report

**Version:** `2.0.4+204` (`com.aisubtitle.ai_subtitle_studio`)  
**Branch:** `feat/v2-ux-repair`

---

## 1. Automated Static Analysis & Unit/Widget Tests
- `flutter analyze --no-fatal-infos`: **0 errors, 0 warnings** (48 pre-existing info lints).
- `flutter test --reporter compact`: **88 / 88 passed** across:
  - [test/v2_0_4_enhancements_test.dart](test/v2_0_4_enhancements_test.dart): `AppUpdateService` `2.0.4` semver, `UserSettings` 2.0.4 field round-trip, `SubtitleQcService` (`analyze` + `fixOverlapsAndTiming`), `TranslationCacheGlossary` (cache keys, HTML/ASS tag preservation, glossary substitution, punctuation parity, 3/4-gram loop blocking, `failedCueErrors` / `cacheHitCount`), `SubtitleExportService.generatePreview` (Tamil UTF-8 byte sizing & UTF-8 BOM), `SubtitleBurnService` FFmpeg arg & path escaping builder, `SubtitleTimeline` zoom + tap-seek widget test, `StudioVideoPlayer` `dualLanguagePreview` + `subtitleOffsetMs` overlay layout test, and `SubtitleEditorScreen` filtered-search cue deletion regression test.
  - [test/subtitle_editor_layout_test.dart](test/subtitle_editor_layout_test.dart), [test/v2_ux_repair_test.dart](test/v2_ux_repair_test.dart), [test/v2_architecture_test.dart](test/v2_architecture_test.dart), [test/pipeline_test.dart](test/pipeline_test.dart), [test/real_inference_evidence_test.dart](test/real_inference_evidence_test.dart), [test/subtitle_test.dart](test/subtitle_test.dart), [test/widget_test.dart](test/widget_test.dart).

## 2. Native Rust, C++17 & APK Artifact Verification
- **Rust Orchestrator (`android/native/rust`):**
  - `cargo build --release --target aarch64-linux-android` — exit code 0, 0 warnings.
  - `cargo build --release --target armv7-linux-androideabi` — exit code 0, 0 warnings.
  - `cargo build --release --target x86_64-linux-android` — exit code 0, 0 warnings.
  - `cargo test --target aarch64-linux-android --no-run` — compiled Android ARM64 test binary cleanly (including `test_retry_tracking_and_memory_guard`).
- **Release Split-ABI APKs Built (`flutter build apk --release --split-per-abi`):**
  - `release_apks/app-arm64-v8a-release.apk`: `30,074,079` bytes (`28.7 MB`)
  - `release_apks/app-armeabi-v7a-release.apk`: `36,443,759` bytes (`34.8 MB`)
  - `release_apks/app-x86_64-release.apk`: `25,363,786` bytes (`24.2 MB`)
- **Python Server Syntax (`python -m py_compile server/app.py`):** Passed (exit code 0).

## 3. Physical Android Device Verification (`TECNO KI8`, Android 13 API 33, `arm64-v8a`)
- **In-Place Installation (`adb install -r release_apks/app-arm64-v8a-release.apk`):** `Performing Streamed Install -> Success` (`versionName=2.0.4`, `versionCode=2204`, `minSdk=24`, `targetSdk=35`).
- **Model Download & Auto-Default Resolution (`AI Speech Models`):**
  - Downloaded **Whisper Tiny Q5_1** (`30.7 MB · Q5_1`) end-to-end with SHA-256 verification cleanly (`Used: 30.7 MB`).
  - Verified automatic selection as `Active Default Model` when queuing from Library (`Whisper Tiny Q5_1`).
- **Library → Transcribe Media End-to-End (`A SPY_ _ Jensen Huang.mp4`, `00:35`, `1080x1920`, `4.2 MB`):**
  - Diagnosed and fixed root cause in `MediaLibraryService.kt` (`checkUriReadable` previously exited false on Android MediaStore URIs), `LibraryScreen` (stale `whisperModelsProvider` + missing installed-model fallback), and `JobScheduler` (missing extension on materialized cache file).
  - Executed FFmpegKit audio extraction (`ffmpeg-kit-flutter-android-min-arm64-v8a-8.0.0`) + C++17 `whisper.cpp` (`ARM64 NEON`, 4 threads) to completion: **14 cues generated, `0.39x RTF`**.
  - **Measured Benchmarks Tab (`Processing History & Benchmarks`):** Audio `35.5s`, Load `181ms` (run 2) / `306ms` (run 1), Process `13.9s`, Threads `4`, Free RAM before run `3241 MB` / `3000 MB`, `RTF 0.39x`.
- **Subtitle Editor, Timeline, QC, Online EN→TA Translation & Export:**
  - Verified **SubtitleTimeline (`52px/s`)**, playhead scrubbing, CPS badges (`16 c/s`, `21 c/s`), QC issue diagnostics (`21.2 chars/sec (> 20) · Line has 72 chars (> 42)`), compact non-truncated timestamps (`00:00,000 → 00:01,580`), and lifted portrait video subtitle overlay above player controls (`editor_final_check.png`).
  - Executed **Free Online EN → TA** translation across all 14 cues in `SubtitleEditorScreen` and verified side-by-side Tamil + English output (`ஆலிஸ் வோங்கைப் பொறுத்தவரை,`).
  - Verified live **Export Options & Preview** (`A_SPY____Jensen_Huang.srt · 14 cues · 1104 bytes`) and real export to `/sdcard/Download/AI Subtitles/A_SPY____Jensen_Huang.srt`.
- **Hardware & Runtime Diagnostics (`Hardware & Resource Monitor`):**
  - Verified real device telemetry: `8 logical cores`, `CPU Utilization: Unavailable (OS restricted)`, `ARM NEON SIMD: Verified Active`, `ARMv8.2 FP16: Compiled & Supported`, `Device RAM: 2.99 GB free / 7.47 GB total`, **`App Memory (PSS): 140.7 MB`**, **`C++ Native Engine: Loaded (libai_sub_engine.so)`**, **`Rust Orchestrator: Loaded (libai_sub_rust.so)`**, **`Database Engine: SQLite 3 (WAL mode, Schema v6)`**.
- **Apple Liquid Glass Navigation Overlay Fix (`MainShell`, `NewProjectScreen`, `BatchQueueScreen`):**
  - Verified on-device with Apple Liquid Glass active (`TECNO KI8`): `Start Transcription` sits cleanly above `GlassTabBar.bottom` (`[32,1328][688,1432]` vs `[36,1472][684,1540]`) and triggers normally on tap, `Add Media` FAB sits cleanly above `GlassTabBar.bottom` (`[416,1312][688,1424]`), and `Home` / `Settings` scrolled cards do not get occluded by the navigation dock.

## 4. Not Executed / Environment Gaps
- **Live Offline ONNX NLLB-200 Inference, FFmpeg Video Burn-In & Segmented Language Pack UI:** Not executed live on-device during this run; covered by code inspection and unit/widget tests (`test/v2_0_4_enhancements_test.dart`, `test/v2_ux_repair_test.dart`).
- **Windows / FastAPI Live Server Execution:**
  - Host `cargo test` (Windows target) and `flutter build windows --release` failed/were blocked on this workstation because Visual Studio MSVC `link.exe` is unavailable.
  - `server/app.py` FastAPI HTTP execution was not run live on this host because global Python lacks `fastapi` (`python -m py_compile` passed cleanly).
