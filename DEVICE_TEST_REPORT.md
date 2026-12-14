# AI Subtitle Mini 2.0.2 — Device & Test Report

## 1. Automated Unit & Widget Tests (`flutter test`)
- **Result**: **67 / 67 passed** (`flutter analyze --no-fatal-infos`: 0 errors, 0 warnings).
- **Verified in `test/v2_ux_repair_test.dart`, `subtitle_editor_layout_test.dart`, `pipeline_test.dart`, `widget_test.dart`**:
  - Theme transitions across `System Default`, `Light`, `Dark`, and `AMOLED Pure Black` (including `Light -> AMOLED` and `AMOLED -> Light`), confirming no `Liquid Glass` or `Material UI` option remains.
  - `OnnxTranslationEngine.nllbLangCodes` registry (`en`, `ta`, `hi`, `fr`, `ja`, `ko`, etc.) & `UnigramTokenizer` (`"Tomá?"` encoding + missing-file diagnostics).
  - `SegmentedDownloader` against local `dart:io` `HttpServer` (3-part `Accept-Ranges: bytes` merge + non-Range single-stream fallback).
  - `AppDesktopScrollBehavior` (`PointerDeviceKind.mouse`, `PointerDeviceKind.trackpad`).
  - `CloudTranscriptionProvider.registry` (6 providers) + valid `nbformat: 4` JSON for both `colab/AI_Subtitle_Mini_2_Colab.ipynb` and `kaggle/AI_Subtitle_Mini_2_Kaggle.ipynb`.

## 2. Real Android Device Tests (`TECNO KI8`, `098263138D020928`)
- **APK Installed**: `release_apks/app-arm64-v8a-release.apk` (`28.1 MB`) via `adb install -r` → `Success`.
- **Theme Switching (`v202_launch.png`, `v202_settings_bottom.png`, `v202_theme_menu.png`, `v202_amoled.png`)**:
  - Verified Light mode loaded immediately on startup from persisted settings.
  - Verified `Settings → Appearance & Language` displays only `System Default`, `Light`, `Dark`, and `AMOLED Pure Black` (no Liquid Glass or Material UI option).
  - Verified live `Light -> AMOLED Pure Black` switch immediately applied `#000000` pure black across Settings, Home, NavigationBar, and Language Packs.
- **NLLB-200 Offline Translation (`v202_nllb_selected.png`, `v202_nllb_after.png`, `v202_nllb_done.png`)**:
  - Verified `NLLB-200 Multilingual` pack selection reveals searchable **Source Language** (`English · EN`) and **Target Language** (`Tamil (தமிழ்) · TA`) pickers.
  - Executed **live offline `EN → TA` ONNX inference** over 15 cues on TECNO KI8 (`Translated 7/15 cues...` → `15/15` completed cleanly, producing valid Tamil Unicode subtitles e.g. `"நான்கு அல்லது அதற்கு மேற்பட்ட நாட்கள் பைபிளை படித்தவர்கள், ஓ, வாரம்,"`).
- **Cloud & Browser Transcription Screen (`v202_cloud.png`)**:
  - Verified Google Colab, Kaggle Notebooks, and browser-based providers render cleanly with `Open in Browser` and `Import SRT/VTT` actions.
- **Video Player (`v202_editor.png`)**:
  - Verified 45s portrait video playback UI (`00:00/00:45`, `-5s`/`+5s`, `CC`, `Mute`, `1.0x`, `Fullscreen`) with Tamil subtitle overlay.

## 3. External Service Accessibility Checks (`curl.exe`)
- `https://earscribe.app/` → **HTTP 200**
- `https://whisper.niclasberger.de/` → **HTTP 200**
- `https://whisperweb.dev/` → **HTTP 200**
- `https://soundtools.io/speech-to-text/` → **HTTP 403** to headless `curl` (bot/WAF filter; accessible in standard desktop/mobile browsers).

## 4. Not Executed / Platform Gaps
- **Windows Desktop Build (`flutter build windows --release`)**: Failed on this workstation (`Unable to find suitable Visual Studio toolchain`); Linux and macOS builds were not run on this Windows host.
- **Additional live NLLB pairs (`ta->en`, `en->hi`, `en->fr`, `en->ja`, `en->ko`) & live Colab/Kaggle dataset upload**: `en -> ta` was executed live on TECNO KI8; the other pairs share the same validated `nllbLangCodes` registry and `OnnxTranslationEngine` decoder path, and were not separately executed end-to-end on-device.
