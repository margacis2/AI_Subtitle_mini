# AI Subtitle Mini 2.0.2 — Implementation Report

**Repository**: https://github.com/margacis2/AI_Subtitle_mini  
**Package ID**: `com.aisubtitle.ai_subtitle_studio`  
**Version**: `2.0.0+200`

---

## 1. Root Causes & Fixes (2.0.2)

### A. Theme Cleanup (Removed Liquid Glass & Material UI Options)
- **Original Root Cause**: `AppThemeStyle` (`liquidGlass` / `studio`), `LiquidGlassSurface`, `liquidGlassDarkTheme`, `liquidGlassLightTheme`, `amoledLiquidGlassTheme`, and `useAmoledBlack` created conflicting theme paths and unnecessary visual complexity.
- **Files Modified**:
  - [user_settings.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/domain/entities/user_settings.dart)
  - [providers.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/features/providers.dart)
  - [app_theme.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/app/theme/app_theme.dart)
  - [app_tokens.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/app/theme/app_tokens.dart)
  - [app.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/app/app.dart)
  - [main_shell.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/app/shell/main_shell.dart)
  - [settings_screen.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/features/settings/presentation/settings_screen.dart)
  - [app_language_screen.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/features/settings/presentation/app_language_screen.dart)
- **Actual Fix**: Removed `AppThemeStyle` and all Liquid Glass widgets/themes completely. Kept a single unified Material 3 design system with 4 independent `AppBrightnessPreference` options: **System Default**, **Light**, **Dark**, and **AMOLED Pure Black** (`#000000` scaffold + coordinated dark surfaces).

### B. NLLB-200 Source & Target Language Selection
- **Original Root Cause**: In `SubtitleEditorScreen._openTranslateSheet()`, selecting an installed **NLLB-200 Multilingual** pack displayed no source or target language selector and passed `pack.sourceLang` (`multi`) / `pack.targetLang` (`multi`) directly to ONNX inference.
- **Files Modified**:
  - [onnx_translation_engine.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/native/translation/onnx_translation_engine.dart)
  - [subtitle_editor_screen.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/features/subtitle_editor/presentation/subtitle_editor_screen.dart)
- **Actual Fix**: Exposed `OnnxTranslationEngine.nllbLangCodes` (25 verified Flores-200 mappings) and added searchable **Source Language** and **Target Language** pickers (`showLanguagePickerSheet`) inside the Offline Pack flow whenever a multilingual pack is selected, disabling the Translate button if source == target and passing the chosen codes directly into `BackgroundTranslationService.translateCues`.

### C. Desktop Mouse-Wheel, Scrollbars & Responsive Layout
- **Files Modified**:
  - [app.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/app/app.dart) (`AppDesktopScrollBehavior` with `PointerDeviceKind.mouse`, `PointerDeviceKind.trackpad`, and desktop `Scrollbar` builder)
  - [app_tokens.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/app/theme/app_tokens.dart) (`DesktopResponsiveBody` max-width 960 constraint)
  - [subtitle_editor_screen.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/features/subtitle_editor/presentation/subtitle_editor_screen.dart) (`Scrollbar` on cue list + `SingleChildScrollView` in Translate sheet)

### D. Cloud Transcription Provider System, Kaggle Notebook & Unified Import
- **Files Created / Modified**:
  - [AI_Subtitle_Mini_2_Kaggle.ipynb](file:///c:/Users/margacis/Downloads/ai_sub_/kaggle/AI_Subtitle_Mini_2_Kaggle.ipynb)
  - [cloud_transcription_providers.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/domain/services/cloud_transcription_providers.dart)
  - [colab_transcription_screen.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/features/colab/presentation/colab_transcription_screen.dart)
  - [home_screen.dart](file:///c:/Users/margacis/Downloads/ai_sub_/lib/features/home/presentation/home_screen.dart)
- **Actual Fix**: Added a centralized `CloudTranscriptionProvider.registry` covering Google Colab, Kaggle Notebooks, EarScribe, Whisper Web, Whisper Online, and SoundTools with external browser launching (Android intent + Windows/Linux/macOS desktop `Process.run`) and unified SRT/VTT/ASS/TXT import directly into `SubtitleEditorScreen`.

---

## 2. Build Artifacts

- `flutter analyze --no-fatal-infos`: **0 errors, 0 warnings**
- `flutter test`: **67/67 passed**
- Android Split-ABI Release APKs (`release_apks/`):
  - `app-arm64-v8a-release.apk`: **28.1 MB**
  - `app-armeabi-v7a-release.apk`: **34.1 MB**
  - `app-x86_64-release.apk`: **23.6 MB**
- Windows Desktop (`flutter build windows --release`): **Blocked on this workstation** (`Unable to find suitable Visual Studio toolchain`).
