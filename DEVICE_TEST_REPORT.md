# AI Subtitle Mini 2.0.3 — Device & Test Report

## 1. Automated Unit & Widget Tests (`flutter test`)
- **Result**: **72 / 72 passed** (`flutter analyze --no-fatal-infos`: 0 errors, 0 warnings).
- **Verified in `test/v2_ux_repair_test.dart`, `subtitle_editor_layout_test.dart`, `pipeline_test.dart`, `widget_test.dart`**:
  - Theme transitions across `System Default`, `Light`, `Dark`, and `AMOLED Pure Black` (including `Light -> AMOLED` and `AMOLED -> Light`), plus independent `Apple Liquid Glass` (`LiquidGlassThemeConfig`) and `Haptic Feedback` (`AppHaptics.enabled`) toggles.
  - `AppUpdateService` (`compareSemver`, 24h daily throttle, `"Don't show again"` suppression, `force: true` manual check) and sarcastic `showSarcasticUpdateDialog` widget test.
  - `OnnxTranslationEngine.nllbLangCodes` registry (`en`, `ta`, `hi`, `fr`, `ja`, `ko`, etc.) & `UnigramTokenizer` (`"Tomá?"` encoding + missing-file diagnostics).
  - `SegmentedDownloader` against local `dart:io` `HttpServer` (3-part `Accept-Ranges: bytes` merge + non-Range single-stream fallback).
  - `AppDesktopScrollBehavior` (`PointerDeviceKind.mouse`, `PointerDeviceKind.trackpad`).
  - `CloudTranscriptionProvider.registry` (6 providers) + valid `nbformat: 4` JSON for both `colab/AI_Subtitle_Mini_2_Colab.ipynb` and `kaggle/AI_Subtitle_Mini_2_Kaggle.ipynb`.

## 2. Real Android Device Tests
- **APK Installed**: `release_apks/app-arm64-v8a-release.apk` (`28.6 MB`) via `adb install -r` → `Success`.
- **Theme Switching & Apple Liquid Glass**:
  - Verified Light, Dark, and AMOLED Pure Black modes (`#000000`).
  - Verified toggling **Apple Liquid Glass** (`Settings → Appearance & Language`) enables real translucent `GlassTabBar.bottom`, `StudioAppBar`, specular card borders, `GlassAwareDialogSurface` modals (About dialog), and ambient liquid backdrop across Home, Settings, Cloud Transcription, and Remote Server screens in both Dark and Light brightness.
- **About & Daily GitHub Update Checker**:
  - Verified `Settings → About AI Subtitle Mini` displays `v2.0.3`, GitHub ID `@margacis2`, repository link, and contributor note.
  - Verified `Check for Updates Now` completes live GitHub release check cleanly.
- **NLLB-200 Offline Translation**:
  - Verified `NLLB-200 Multilingual` pack selection reveals searchable **Source Language** (`English · EN`) and **Target Language** (`Tamil (தமிழ்) · TA`) pickers.
  - Executed **live offline `EN → TA` ONNX inference** over 15 cues on Android (`Translated 7/15 cues...` → `15/15` completed cleanly, producing valid Tamil Unicode subtitles).
- **Cloud & Browser Transcription Screen**:
  - Verified Google Colab, Kaggle Notebooks, and browser-based providers render cleanly with `Open in Browser` and `Import SRT/VTT` actions.
- **Video Player**:
  - Verified portrait & landscape video playback UI (`-5s`/`+5s`, `CC`, `Mute`, `1.0x`, `Fullscreen`) with responsive subtitle overlay.

## 3. External Service Accessibility Checks (`curl.exe`)
- `https://earscribe.app/` → **HTTP 200**
- `https://whisper.niclasberger.de/` → **HTTP 200**
- `https://whisperweb.dev/` → **HTTP 200**
- `https://soundtools.io/speech-to-text/` → **HTTP 403** to headless `curl` (bot/WAF filter; accessible in standard desktop/mobile browsers).

## 4. Not Executed / Platform Gaps
- **Windows Desktop Build (`flutter build windows --release`)**: Failed on this workstation (`Unable to find suitable Visual Studio toolchain`); Linux and macOS builds were not run on this Windows host.
- **Additional live NLLB pairs (`ta->en`, `en->hi`, `en->fr`, `en->ja`, `en->ko`) & live Colab/Kaggle dataset upload**: `en -> ta` was executed live on an Android device; the other pairs share the same validated `nllbLangCodes` registry and `OnnxTranslationEngine` decoder path, and were not separately executed end-to-end on-device.
