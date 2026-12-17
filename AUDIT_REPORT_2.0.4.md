# AI Subtitle Mini 2.0.4 — Repository Audit Report

**Repository:** `https://github.com/margacis2/AI_Subtitle_mini`  
**Audited Baseline:** `2.0.3` (`feat/v2-ux-repair`, commit `3ac2d2b`)  
**Target Version:** `2.0.4+204`  
**Package ID:** `com.aisubtitle.ai_subtitle_studio`

---

## 1. Architecture Inventory

| Layer | Technologies | Key Modules Audited |
|---|---|---|
| **UI & App** | Flutter / Dart, Riverpod, GoRouter, Material 3, `liquid_glass_widgets` | `lib/app/`, `lib/features/`, `lib/main.dart` |
| **Native Speech Engine** | C++17 (`whisper.cpp`, `dr_wav.h`, CMake, Android NDK 28.2) | `android/native/cpp/` (`whisper_engine_native.cpp`, `audio_processor.cpp`, `ai_sub_engine_c_api.cpp`, `include/ai_sub_engine.h`) |
| **Native Orchestrator** | Rust (`cargo 1.100.1`, prebuilt `libai_sub_rust.so` across `arm64-v8a`, `armeabi-v7a`, `x86_64`) | `android/native/rust/src/` (`lib.rs`, `scheduler.rs`, `sha256.rs`) |
| **Android Platform** | Kotlin, SAF, MediaStore, Foreground Service, Android Keystore | `android/app/src/main/kotlin/com/aisubtitle/ai_subtitle_studio/` |
| **Offline Translation** | ONNX Runtime Mobile (`onnxruntime`), SentencePiece/Unigram/BPE | `lib/native/translation/` (`onnx_translation_engine.dart`, `unigram_tokenizer.dart`) |
| **Persistence & Export** | SQLite 3 (`sqflite` WAL, schema v5), SRT/VTT/ASS/TXT serializers | `lib/data/database/app_database.dart`, `lib/domain/services/subtitle_export_service.dart` |
| **Optional Server** | Python FastAPI, `faster-whisper`, Hugging Face `transformers` | `server/app.py`, `lib/data/remote/ai_server_client.dart` |

---

## 2. Bugs, Bottlenecks & Gaps Identified During Audit

### A. Subtitle Editor & Timeline (`lib/features/subtitle_editor/presentation/subtitle_editor_screen.dart`)
1. **Critical Bug — Filtered Search Index Mismatch (Lines 1427–1521):** When `_searchQuery` is non-empty, `itemBuilder` passes the index inside `_filteredCues` into `_editCueDialog`, `_splitCue`, `_mergeWithNextCue`, and cue deletion, which mutate `_cues` at the unfiltered index. Editing or deleting a searched cue alters or deletes the wrong subtitle cue.
2. **Missing Timeline Editor:** No horizontal zoomable/scrollable timeline exists to inspect block durations or drag start/end boundaries directly in sync with playback.
3. **Limited Cue Tools:** Missing split-at-playhead, duplicate cue, multi-select with bulk operations, CPS readability warnings, max-characters-per-line warnings, overlap/empty/duplicate validation, auto timing/overlap repair, and desktop keyboard shortcuts.
4. **Incomplete Style Controls & Sync (`_openStyleSheet` & `StudioVideoPlayer`):** `SubtitleStyle` already models `fontFamily`, `textColor`, `outlineColor`, `outlineWidth`, and `backgroundColor`, but the UI sheet only exposes `fontSize`, `isBold`, `isItalic`, and `alignment`. Also missing adjustable subtitle delay (`offsetMs`), dual-language preview toggle in player, and optional FFmpeg subtitle burn-in.

### B. Native C++17 & Audio Pipeline (`android/native/cpp/` & `whisper_engine.dart`)
1. **Basic Silence/Hallucination Filtering (`whisper_engine_native.cpp:46–48`):** Only three hardcoded strings (`[BLANK_AUDIO]`, `(blank audio)`, `[Music]`) are filtered; repetitive hallucination loops are not detected, and Whisper threshold parameters (`entropy_thold`, `no_speech_thold`, `logprob_thold`) rely solely on defaults.
2. **Audio Preprocessing Options (`audio_processor.cpp` & `audio_extractor.dart`):** DC offset removal + peak normalization exist, but optional gentle noise reduction, configurable silence RMS threshold, and word-level timestamps / segment confidence reporting are missing.
3. **Chunk Resilience (`whisper_engine.dart:320–326`):** A transient native failure on one chunk terminates the entire transcription job instead of retrying with fallback settings or recovering remaining chunks cleanly.
4. **Version Label:** `ai_sub_engine_version()` reports `2.0.0`.

### C. Rust Orchestrator (`android/native/rust/src/scheduler.rs`)
1. **Dead Field `retry_count` (Line 26–27):** `JobEntry.retry_count` is marked `#[allow(dead_code)]` and never incremented or queried via FFI.
2. **Missing Explicit Model Memory Allocation Guard in FFI:** Policy throttling exists, but direct `rust_sched_can_allocate_model` / `rust_sched_record_retry` helpers are not exposed to Dart.

### D. Translation Engine (`onnx_translation_engine.dart`, `offline_translation_engine.dart`)
1. **Repetition Loops in Greedy Seq2Seq Decoding:** `_runSeq2Seq` performs unconstrained greedy `argmax` up to `maxLen`, allowing NLLB-200/OPUS-MT models to occasionally loop repeated n-grams cleanly preventable with a lightweight no-repeat 3-gram guard.
2. **No Translation Memory or Terminology Dictionary:** Identical cues re-run full ONNX encoder-decoder passes without caching, and users cannot protect custom terminology, numbers, or brand names cleanly across English-to-Tamil or other pairs.
3. **Context & Recovery Gaps:** Cues are translated strictly in isolation; individual failed cues are logged in `OfflineTranslationEngine.lastFailures` without a single-cue retry action or side-by-side Original vs Translated review flow.

### E. Hardware Monitoring & Kotlin (`HardwareMonitor.kt`, `DiagnosticsScreen`, `SubtitleForegroundService.kt`)
1. **Missing App Memory & CPU Metrics:** `HardwareMonitor.kt` omits app process memory (`Debug.MemoryInfo` / `/proc/self/statm` RSS) and truthful CPU availability probe.
2. **Stale Diagnostic Label (`diagnostics_screen.dart:147`):** Displays `SQLite 3 (WAL mode, Schema v4)` while the actual DB schema is `v5` (moving to `v6`).

### F. Database, Exports, Downloads & Remote Server
1. **SQLite Schema v5 Gaps (`app_database.dart`):** Missing `translation_memory` and `terminology_glossary` tables and `processing_jobs(stage, priority, created_at)` / `processing_benchmarks(created_at)` indexes; bulk queue delete methods lack explicit transaction wrappers. No automated DB migration tests exist.
2. **Export Byte Count Bug (`subtitle_export_service.dart:104`):** `content.length` computes UTF-16 code units rather than `utf8.encode(content).length` (inaccurate for Tamil Unicode scripts), and there is no Export Preview, strict timestamp repair/validation before export, or Batch Export across multiple projects.
3. **Model Downloader Resumption:** `SegmentedDownloader` handles `.partN` resumption well, though transient segment failures benefit from automatic per-segment HTTP retry before aborting; `WhisperModelManager` / `ModelDownloadManager` should enforce trusted SHA-256 verification cleanly.
4. **Server Default Security (`server/app.py:43–51, 368–369`):** Binds `0.0.0.0` with no authentication required when `AISUB_API_TOKEN` is unset; non-localhost binding should require authentication by default unless explicitly opted out (`AISUB_ALLOW_UNAUTHENTICATED=1`). Also `AiServerClient.transcribeRemote` polls `/v1/jobs/{id}` only rather than leveraging `/v1/jobs/{id}/events` SSE when supported.

---

## 3. Architectural Decision

The existing modular Flutter + C++17 + Rust + Kotlin + ONNX + SQLite architecture is sound. No rewrite is warranted; **v2.0.4** will systematically repair all bugs identified above and implement the missing capabilities in place while maintaining full backward compatibility with v2.0.3 user data and models.
