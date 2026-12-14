# AI Subtitle Mini 2.0 — UX Redesign & Functional Repair Report

**Branch**: `feat/v2-ux-repair` (baseline preserved at `backup/v2-baseline`)  
**Package ID**: `com.aisubtitle.ai_subtitle_studio.v2`  
**Target Architecture**: Hybrid Native Android (Flutter + C++17 `whisper.cpp` + Rust + Kotlin + Optional Python FastAPI Server)

---

## 1. Summary of Changes

1. **Preserved Fast Local AI Engine**:
   - Kept the C++17 `whisper.cpp` + VAD inference engine, cached Whisper model loader, FFmpegKit 16kHz mono extraction, Rust FFI scheduler, and SQLite v1–v4 user projects/cues intact.
2. **UI/UX Redesign (`AppTokens`, `AppTheme`, `MainShell`, `HomeScreen`)**:
   - Added [app_tokens.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/app/theme/app_tokens.dart) and redesigned [app_theme.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/app/theme/app_theme.dart) for Studio Dark and Light Material 3 themes.
   - Added adaptive 5-tab navigation ([main_shell.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/app/shell/main_shell.dart)) with `NavigationBar` (<600px) and `NavigationRail` (>=600px) across **Home**, **Library**, **Create**, **Processing**, and **Settings**.
   - Redesigned [home_screen.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/features/home/presentation/home_screen.dart) with Continue Editing, Recent Activity, Recent Projects, and Engine & Storage strips without heavy card clutter.
3. **In-App File Browser & SAF/MediaStore Access**:
   - Added [MediaLibraryService.kt](file:///c:/Users/margacis/Downloads/ai_sub_/android/app/src/main/kotlin/com/aisubtitle/ai_subtitle_studio/MediaLibraryService.kt), [MainActivity.kt](file:///c:/Users/margacis/Downloads/ai_sub_/android/app/src/main/kotlin/com/aisubtitle/ai_subtitle_studio/MainActivity.kt) channel handlers (`ACTION_OPEN_DOCUMENT`, `ACTION_OPEN_DOCUMENT_TREE`, persistable URI permissions, MediaStore queries, thumbnail caching, `content://` URI materialization), [media_library_service.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/native/storage/media_library_service.dart), and [library_screen.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/features/library/presentation/library_screen.dart).
   - Upgraded SQLite schema to v5 in [app_database.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/data/database/app_database.dart) without resetting or deleting existing user data.
4. **Rebuilt Video Player (`StudioVideoPlayer`)**:
   - Created [studio_video_player.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/features/subtitle_editor/presentation/widgets/studio_video_player.dart) backed by `video_player` 2.14.1 (AndroidX Media3 ExoPlayer), supporting both file paths and Android `content://` URIs (`VideoPlayerController.contentUri`), `-5s`/`+5s` seek, speed `0.5x`–`2.0x`, mute/volume, subtitle CC visibility toggle, buffering indicator, error/retry UI, `SystemChrome` immersive fullscreen, and isolated `ValueListenableBuilder<int>` playhead updates.
5. **Weighted Real-Time Processing Progress**:
   - Created [pipeline_progress.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/domain/services/pipeline_progress.dart) (`PipelineProgressTracker`, `PipelineStageWeights`) and updated [job_scheduler.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/domain/services/job_scheduler.dart) to compute overall progress strictly from real stage events (FFmpeg extraction time, Whisper chunks/segments, translation cues) and materialize `content://` inputs before FFmpeg extraction.
6. **Complete Speech & Translation Language Catalogues**:
   - Created [language_catalogue_service.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/domain/services/language_catalogue_service.dart) with the 99-language Whisper catalogue (restricting `.en` models to English), native names, recent language history, OPUS-MT + NLLB-200 pair resolution (e.g. `ko -> ta`), online HuggingFace metadata refresh + SQLite caching, and [language_picker_sheet.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/features/shared/widgets/language_picker_sheet.dart) integrated into [new_project_screen.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/features/media_import/presentation/new_project_screen.dart).
7. **Cloud AI & User-Hosted Server Protocol**:
   - Upgraded [server/app.py](file:///c:/Users/margacis/Downloads/ai_sub_/server/app.py), pinned [server/requirements.txt](file:///c:/Users/margacis/Downloads/ai_sub_/server/requirements.txt), and updated [ai_server_client.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/data/remote/ai_server_client.dart) with `/health`, `/v1/capabilities`, async `/v1/jobs`, `/v1/jobs/{job_id}`, `/v1/jobs/{job_id}/events` (SSE), `/v1/jobs/{job_id}/cancel`, `/v1/translate`, streaming multipart upload progress, user upload consent dialog in [new_project_screen.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/features/media_import/presentation/new_project_screen.dart), and updated [SERVER_SETUP_GUIDE.md](file:///c:/Users/margacis/Downloads/ai_sub_/docs/SERVER_SETUP_GUIDE.md).

---

## 2. Feature Verification Matrix

| Feature | Implemented | Tested | Not Tested / Notes |
| :--- | :--- | :--- | :--- |
| 5-tab Studio Shell & Home/Settings Redesign | Yes | `flutter test` (`widget_test.dart`), on-device screenshots on TECNO KI8 (`098263138D020928`) | Light theme screenshots not separately captured |
| MediaStore + SAF File Browser (`LibraryScreen`) | Yes | Unit tests in `v2_ux_repair_test.dart`; live MediaStore audio/video listing + thumbnails verified on TECNO KI8 | SAF `ACTION_OPEN_DOCUMENT_TREE` interactive folder grant not UI-automated |
| `StudioVideoPlayer` & Editor Integration | Yes | `subtitle_editor_layout_test.dart` (portrait/landscape/320px/500+ cues/fullscreen), `v2_ux_repair_test.dart` empty/error/retry states | Live video playback in editor not automated on-device |
| Weighted Real-Time Progress (`PipelineProgressTracker`) | Yes | Unit tests in `v2_ux_repair_test.dart` verifying monotonic progress without hardcoded jumps | Live mid-job percentage capture on long video not re-recorded |
| 99-Language Whisper & Dynamic Translation Catalogue | Yes | Unit tests in `v2_ux_repair_test.dart` (99 langs, `.en` filter, `ko -> ta` NLLB, unsupported pair, cloud fallback) | Live HuggingFace refresh requires active internet on-device |
| Cloud / User-Hosted Server Async Protocol | Yes | Automated mock `dart:io` `HttpServer` tests in `v2_ux_repair_test.dart` (`/v1/capabilities`, `/v1/jobs`, polling, cancel, `/api/v1/translate`); `python -m py_compile server/app.py` | End-to-end live Python server run with GPU/Faster-Whisper not executed on host |
| Release APKs (`arm64-v8a`, `armeabi-v7a`, `x86_64`) | Yes | `flutter build apk --release --split-per-abi` succeeded; `app-arm64-v8a-release.apk` installed & launched on TECNO KI8 | `armeabi-v7a` and `x86_64` APKs not installed on physical hardware |

---

## 3. Known Limitations

- **Host Rust Unit Tests**: `cargo test` on the Windows host failed at link time because Visual Studio MSVC `link.exe` is not installed on this workstation; Android ARM64 `libai_sub_rust.so` remains compiled and packaged in the APK.
- **Termux Server**: Some Android Termux environments lack prebuilt `ctranslate2` / `faster-whisper` wheels for Bionic libc (documented in `docs/SERVER_SETUP_GUIDE.md`).
- **Google Colab Server**: Colab sessions provide temporary tunnel URLs only and require re-running the server cell after runtime restarts.
- **Protected Android Directories**: `Android/data` and `Android/obb` remain restricted by Android Scoped Storage (by design; `MANAGE_EXTERNAL_STORAGE` is not requested).

---

## 4. Verification Outputs

- `flutter analyze --no-fatal-infos`: **0 errors, 0 warnings** (39 infos, pre-existing SDK deprecation notices).
- `flutter test`: **57/57 passed** (`pipeline_test.dart`, `subtitle_editor_layout_test.dart`, `v2_ux_repair_test.dart`, `widget_test.dart`).
- `python -m py_compile server\app.py`: **exited 0**.
- `flutter build apk --release --split-per-abi`:
  - `release_apks/app-arm64-v8a-release.apk` (**28.0 MB**)
  - `release_apks/app-armeabi-v7a-release.apk` (**34.1 MB**)
  - `release_apks/app-x86_64-release.apk` (**23.5 MB**)
- Real-device screenshots captured on **TECNO KI8** (`098263138D020928`, 720x1612):
  - `screenshot/v2_ux_home.png`
  - `screenshot/v2_ux_library.png`
  - `screenshot/v2_ux_create.png`
  - `screenshot/v2_ux_processing.png`
  - `screenshot/v2_ux_settings.png`
