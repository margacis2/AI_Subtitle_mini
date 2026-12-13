# AI Subtitle Mini 2.0 — Phase 1 Repository Audit & Phase 2 Architecture

## 1. Phase 1: Repository Audit (v1.0.0 Baseline)

### 1.1 Application Identity & Release Compatibility
- **Package / Application ID**: `com.aisubtitle.ai_subtitle_studio` (preserved from `android/app/build.gradle.kts`).
- **Previous Version**: `1.0.0+1` (`versionName = 1.0.0`, `versionCode = 1`).
- **2.0 Target Version**: `2.0.0+2` (`versionName = 2.0.0`, `versionCode = 2`).
- **Signing Key Audit**: Inspected `android/app/build.gradle.kts`, `android/`, and user directories. The v1.0.0 repository contains **no release `.jks` / `.keystore` or `key.properties`**; `buildTypes.release` was configured with `signingConfig = signingConfigs.getByName("debug")`.
  - **Upgrade Limitation**: Because the original release signing key is not present in the repository or local environment, a newly built release APK cannot perform an in-place upgrade over an installation signed with a different Play App Signing or private keystore unless signed with the same original keystore (configurable via `android/key.properties`).

### 1.2 Existing Functionality & Reusable Components
- **Reusable & Solid**:
  - `lib/data/serializers/` (`srt_serializer.dart`, `vtt_serializer.dart`, `ass_serializer.dart`, `txt_serializer.dart`) and `lib/core/utilities/timestamp_utils.dart` — clean parsers and serializers.
  - `lib/domain/services/profanity_filter_service.dart` & `subtitle_splitting_service.dart` — good core text rules.
  - `lib/data/database/app_database.dart` (SQLite schema v3) — sound table layout (`projects`, `subtitle_cues`, `model_installations`, `processing_jobs`, `language_pack_installations`) with `ON DELETE CASCADE`.
  - `lib/app/theme/app_theme.dart` — clean Material 3 dark/light visual foundation.
  - `lib/features/subtitle_editor/` — good portrait/landscape responsive layout, undo/redo, split/merge, time-shift, and search foundation.
  - `ffmpeg_kit_flutter_new_min` (`com.antonkarpenko:ffmpeg-kit-min:2.2.3`) & `onnxruntime` (`1.4.1`).

### 1.3 Critical Defects Identified in v1.0.0
1. **Per-chunk Whisper Model Reload (`whisper_flutter_new`)**: `whisper_flutter_new`'s `main.cpp` called `whisper_init_from_file()` and `whisper_free()` inside every `transcribe()` call, reloading 75 MB–1.5 GB model weights on every 30s audio chunk, spawning a new Dart isolate per chunk, serializing JSON strings over FFI, and providing zero cancellation or progress callbacks during inference.
2. **Broken `MediaInspector` on Android**: `MediaInspector.inspectMedia` invoked `Process.run('ffprobe', ...)` which fails on Android (no shell `ffprobe` binary), silently falling back to a file-size bitrate guess (`size / 187500`). Meanwhile `ffmpeg_kit_flutter_new_min` already bundles `FFprobeKit.getMediaInformation`.
3. **Duplicated & Memory-Heavy ONNX Translation Loop**: `OnnxTranslationEngine` and `BackgroundTranslationService` duplicated the exact Seq2Seq decoder loop and mixed-script segmentation. Worse, `decOutputs[0]!.value` allocated nested Dart `List<List<List<double>>>` tensors of shape `[1, step+1, vocab_size]` (~60k+ floats) on every single decoded token, and NLLB-200 language prefix tokens were unhandled despite NLLB-200 being listed in the catalog.
4. **Hardcoded / Fabricated Hardware Telemetry**: `DeviceInfoService.getDiagnostics()` hardcoded `ramTelemetry: 'Available System Memory: Normal (~4-8 GB+)'` and guessed `thermalStatus` from `batteryLevel < 20`.
5. **No Android Foreground Service or Thermal Governance**: Long-running jobs ran only in Dart memory without a Foreground Service notification or wake lock, risking OS termination when backgrounded, and lacked thermal throttling or performance profiles.
6. **Missing 2.0 Capabilities**: No Rust queue orchestration, no native VAD or chunk-overlap deduplication, no cloud/user-hosted inference backend, no bilingual export/view mode, no multi-file batch import, no job priority/reorder/pause/resume mid-queue, and no Android Keystore protection for API keys.

---

## 2. Phase 2: Hybrid Native Architecture

### 2.1 Language Responsibilities

| Layer | Language | Binary / Artifact | Responsibilities |
| :--- | :--- | :--- | :--- |
| **UI & App** | Flutter / Dart | `libapp.so` | Material 3 UI, Riverpod state, GoRouter navigation, SQLite persistence, video playback, subtitle editor, Dio HTTP client for Cloud/Server & model downloads |
| **Native Processing Engine** | C++17 / C++20 | `libai_sub_engine.so` | Persistent `whisper.cpp` context lifecycle, RAM pre-check, streaming 16kHz PCM window reads, energy/ZCR VAD, overlap chunking & boundary word deduplication, atomic cancellation, real progress callbacks, ARM64 NEON/FP16 optimizations, zero-copy ONNX logit argmax |
| **Background Orchestrator** | Rust | `libai_sub_rust.so` | Thread-safe priority batch queue, pause/resume/cancel coordination, chunk scheduling, EMA-based ETA & RTF calculation, exponential-backoff retry state, thermal/profile thread governor, crash recovery state validation |
| **Android Platform** | Kotlin | `MainActivity.kt` + services | `SubtitleForegroundService` (live notifications + WakeLock), `HardwareMonitor` (`ActivityManager`, `PowerManager`, `BatteryManager`, `StatFs`, NNAPI/Vulkan probes), `StorageService` (MediaStore + SAF), `SecureStorageService` (Android Keystore AES-256-GCM) |
| **Optional Cloud Server** | Python | `server/app.py` | Optional self-hosted FastAPI server supporting `faster-whisper` (CTranslate2 GPU/CPU) + HuggingFace/CTranslate2 translation for PC, Termux, LAN, or Colab |

### 2.2 Cross-Language Communication Flow

```text
Flutter UI (Riverpod)
   │
   ├─── Dart FFI ──► libai_sub_rust.so (Queue, Priority, Thermal Profile, Chunk Plan, ETA/RTF)
   │
   ├─── Worker Isolate + Dart FFI ──► libai_sub_engine.so (whisper.cpp model cache, VAD, PCM stream, inference)
   │                                       ▲
   │                                       │ (reads 16kHz WAV/PCM directly from file; zero large buffer copies across FFI)
   │                                       │
   ├─── Worker Isolate + Dart FFI ──► onnxruntime + libai_sub_engine.so (zero-copy logits argmax)
   │
   ├─── MethodChannel / EventChannel ──► Kotlin Platform (ForegroundService, HardwareMonitor, Keystore, MediaStore/SAF)
   │
   └─── Dio (HTTPS/HTTP) ──► Cloud API (OpenAI-compatible) OR User-Hosted Server (server/app.py)
```

### 2.3 FFI & C ABI Contracts
- **C++ (`libai_sub_engine.so`, header `ai_sub_engine.h`)**:
  - `ai_sub_engine_version()`
  - `ai_sub_probe_capabilities(AiSubCapabilities* out)`
  - `ai_sub_load_model(const char* model_path, uint64_t available_ram_bytes, int32_t* out_error_code)`
  - `ai_sub_unload_model()`
  - `ai_sub_is_model_loaded(const char* model_path)`
  - `ai_sub_wav_inspect(const char* wav_path, AiSubAudioInfo* out_info)`
  - `ai_sub_vad_plan_chunks(const char* wav_path, int32_t target_chunk_ms, int32_t overlap_ms, float silence_threshold, AiSubChunkPlan** out_chunks, int32_t* out_count)`
  - `ai_sub_free_chunk_plan(AiSubChunkPlan* chunks)`
  - `ai_sub_transcribe_chunk(const char* wav_path, int32_t start_ms, int32_t end_ms, const char* language, int32_t threads, int32_t translate_to_en, AiSubProgressCb progress_cb, void* user_data, char** out_json)`
  - `ai_sub_request_cancel()` / `ai_sub_reset_cancel()`
  - `ai_sub_free_string(char* ptr)`
  - `ai_sub_argmax_last_logits(const float* logits, int32_t seq_len, int32_t vocab_size, int32_t pad_id, int32_t unk_id)`
- **Rust (`libai_sub_rust.so`, header `ai_sub_rust.h`)**:
  - `rust_sched_init()`
  - `rust_sched_enqueue(id, project_id, priority, total_chunks, model_size_mb, created_ms)`
  - `rust_sched_remove(id)` / `rust_sched_reorder(id, new_priority)`
  - `rust_sched_next_job(max_concurrency, out_buf, buf_len)`
  - `rust_sched_pause(id)` / `rust_sched_resume(id)` / `rust_sched_cancel(id)`
  - `rust_sched_get_control_state(id)` (0=run, 1=pause, 2=cancel)
  - `rust_sched_report_chunk(id, completed_chunks, chunk_duration_ms, audio_chunk_ms)` -> returns JSON metrics (`eta_ms`, `rtf`, `progress`)
  - `rust_sched_recommend_policy(profile, thermal_status, battery_pct, is_charging, available_ram_mb, cpu_cores)` -> returns JSON (`threads`, `chunk_ms`, `max_concurrency`, `throttled`, `recommended_quant`)
  - `rust_sched_compute_sha256_verify(file_path, expected_hex)` -> verifies file checksum in Rust without Dart memory overhead
  - `rust_sched_free_string(ptr)`

### 2.4 Database Schema Migration (v3 -> v4)
Preserves all v1–v3 tables (`projects`, `subtitle_cues`, `model_installations`, `processing_jobs`, `language_pack_installations`) and adds in v4:
- `projects`: `execution_mode TEXT DEFAULT 'local'`, `bilingual_mode INTEGER DEFAULT 0`
- `processing_jobs`: `priority INTEGER DEFAULT 100`, `execution_mode TEXT DEFAULT 'local'`, `performance_profile TEXT DEFAULT 'balanced'`, `rtf REAL`, `paused_at_chunk INTEGER`
- New table `server_configs` (id, name, mode, base_url, port, model_id, translation_model_id, timeout_ms, retry_count, auth_header_name, is_active, created_at, updated_at) — *API keys/tokens stored in Android Keystore via `SecureStorageService`, referenced by `id`, never plaintext in SQLite*.
- New table `processing_benchmarks` (id, job_id, model_id, backend, device_abi, audio_duration_ms, load_time_ms, process_time_ms, rtf, peak_rss_mb, threads, created_at).
- New table `error_logs` (id, source, level, message, details, created_at).
