# Changelog

All notable changes to **AI Subtitle Mini** are documented in this file.

## [2.0.4+204]

### Subtitle Editor & Interactive Timeline
- **Fixed Filtered Search Mutation Bug:** Resolved index mismatch in `SubtitleEditorScreen` when searching or filtering cues (`_realIndexOf(cue)`), preventing edits, splits, merges, or deletions from mutating the wrong cue.
- **Interactive Subtitle Timeline:** Added `SubtitleTimeline` with horizontal scrolling, zoom controls (`24–120 px/s`), tap-to-seek playhead, and draggable start/end edge handles with optional neighbor overlap prevention (`autoPreventTimelineOverlap`).
- **Quality & Readability Validation (`SubtitleQcService`):** Added automated checks for overlaps, empty/duplicate cues, duration bounds (`< 0.5s` / `> 7.0s`), long lines (`> 42 chars`), and characters-per-second (`CPS > 20`), plus one-tap **Auto-Fix Overlaps & Timing** and Issues filter toggle.
- **Full Style & Sync Controls:** Exposed `fontFamily`, `textColor`, `backgroundColor` opacity, `outlineWidth`, subtitle sync delay offset (`-3000ms` to `+3000ms` with bake-to-cues action), and dual-language video overlay preview in `StudioVideoPlayer`.
- **Editing Tools & Desktop Shortcuts:** Added Split-at-Playhead, Duplicate Cue, Multi-Select bulk shift/delete, and `CallbackShortcuts` (`Ctrl+Z`, `Ctrl+Y`/`Ctrl+Shift+Z`, `Ctrl+F`, `Ctrl+Left/Right`, `Space`).
- **FFmpeg Subtitle Burn-In (`SubtitleBurnService`) & Enhanced Exports:** Added optional hardsub MP4 export (ASS/SRT/VTT filtergraph, resolution/quality presets), accurate `utf8.encode` byte sizing for Tamil and non-ASCII scripts, UTF-8 BOM option, live **Export Preview**, and **Batch Export** across multiple projects in `LibraryScreen`.

### Native C++17 & Rust Pipeline
- **C++17 Whisper Engine (`ai_sub_engine/2.0.4`):** Added `ai_sub_transcribe_window_ex` with optional gentle 85 Hz high-pass noise reduction & soft gate, optional word-level timestamps (`token_timestamps`), `entropy_thold` / `logprob_thold`, and repetitive loop hallucination filtering (`isRepetitiveHallucination`), plus per-segment confidence reporting.
- **Audio Chunk Recovery:** `WhisperEngine` recovers from individual failed audio chunks using fallback retries so long jobs preserve completed cues cleanly.
- **Rust Orchestrator (`2.0.4`):** Exposed `rust_sched_project_id`, `rust_sched_record_retry`, `rust_sched_can_allocate_model`, and `paused` job tracking via C FFI, rebuilding `libai_sub_rust.so` across `arm64-v8a`, `armeabi-v7a`, and `x86_64`.

### Translation, Persistence, Library, Hardware Monitoring & Server Security
- **Fixed Apple Liquid Glass Navigation Overlay & Create Flow Clearance:** Removed `extendBody: glassOn` in `MainShell`, wrapped `GlassTabBar.bottom` in `SafeArea(top: false)` so bottom CTAs, `Add Media` FAB, batch selection bars, snackbars, and list cards stay completely clickable above the navigation dock, pinned `Start Transcription` safely above the nav bar when the keyboard is closed in `NewProjectScreen`, and fixed narrow-screen `ListTile` trailing overflow in the missing-model card.
- **Fixed Library MediaStore/SAF Transcription Flow:** Fixed `MediaLibraryService.checkUriReadable` failing on MediaStore URIs, preserved `.mp4` extensions during `materializeUriToCache`, refreshed `whisperModelsProvider` + fell back automatically to installed models (e.g., `Whisper Tiny Q5_1`), added automatic default selection in `ModelLibraryScreen`, lifted portrait player subtitle overlay above controls, and compacted editor cue timestamps.
- **Translation Memory, Glossary & Loop Guard:** Added SQLite Schema v6 (`translation_memory` and `terminology_glossary` tables, indexes, and transactional queue operations), non-destructive v5→v6 migration, custom terminology glossary & cache management sheet, context-aware continuation hints, inline formatting tag protection, individual failed cue retry, and 4-gram decoder loop prevention in `OnnxTranslationEngine`.
- **Resilient Segmented Downloads:** Added per-segment and single-stream HTTP retry/resume loops in `SegmentedDownloader` and complete `.staged`/`.partN` cleanup on Whisper model deletion.
- **Hardware Monitoring (`HardwareMonitor.kt`):** Added real Android process memory (`appMemoryMb` via PSS / native heap) and honest `/proc/stat` CPU probe (`null`/unavailable when SELinux restricts `/proc/stat`).
- **Remote Server Security & SSE:** `server/app.py` (`2.0.4`) now enforces `AISUB_API_TOKEN` authentication by default when bound to non-localhost interfaces (with explicit `AISUB_ALLOW_UNAUTHENTICATED=1` opt-out) and constant-time token comparison; `AiServerClient` streams SSE `/v1/jobs/{id}/events` progress with automatic polling fallback.

## [2.0.3+203]

- Initial `Apple Liquid Glass` chrome option (`liquid_glass_widgets`), Haptic Feedback toggle, daily GitHub update popup, About dialog, Privacy Policy (`PRIVACY_POLICY.md`), and portrait fullscreen subtitle overlay bounds.
