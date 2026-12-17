# AI Subtitle Mini 2.0.4 — Implementation Report

**Repository:** `https://github.com/margacis2/AI_Subtitle_mini`  
**Package ID:** `com.aisubtitle.ai_subtitle_studio`  
**Version:** `2.0.4+204` (`versionName=2.0.4`, `versionCode=2204` on ARM64 split APK)  
**Baseline Audited:** [AUDIT_REPORT_2.0.4.md](AUDIT_REPORT_2.0.4.md)

---

## 1. Subtitle Editor, Timeline & Quality Control

### A. Fixed Filtered Search Index Bug
- **Root Cause:** `SubtitleEditorScreen` passed filtered list indexes directly into cue edit/split/merge/delete handlers, mutating `_cues` at the wrong element whenever a search query was active.
- **Fix:** Added `_realIndexOf(SubtitleCue cue)` in [subtitle_editor_screen.dart](lib/features/subtitle_editor/presentation/subtitle_editor_screen.dart) to resolve the true index in `_cues` before invoking `_editCueDialog`, `_splitCue`, `_duplicateCue`, `_mergeWithNextCue`, or deletion, plus a widget regression test (`Filtered search cue deletion deletes matched cue rather than index 0`).

### B. Interactive Zoomable Timeline
- Created [subtitle_timeline.dart](lib/features/subtitle_editor/presentation/widgets/subtitle_timeline.dart) (`SubtitleTimeline`) featuring:
  - Synchronized playhead cursor via `ValueListenable<int>`
  - Tap-to-seek along the time ruler (`_TimelineRulerPainter`)
  - Zoom controls (`24 px/s` to `120 px/s`) and horizontal scrollbar
  - Draggable left/right cue resize handles with optional neighbor overlap clamping (`autoPreventTimelineOverlap`) and undo history commits
  - Adaptive visibility on compact portrait heights (`< 520 px`) unless toggled manually via the AppBar Timeline button.

### C. QC Validation, Bulk Editing & Desktop Shortcuts
- Created [subtitle_qc_service.dart](lib/domain/services/subtitle_qc_service.dart) (`SubtitleQcService`) detecting overlapping boundaries, empty cues, adjacent duplicate cues, short/long durations (`< 500 ms` / `> 7000 ms`), high CPS (`> 20 chars/s`), and long lines (`> 42 chars`), plus deterministic `fixOverlapsAndTiming()`.
- Added Split-at-Playhead, Duplicate Cue, Multi-Select bulk shift/delete confirmation, QC Issues filter, one-tap Auto-Fix, and `CallbackShortcuts` (`Ctrl+Z`, `Ctrl+Y`, `Ctrl+Shift+Z`, `Ctrl+F`, `Ctrl+Left/Right`, `Space` when not inside `EditableText`).

---

## 2. Video Player, Styling & FFmpeg Subtitle Burn-In

- **Live Sync Delay & Dual-Language Overlay:** Extended `StudioVideoPlayer` in [studio_video_player.dart](lib/features/subtitle_editor/presentation/widgets/studio_video_player.dart) with `subtitleOffsetMs` and `dualLanguagePreview` parameters while preserving portrait/fullscreen overlay size bounds.
- **Full Style & Sync Sheet:** Updated `_openStyleSheet()` in [subtitle_editor_screen.dart](lib/features/subtitle_editor/presentation/subtitle_editor_screen.dart) to expose `fontFamily`, `textColor` swatches, `backgroundColor` opacity, `outlineWidth`, live `-3000 ms .. +3000 ms` delay preview + permanent bake-to-timestamps, and dual-language preview toggle.
- **Optional Hardsub MP4 Burn-In:** Created [subtitle_burn_service.dart](lib/native/media/subtitle_burn_service.dart) (`SubtitleBurnService`) and wired `_openBurnVideoDialog()` to burn `.ass` / `.srt` / `.vtt` into `.mp4` via `ffmpeg_kit_flutter_new_min` (`libx264`/`mpeg4`, resolution scaling, quality presets, real progress & cancellation).

---

## 3. Native C++17 & Rust Improvements

- **C++17 Whisper Engine:** Added `ai_sub_transcribe_window_ex` across [ai_sub_engine.h](android/native/cpp/include/ai_sub_engine.h), [ai_sub_engine_c_api.cpp](android/native/cpp/src/ai_sub_engine_c_api.cpp), [whisper_engine_native.hpp](android/native/cpp/inference/whisper_engine_native.hpp), [whisper_engine_native.cpp](android/native/cpp/inference/whisper_engine_native.cpp), [audio_processor.hpp](android/native/cpp/audio/audio_processor.hpp), and [audio_processor.cpp](android/native/cpp/audio/audio_processor.cpp):
  - Optional gentle 85 Hz first-order high-pass filter + soft gate (`noise_reduction`)
  - Configurable `entropy_thold` (`2.4`), `logprob_thold` (`-1.0`), `isRepetitiveHallucination` loop suppression, and consecutive duplicate filtering (`suppress_hallucinations`)
  - Optional word-level timestamps (`token_timestamps`) and per-segment / language confidence emission
  - Updated `ai_sub_engine_version()` to `ai_sub_engine/2.0.4 (whisper.cpp + VAD + word-ts + anti-hallucination)`.
- **Dart FFI & Audio Pipeline Recovery:** Updated [native_engine_ffi.dart](lib/native/bindings/native_engine_ffi.dart), [audio_extractor.dart](lib/native/media/audio_extractor.dart) (optional `highpass=f=80,afftdn=nf=-25`), [whisper_engine.dart](lib/native/whisper/whisper_engine.dart) (per-chunk retry & fallback recovery), and [job_scheduler.dart](lib/domain/services/job_scheduler.dart).
- **Rust Orchestrator:** Updated [scheduler.rs](android/native/rust/src/scheduler.rs), [lib.rs](android/native/rust/src/lib.rs), [ai_sub_rust.h](android/native/rust/include/ai_sub_rust.h), [Cargo.toml](android/native/rust/Cargo.toml), and [rust_scheduler_ffi.dart](lib/native/bindings/rust_scheduler_ffi.dart) with `rust_sched_project_id`, `rust_sched_record_retry`, `rust_sched_can_allocate_model`, `paused` counts, and rebuilt `libai_sub_rust.so` across `arm64-v8a`, `armeabi-v7a`, and `x86_64`.

---

## 4. Translation Memory, Glossary & Loop Guard

- Created [translation_cache_glossary.dart](lib/domain/services/translation_cache_glossary.dart) (`TranslationCacheGlossary`, `GlossaryRule`) and [glossary_tm_sheet.dart](lib/features/shared/widgets/glossary_tm_sheet.dart) for SQLite custom terminology rules, Translation Memory cache lookup/clearing, HTML/ASS inline tag preservation, trailing `?`/`!` punctuation parity, and `wouldRepeatNgram()` decoding loop suppression.
- Updated [onnx_translation_engine.dart](lib/native/translation/onnx_translation_engine.dart) with `previousContext` continuation support (falling back safely to standalone cues) and 4-gram repetition stopping inside `_runSeq2Seq`.
- Updated [background_translation_service.dart](lib/domain/services/background_translation_service.dart), [translate_screen.dart](lib/features/translation/presentation/translate_screen.dart), and `_openTranslateSheet()` in [subtitle_editor_screen.dart](lib/features/subtitle_editor/presentation/subtitle_editor_screen.dart) so root-isolate SQLite TM caching, glossary rules, and failed-cue retry (`failedCueErrors`) work seamlessly without cross-isolate DB channel errors.

---

## 5. Database Schema v6, Hardware Monitor, Exports, Downloader & Server Security

- **SQLite Schema v6:** Upgraded [app_database.dart](lib/data/database/app_database.dart) non-destructively (`v5 -> v6`), adding `translation_memory`, `terminology_glossary`, query indexes (`idx_jobs_stage_priority`, `idx_benchmarks_created`, `idx_tm_lang_pair`, `idx_glossary_lang_pair`), and transactional bulk job helpers (`deleteJobsBatch`, `clearCompletedJobs`, `removeFailedJobs`).
- **Kotlin Hardware Monitor & Foreground Service:** Updated [HardwareMonitor.kt](android/app/src/main/kotlin/com/aisubtitle/ai_subtitle_studio/HardwareMonitor.kt) (`appMemoryMb` via PSS/native heap and honest `/proc/stat` CPU probe returning `null` if restricted), [SubtitleForegroundService.kt](android/app/src/main/kotlin/com/aisubtitle/ai_subtitle_studio/SubtitleForegroundService.kt), [device_info_service.dart](lib/core/platform/device_info_service.dart), and [diagnostics_screen.dart](lib/features/diagnostics/presentation/diagnostics_screen.dart).
- **Enhanced Export & Batch Export:** Updated [subtitle_export_service.dart](lib/domain/services/subtitle_export_service.dart) (`utf8.encode(content).length`, `generatePreview`, `normalizeForPlayerCompatibility`, UTF-8 BOM option, `exportBatch`) and wired **Batch Export Projects** into [library_screen.dart](lib/features/library/presentation/library_screen.dart).
- **Downloader Retry & Cleanup:** Updated [segmented_downloader.dart](lib/native/storage/segmented_downloader.dart) (3-attempt per-segment and single-stream HTTP resume retries) and [whisper_model_manager.dart](lib/native/whisper/whisper_model_manager.dart) (cleans `.staged` + `.partN` on deletion).
- **Settings & Persistence:** Extended [user_settings.dart](lib/domain/entities/user_settings.dart) and [settings_screen.dart](lib/features/settings/presentation/settings_screen.dart) with preprocessing, anti-hallucination, context-aware translation, TM cache, timeline overlap guard, and Glossary & Cache access.
- **Server Auth & SSE Streaming:** Updated [app.py](server/app.py) (`2.0.4`, enforces `AISUB_API_TOKEN` on non-localhost bindings by default via constant-time `hmac.compare_digest` unless `AISUB_ALLOW_UNAUTHENTICATED=1`) and [ai_server_client.dart](lib/data/remote/ai_server_client.dart) (consumes SSE `/v1/jobs/{id}/events` with clean polling fallback and zero token logging).

---

## 6. Library MediaStore/SAF Transcription & Model Selection Fixes (Verified on Device)
- **Root Causes Identified on Physical Android Hardware (`TECNO KI8`):**
  1. `MediaLibraryService.checkUriReadable` ([MediaLibraryService.kt](android/app/src/main/kotlin/com/aisubtitle/ai_subtitle_studio/MediaLibraryService.kt)) relied on `DocumentFile.fromSingleUri().canRead()` before testing streams, which returned `false` on MediaStore `content://media/external/...` URIs and caused `LibraryScreen` to silently skip queueing.
  2. `LibraryScreen._queueItemsForTranscription` ([library_screen.dart](lib/features/library/presentation/library_screen.dart)) read stale `whisperModelsProvider` and hardcoded `settings.selectedModelId` (`base-q5_1`) even when the user downloaded a different model (e.g., `Whisper Tiny Q5_1`).
  3. `JobScheduler` ([job_scheduler.dart](lib/domain/services/job_scheduler.dart)) passed extensionless `project.name` to `materializeToLocalPath`, dropping `.mp4` on materialized cache files.
- **Fixes Applied & Verified:**
  - Updated `checkUriReadable` to probe `openAssetFileDescriptor` / `openInputStream` directly first, and preserved file extensions in `materializeUriToCache`.
  - Updated [library_screen.dart](lib/features/library/presentation/library_screen.dart) to invalidate `whisperModelsProvider`, resolve/sync the actually installed model, report unreadable URIs via SnackBar, wrap `_showDetails` in `SafeArea`, and navigate directly to `/batch-queue`.
  - Updated [model_library_screen.dart](lib/features/model_library/presentation/model_library_screen.dart) to automatically set the first downloaded model as active default when none is installed and expose a `Set Default` control on installed model cards.
  - Updated [studio_video_player.dart](lib/features/subtitle_editor/presentation/widgets/studio_video_player.dart) so overlay bottom clearance padding sits outside `ConstrainedBox`, keeping multi-line portrait subtitles visible above player controls.
  - Updated [main_shell.dart](lib/app/shell/main_shell.dart) (`extendBody: false`, `SafeArea(top: false, child: GlassTabBar.bottom(...))`) and [new_project_screen.dart](lib/features/media_import/presentation/new_project_screen.dart) (docked `Start Transcription` CTA above bottom navigation when keyboard is closed, plus responsive Row layout for the missing-model card) so Liquid Glass bottom navigation never overlays or blocks clicks across tabs.

