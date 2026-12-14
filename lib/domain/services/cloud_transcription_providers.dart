enum CloudProviderType {
  notebookCloud,
  browserLocal,
}

class CloudTranscriptionProvider {
  final String id;
  final String name;
  final CloudProviderType type;
  final String officialUrl;
  final String processingMethod;
  final String freeTierLimitations;
  final String supportedInputTypes;
  final String supportedOutputFormats;
  final bool registrationRequired;
  final String privacyDescription;
  final String integrationStatus;
  final List<String> labels;
  final String instructions;

  const CloudTranscriptionProvider({
    required this.id,
    required this.name,
    required this.type,
    required this.officialUrl,
    required this.processingMethod,
    required this.freeTierLimitations,
    required this.supportedInputTypes,
    required this.supportedOutputFormats,
    required this.registrationRequired,
    required this.privacyDescription,
    required this.integrationStatus,
    required this.labels,
    required this.instructions,
  });

  static const List<CloudTranscriptionProvider> registry = [
    CloudTranscriptionProvider(
      id: 'google_colab',
      name: 'Google Colab Notebook',
      type: CloudProviderType.notebookCloud,
      officialUrl:
          'https://colab.research.google.com/github/margacis2/AI_Subtitle_mini/blob/main/colab/AI_Subtitle_Mini_2_Colab.ipynb',
      processingMethod: 'Cloud GPU / CPU (Faster-Whisper Notebook)',
      freeTierLimitations:
          'GPU runtime availability and session duration depend on Google account & current Colab quotas; recommended <= 300 MB upload.',
      supportedInputTypes: 'MP4, MKV, AVI, MOV, WEBM, MP3, WAV, M4A, AAC, FLAC, OGG',
      supportedOutputFormats: 'SRT, VTT',
      registrationRequired: true,
      privacyDescription:
          'Media is uploaded explicitly by you inside Google Colab. This app never uploads media automatically.',
      integrationStatus: 'External browser notebook + SRT/VTT import',
      labels: ['External browser', 'Cloud processing', 'Account required', 'Limited free usage'],
      instructions:
          '1. Open the notebook in your browser.\n'
          '2. Select Runtime → Change runtime type → T4 GPU (if available).\n'
          '3. Run Cells 1–4, upload media (<= 300 MB), and download the .srt or .vtt file.\n'
          '4. Return here and tap Import Subtitle.',
    ),
    CloudTranscriptionProvider(
      id: 'kaggle_notebooks',
      name: 'Kaggle Notebooks',
      type: CloudProviderType.notebookCloud,
      officialUrl: 'https://www.kaggle.com/code',
      processingMethod: 'Cloud GPU / CPU (Faster-Whisper Notebook)',
      freeTierLimitations:
          'Requires phone-verified Kaggle account; free GPU quota is limited per week and sessions time out when idle.',
      supportedInputTypes: 'MP4, MKV, AVI, MOV, WEBM, MP3, WAV, M4A, AAC, FLAC, OGG',
      supportedOutputFormats: 'SRT, VTT',
      registrationRequired: true,
      privacyDescription:
          'Upload media only to a private Kaggle Dataset or session; nothing is uploaded automatically by this app.',
      integrationStatus: 'Executable kaggle/AI_Subtitle_Mini_2_Kaggle.ipynb + SRT/VTT import',
      labels: ['External browser', 'Cloud processing', 'Account required', 'Limited free usage'],
      instructions:
          '1. Open Kaggle Notebooks and import kaggle/AI_Subtitle_Mini_2_Kaggle.ipynb from the repo.\n'
          '2. Enable GPU Accelerator and Internet in Notebook Settings.\n'
          '3. Attach your media as a private Dataset, run all cells, and download .srt/.vtt from /kaggle/working/.\n'
          '4. Return here and tap Import Subtitle.',
    ),
    CloudTranscriptionProvider(
      id: 'earscribe',
      name: 'EarScribe',
      type: CloudProviderType.browserLocal,
      officialUrl: 'https://earscribe.app/',
      processingMethod: 'In-browser WebGPU / WebAssembly Whisper',
      freeTierLimitations:
          'Up to 1 GB file size; performance and max duration depend on browser RAM/GPU.',
      supportedInputTypes: 'Audio & Video (browser-decoded)',
      supportedOutputFormats: 'SRT, VTT, JSON, TXT',
      registrationRequired: false,
      privacyDescription:
          'Runs client-side in your browser; media is not sent to a remote transcription server.',
      integrationStatus: 'External browser + SRT/VTT import',
      labels: ['Local processing', 'External browser'],
      instructions:
          '1. Open EarScribe in your browser.\n'
          '2. Select your audio/video file, transcribe, and export SRT or VTT.\n'
          '3. Return here and tap Import Subtitle.',
    ),
    CloudTranscriptionProvider(
      id: 'whisper_web',
      name: 'Whisper Web',
      type: CloudProviderType.browserLocal,
      officialUrl: 'https://whisperweb.dev/',
      processingMethod: 'In-browser WASM Whisper (optional paid cloud tier)',
      freeTierLimitations:
          'Free local browser mode is capped at 200 MB / 30 min per file; cloud tier is paid/limited.',
      supportedInputTypes: 'Audio & Video',
      supportedOutputFormats: 'SRT, VTT, TXT, JSON',
      registrationRequired: false,
      privacyDescription:
          'Free local mode processes in-browser without uploading media; avoid paid cloud unless desired.',
      integrationStatus: 'External browser + SRT/VTT import',
      labels: ['Local processing', 'External browser', 'Limited free usage'],
      instructions:
          '1. Open Whisper Web in your browser.\n'
          '2. Choose Local Browser Mode, transcribe (<= 200 MB / 30 min), and download SRT/VTT.\n'
          '3. Return here and tap Import Subtitle.',
    ),
    CloudTranscriptionProvider(
      id: 'whisper_online',
      name: 'Whisper Online (niclasberger.de)',
      type: CloudProviderType.browserLocal,
      officialUrl: 'https://whisper.niclasberger.de/',
      processingMethod: 'In-browser WebAssembly Whisper',
      freeTierLimitations:
          'Bounded by browser memory and CPU/WebGPU capability on your device.',
      supportedInputTypes: 'Audio & Video',
      supportedOutputFormats: 'SRT, VTT, TXT',
      registrationRequired: false,
      privacyDescription:
          'Client-side browser execution; no account required.',
      integrationStatus: 'External browser + SRT/VTT import',
      labels: ['Local processing', 'External browser'],
      instructions:
          '1. Open Whisper Online in your browser.\n'
          '2. Load your media, run transcription, and export SRT or VTT.\n'
          '3. Return here and tap Import Subtitle.',
    ),
    CloudTranscriptionProvider(
      id: 'soundtools',
      name: 'SoundTools Speech-to-Text',
      type: CloudProviderType.browserLocal,
      officialUrl: 'https://soundtools.io/speech-to-text/',
      processingMethod: 'In-browser Transformers.js / WebAssembly Whisper',
      freeTierLimitations:
          'Best suited for short-to-medium audio/video clips due to browser memory limits.',
      supportedInputTypes: 'Audio & Video',
      supportedOutputFormats: 'SRT, TXT',
      registrationRequired: false,
      privacyDescription:
          'Runs client-side in your browser via Transformers.js without registration.',
      integrationStatus: 'External browser + SRT import',
      labels: ['Local processing', 'External browser'],
      instructions:
          '1. Open SoundTools in your browser.\n'
          '2. Select your clip, generate timestamps, and download SRT.\n'
          '3. Return here and tap Import Subtitle.',
    ),
  ];
}
