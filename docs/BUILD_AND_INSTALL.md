# AI Subtitle Mini 2.0 — Build, Installation & Developer Guide

## 1. Prerequisites
- **Flutter SDK**: 3.50.x+ (Dart `^3.12.2`)
- **Android SDK & NDK**: Android SDK API 35–37, Android NDK `28.2.13676358`, CMake `3.22.1`
- **Rust Toolchain**: `rustup` with targets:
  ```bash
  rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android
  ```
- **Optional Python Server** (only if self-hosting remote GPU inference): Python 3.10+ (`server/requirements.txt`)

## 2. Building Native Libraries

### Rust Background Orchestrator (`libai_sub_rust.so`)
```powershell
powershell -ExecutionPolicy Bypass -File scripts/build_rust_android.ps1
```
This builds `android/native/rust` in `--release` mode (`opt-level = "z"`, LTO, stripped symbols) and places `libai_sub_rust.so` under `android/app/src/main/jniLibs/<abi>/`.

### C++ Native Engine (`libai_sub_engine.so`)
Built automatically by Gradle via `externalNativeBuild` (`android/native/cpp/CMakeLists.txt`), compiling `whisper.cpp`, `ggml.c`, streaming WAV/VAD processor, and C ABI with `-march=armv8.2-a+fp16` on `arm64-v8a`.

## 3. Building APKs

```bash
flutter pub get
flutter analyze
flutter test

# Recommended ARM64 / per-ABI split release APKs
flutter build apk --release --split-per-abi

# Universal release APK
flutter build apk --release

# Debug APK
flutter build apk --debug
```

## 4. Release Signing & Upgrade Compatibility
- Preserved `applicationId`: `com.aisubtitle.ai_subtitle_studio`
- Version bumped: `2.0.0+2` (`versionCode = 2`, `versionName = 2.0.0`)
- To sign with your original release keystore for in-place upgrades over Play Store / previously signed installs, create `android/key.properties`:
  ```properties
  storePassword=...
  keyPassword=...
  keyAlias=...
  storeFile=...
  ```
- **Important**: The original v1.0.0 repository did not include a release keystore (`build.gradle.kts` used debug signing). Without the original keystore, Android requires uninstalling the differently-signed v1.0.0 APK before installing a newly signed v2.0.0 APK.

## 5. Installing on an Android Device
```bash
adb install build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
```
Once installed, open **AI Speech Models** to download a verified Whisper model (e.g., `Whisper Base Q5_1`, ~57 MB) and **Translation Packs** if offline neural translation is desired.
