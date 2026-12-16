<div align="center">

<img src="assets/images/app_logo.png" width="110" alt="AI Subtitle Mini 2.0.3 logo" />

# AI Subtitle Mini 2.0.3

**A local-first, AI-powered subtitle creation, translation, and editing studio.**

Transcribe audio and video with Whisper, translate subtitles with offline neural models, edit subtitle cues with synchronized Media3 playback, and optionally use cloud, Colab/Kaggle notebooks, or self-hosted inference.

[![Version](https://img.shields.io/badge/Version-2.0.3-6366F1)](https://github.com/margacis2/AI_Subtitle_mini/releases/tag/v2.0.3)
[![Flutter](https://img.shields.io/badge/Flutter-Application-02569B?logo=flutter&logoColor=white)](https://flutter.dev/)
[![Dart](https://img.shields.io/badge/Dart-UI_%26_Logic-0175C2?logo=dart&logoColor=white)](https://dart.dev/)
[![C++17](https://img.shields.io/badge/C%2B%2B17-whisper.cpp-00599C?logo=cplusplus&logoColor=white)](https://isocpp.org/)
[![Rust](https://img.shields.io/badge/Rust-Orchestrator-DEA584?logo=rust&logoColor=black)](https://www.rust-lang.org/)
[![Kotlin](https://img.shields.io/badge/Kotlin-Android_Platform-7F52FF?logo=kotlin&logoColor=white)](https://kotlinlang.org/)
[![Python](https://img.shields.io/badge/Python-Optional_Server-3776AB?logo=python&logoColor=white)](https://www.python.org/)
[![Android](https://img.shields.io/badge/Platform-Android-3DDC84?logo=android&logoColor=black)](https://www.android.com/)
[![License](https://img.shields.io/badge/License-See%20Repository-lightgrey)](LICENSE)

</div>

---

## Screenshots (v2.0.3)

| Home | Media Library | Create | Processing | Settings |
| :---: | :---: | :---: | :---: | :---: |
| <img src="screenshot/v2_ux_home.png" width="165" alt="Home Screen" /> | <img src="screenshot/v2_ux_library.png" width="165" alt="Media Library" /> | <img src="screenshot/v2_ux_create.png" width="165" alt="New Transcription" /> | <img src="screenshot/v2_ux_processing.png" width="165" alt="Processing Queue" /> | <img src="screenshot/v2_ux_settings.png" width="165" alt="Settings" /> |

---

## About

AI Subtitle Mini is a subtitle application built with Flutter and native Android components. It combines on-device speech recognition, neural machine translation, subtitle editing, and video playback in one workflow.

The app is designed around local processing: users can run supported AI models on their device without sending media to a cloud service. Optional integrations are available for users who want to use a remote GPU, a personal server, or an external browser-based transcription service.

> **Privacy note:** Local processing does not require uploading media. If you choose a cloud notebook, external website, or remote server, the media you send to that service leaves your device and is subject to that provider's policies.

## Features

### Speech-to-text transcription

- Whisper-based speech recognition using `whisper.cpp`.
- Native C++17 inference engine with ARM64 NEON optimization.
- Available model families include Tiny, Base, Small, and Medium; actual availability depends on the model files installed on the device.
- Automatic language detection and optional language selection.
- Voice Activity Detection in both on-device and Faster-Whisper server workflows.
- Audio and video media workflows.

### Offline & online subtitle translation

- ONNX Runtime-based offline translation.
- NLLB-200 multilingual model support with searchable source- and target-language selection.
- Segmented parallel model downloader with pause/resume, real MB/s speed, and ETA.
- Optional free online subtitle translation inside the Subtitle Editor.
- Quantized model support where a compatible model pack is provided.

The repository's device test report records a successful offline English-to-Tamil translation run covering 15 subtitle cues. Other language pairs should be considered model-dependent unless separately tested.

### Subtitle editor

- Import existing subtitle files.
- Edit subtitle text and cue timing.
- Translate subtitle cues.
- Preview subtitles with synchronized video playback.
- Export supported subtitle formats.

| Format | Import | Export |
|---|:---:|:---:|
| SRT | Yes | Yes |
| VTT | Yes | Yes |
| ASS | Yes | Yes |
| TXT | Yes | Yes |

### Video playback

- AndroidX Media3 / ExoPlayer-based playback.
- Responsive subtitle overlay and visibility (`CC`) control.
- Fullscreen playback.
- Playback speed controls (`0.5x`–`2.0x`).
- Five-second seek controls (`-5s` / `+5s`).
- Mute control.
- Portrait and landscape layouts.

### Media and batch workflow

- Browse supported media and subtitle files via MediaStore & SAF.
- Select files for processing.
- Queue and batch-processing workflows with selection controls.
- Import subtitle files into the editor.

Available file access depends on Android storage permissions and the files selected through Android's Storage Access Framework.

### Themes, Liquid Glass, Haptics & Updates

- Unified Material 3 design system across all screens, dialogs, bottom sheets, and navigation.
- Four independent brightness options: **System Default**, **Light**, **Dark**, and **AMOLED Pure Black (`#000000`)**.
- Optional **Apple Liquid Glass** mode in Settings (`liquid_glass_widgets`): renders a translucent floating `GlassTabBar.bottom` dock, `StudioAppBar`, specular card borders, `GlassAwareDialogSurface` modals, and a luminous ambient backdrop across the app.
- Built-in **Haptic Feedback** across navigation, toggles, player controls, and actions (with a toggle in Settings).
- **Daily GitHub Update Checker**: Checks GitHub Releases once per day when online with a sarcastic popup (`Update Now`, `Update Later`, and `Don't show again` checkbox), plus manual update checking and About info (`@margacis2`) in Settings.

### Optional cloud and remote processing

AI Subtitle Mini includes a Cloud & Browser Transcription area with integrations for:

| Service | Workflow |
|---|---|
| Google Colab | Run [colab/AI_Subtitle_Mini_2_Colab.ipynb](colab/AI_Subtitle_Mini_2_Colab.ipynb) on a cloud runtime |
| Kaggle Notebooks | Run [kaggle/AI_Subtitle_Mini_2_Kaggle.ipynb](kaggle/AI_Subtitle_Mini_2_Kaggle.ipynb) using Kaggle resources |
| EarScribe | Open the external browser service |
| Whisper Web | Open the external browser service |
| Whisper Online | Open the external browser service |
| SoundTools | Open the external browser service |

These integrations open external services; they do not mean that the app automatically uploads media to them. You choose and perform the upload in the external service, then import the generated SRT/VTT back into the app.

Cloud GPU availability, quotas, account requirements, file limits, and privacy policies are controlled by each provider and may change.

### Self-hosted inference server

The repository includes an optional FastAPI server (`server/app.py`) for users who want to run transcription on their own PC, compatible Linux environment, or supported cloud runtime.

The documented API includes:

| Endpoint | Method | Purpose |
|---|---|---|
| `/health` | GET | Server health and device information |
| `/v1/capabilities` | GET | Server capabilities |
| `/v1/models` | GET | Available transcription models |
| `/v1/jobs` | POST | Submit an asynchronous transcription job |
| `/v1/jobs/{job_id}` | GET | Read job status and result |
| `/v1/jobs/{job_id}/events` | GET | Receive progress updates through SSE |
| `/v1/jobs/{job_id}/cancel` | POST | Request job cancellation |
| `/v1/audio/transcriptions` | POST | Synchronous transcription |
| `/v1/translate` | POST | Optional server-side text translation |

The server supports Faster-Whisper model choices including Tiny, Base, Small, Medium, and Large-v3. Actual GPU acceleration depends on the host's hardware and installed dependencies.

See [docs/SERVER_SETUP_GUIDE.md](docs/SERVER_SETUP_GUIDE.md) for setup instructions.

## Technology stack

| Technology | Role |
|---|---|
| Flutter / Dart | Application UI and application logic |
| C++17 | Native speech-processing engine |
| whisper.cpp | On-device speech recognition |
| Rust | Queue orchestration and SHA-256 verification |
| Kotlin | Android platform integration (SAF, MediaStore, Foreground Service) |
| ONNX Runtime | Offline neural translation |
| FFmpeg | Media and audio processing |
| SQLite | Local application data |
| Python / FastAPI | Optional self-hosted inference API |
| Faster-Whisper | Server-side transcription |

## Download and install

Download an available APK from the project's [GitHub Releases](https://github.com/margacis2/AI_Subtitle_mini/releases).

Choose the APK that matches your device architecture:

- `arm64-v8a` — most modern Android phones.
- `armeabi-v7a` — compatible 32-bit ARM devices.
- `x86_64` — compatible x86-64 devices and emulators.

Install the APK using Android's package installer. Android may ask you to allow installation from the app or browser used to download it.

> **Upgrading from v1.x (Important):** If you encounter **`INSTALL_FAILED_UPDATE_INCOMPATIBLE`** or *"App not installed as package conflicts with an existing package"* when installing `2.0.x` over an older `1.x` build, export any `.srt` files you need, uninstall the previous version once, and then install `2.0.2`:
>
> **`adb uninstall com.aisubtitle.ai_subtitle_studio`**
>
> *(Or uninstall the existing **AI Subtitle Mini** app from your phone's Settings before installing the new APK.)*

## Build from source

### Requirements

Install the following tools before building:

- Flutter SDK compatible with the version specified by the project.
- Android SDK and Android build tools.
- Android NDK and CMake versions required by the Android Gradle configuration.
- A compatible JDK.
- Rust toolchain if building components that use Rust.

Check the repository's Gradle files, `local.properties`, and native build configuration for the exact toolchain versions used by the current checkout.

### Clone the repository

```bash
git clone https://github.com/margacis2/AI_Subtitle_mini.git
cd AI_Subtitle_mini
```

### Install Flutter dependencies

```bash
flutter pub get
```

### Run static analysis and tests

```bash
flutter analyze --no-fatal-infos
flutter test
```

### Build a release APK

```bash
flutter build apk --release --split-per-abi
```

Flutter writes the generated APKs under:

```text
build/app/outputs/flutter-apk/
```

Build output and supported ABIs depend on the local Android toolchain and project configuration.

## Run the optional server

The server setup below is for a host machine, not a requirement for local Android transcription or translation.

### 1. Create a Python environment

From the repository root:

```bash
cd server
python -m venv .venv
```

Activate it:

**Windows PowerShell**

```powershell
.venv\Scripts\Activate.ps1
```

**Linux**

```bash
source .venv/bin/activate
```

### 2. Install dependencies

```bash
pip install -r requirements.txt
```

### 3. Configure optional authentication

Set a bearer token before starting the server.

**Windows PowerShell**

```powershell
$env:AISUB_API_TOKEN = "replace-with-a-long-random-secret"
```

**Linux**

```bash
export AISUB_API_TOKEN="replace-with-a-long-random-secret"
```

If no token is configured, the server's authentication dependency allows requests without a bearer token. Do not expose such an instance to an untrusted network.

### 4. Start the server

```bash
python app.py
```

The default address is:

```text
http://127.0.0.1:8000
```

For a phone to connect to a server running on another device on the same Wi-Fi network, use the host device's LAN IP address and allow the server port through its firewall.

Then configure the server in AI Subtitle Mini under **Cloud & Server Settings** and use **Test Connection**.

For Termux limitations, Colab tunnelling, API details, and further configuration, read the [Server Setup Guide](docs/SERVER_SETUP_GUIDE.md).

## Project documentation

- [Privacy Policy](PRIVACY_POLICY.md)
- [Implementation Report](IMPLEMENTATION_REPORT.md)
- [Device Test Report](DEVICE_TEST_REPORT.md)
- [Cloud Provider Comparison](CLOUD_PROVIDER_COMPARISON.md)
- [User-hosted Server Setup Guide](docs/SERVER_SETUP_GUIDE.md)

## Test status

The repository's implementation and device reports document the following results for the `2.0.3` build:

| Check | Reported result |
|---|---|
| Flutter automated tests | 72 / 72 passed |
| Flutter static analysis | 0 errors and 0 warnings |
| ARM64 release APK installation | Successful on a physical Android device |
| Offline English-to-Tamil ONNX translation | 15 / 15 subtitle cues completed |
| Apple Liquid Glass & Theme switching | Verified on device (Light / Dark / AMOLED + Liquid Glass) |
| About, Guide links & GitHub update check | Verified (`compareSemver`, daily throttle, widget popup test + device check) |
| Video playback UI | Verified in portrait and landscape |
| Cloud/browser transcription screen | Verified |
| Windows desktop release build | Not verified; Visual Studio toolchain was unavailable |

These are results from the project's reports, not a guarantee that every device, model, language pair, or operating-system version has been tested.

### Reported Android APK sizes

| ABI | Reported size |
|---|---:|
| ARM64-v8a | 28.6 MB |
| ARMv7 | 34.7 MB |
| x86_64 | 24.1 MB |

APK sizes can change with source code, dependencies, model packaging, and build configuration.

## Privacy and security

Read the full [Privacy Policy](PRIVACY_POLICY.md) for complete details. Key principles:

- Local AI processing is available for supported workflows and installed models.
- Media is not automatically sent to the listed cloud/browser providers merely because their entries appear in the app.
- A remote server receives the media submitted to it for processing.
- External websites and cloud notebooks have their own data handling and retention policies.
- Keep server authentication enabled when the server is reachable by other devices.
- Do not publish API tokens, private media, or server credentials in issues or source control.

## Contributing

Bug reports, fixes, and feature contributions are welcome.

1. Fork the repository.
2. Create a branch for your change.
3. Make the change and add or update tests where appropriate.
4. Run `flutter analyze --no-fatal-infos` and `flutter test`.
5. Open a pull request with a clear description and reproduction steps for any bug fix.

## License

Check the repository's [LICENSE](LICENSE) file for the applicable license and terms of use. If the repository does not contain a license file, the project should not be assumed to be open source under a particular license.

---

<div align="center">

**AI Subtitle Mini**

*Your subtitles. Your models. Your control.*

[GitHub Repository](https://github.com/margacis2/AI_Subtitle_mini)

</div>
