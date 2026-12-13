# AI Subtitle Mini 2.0 — Verification, APK Size & Benchmark Report

## 1. Automated Verification Summary
- **Static Analysis (`flutter analyze`)**: 0 errors, 0 warnings (only 33 Flutter 3.47+ deprecation `info` notices from `package:flutter/material.dart` / `RadioListTile.groupValue`).
- **Flutter Unit & Widget Tests (`flutter test`)**: **49 / 49 tests passed** across:
  - `test/pipeline_test.dart`
  - `test/real_inference_evidence_test.dart`
  - `test/subtitle_editor_layout_test.dart`
  - `test/widget_test.dart`
  - `test/v2_architecture_test.dart`
- **Rust Cross-Compilation & Test Compilation**: `cargo build --release` succeeded with 0 warnings for `aarch64-linux-android`, `armv7-linux-androideabi`, and `x86_64-linux-android`; `cargo test --no-run --target aarch64-linux-android` compiled the 5 Rust unit tests cleanly. *(On-host execution of `cargo test` was skipped because Windows MSVC `link.exe` is not installed on this machine.)*
- **Python Backend Syntax Check (`python -m py_compile server/app.py`)**: Exited with code 0.

## 2. APK Size Report (`2.0.0+2`, `applicationId: com.aisubtitle.ai_subtitle_studio`)

| Artifact | Path | Exact Size | Notes |
| :--- | :--- | ---: | :--- |
| **ARM64 Release** | `release_apks/AI_Sub_Mini-2.0.0-arm64-v8a.apk` | 29,291,122 B (27.93 MB) | `versionCode: 2002` |
| **ARMv7 Release** | `release_apks/AI_Sub_Mini-2.0.0-armeabi-v7a.apk` | 35,624,590 B (33.97 MB) | `versionCode: 1002` |
| **x86_64 Release** | `release_apks/AI_Sub_Mini-2.0.0-x86_64.apk` | 24,579,561 B (23.44 MB) | `versionCode: 4002` |
| **Universal Release** | `release_apks/AI_Sub_Mini-2.0.0-universal.apk` | 75,631,137 B (72.13 MB) | `versionCode: 2` |
| **Debug APK** | `build/app/outputs/flutter-apk/app-debug.apk` | 146,972,473 B (140.16 MB) | Unsplit debug |

> **Signing Note**: No original v1.0.0 release keystore was present in the repository (`build.gradle.kts` used debug signing). These APKs use the debug signing config unless `android/key.properties` is provided; therefore, an in-place upgrade over an installation signed with a different keystore requires uninstalling the old build first.

## 3. Native Library Size Report (`arm64-v8a` inside `AI_Sub_Mini-2.0.0-arm64-v8a.apk`)

| Native Library | Raw Size | Compressed ZIP Size | Purpose |
| :--- | ---: | ---: | :--- |
| `libonnxruntime.so` | 14,203,216 B | 5,026,967 B | ONNX Runtime Mobile (translation) |
| `libflutter.so` | 11,346,352 B | 5,405,008 B | Flutter engine |
| `libavcodec.so` | 8,790,584 B | 4,783,094 B | FFmpegKit media codec |
| `libapp.so` | 8,127,448 B | 3,288,053 B | Dart AOT application |
| `libavfilter.so` | 2,888,432 B | 1,189,114 B | FFmpegKit filters |
| `libavformat.so` | 2,186,464 B | 1,084,057 B | FFmpegKit mux/demux |
| `libc++_shared.so` | 1,253,544 B | 397,503 B | LLVM C++ shared STL |
| `libavutil.so` | 554,840 B | 238,084 B | FFmpegKit utilities |
| `libswscale.so` | 535,968 B | 231,392 B | FFmpegKit scaling |
| **`libai_sub_engine.so`** | **514,648 B** | **241,075 B** | **C++17 whisper.cpp + VAD + streaming WAV + argmax** |
| `libffmpegkit.so` | 463,704 B | 186,036 B | FFmpegKit JNI wrapper |
| **`libai_sub_rust.so`** | **370,344 B** | **190,259 B** | **Rust scheduler, thermal governor & SHA-256** |
| `libdartjni.so` | 131,400 B | 26,052 B | Dart JNI bridge |
| `libswresample.so` | 72,312 B | 34,019 B | FFmpegKit resampler |
| `libavdevice.so` | 55,328 B | 22,604 B | FFmpegKit device IO |
| `libffmpegkit_abidetect.so` | 30,232 B | 10,575 B | FFmpegKit ABI probe |
| `libdatastore_shared_counter.so` | 7,784 B | 2,859 B | AndroidX DataStore |

*Note: Zero duplicate `libwhisper.so` exists; `whisper_flutter_new` was removed and replaced by `libai_sub_engine.so`.*

## 4. Device Testing & Benchmark Status
- **Tested Android Device**: **TECNO KI8** (Android 13, ARM64, device ID `098263138D020928`).
- **Side-by-Side Installation**: `com.aisubtitle.ai_subtitle_studio.v2` (`2.0.0+2`, `AI_Sub_Mini-2.0.0-arm64-v8a.apk`) installed cleanly alongside `com.aisubtitle.ai_subtitle_studio` (`1.0.0`) via `applicationIdSuffix = ".v2"` in `android/app/build.gradle.kts`.
- **App Launch**: Launched `MainActivity` cleanly (`PID 11163`, Impeller OpenGLES backend, zero fatal runtime/JNI errors in `logcat`).
- **On-Device Rust Native Unit Tests**: Executed `aarch64-linux-android` test binary directly on `TECNO KI8`: **5 / 5 passed** (`test_chunk_ema_eta_and_rtf`, `test_pause_resume_cancel`, `test_priority_and_concurrency`, `test_thermal_policy_throttling`, `test_sha256_vectors_and_file`).
- **Live Audio/Video Benchmarks**: Not yet executed in this session (requires downloading a Whisper model on-device in **AI Speech Models** and running a media transcription job; results will be recorded automatically under **History & Benchmarks**).
