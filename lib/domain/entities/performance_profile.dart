enum PerformanceProfile {
  auto(0, 'Auto', 'Dynamically adapts to battery, thermal status, and available RAM'),
  batterySaver(1, 'Battery Saver', 'Quantized priority, 2-3 CPU threads, sequential jobs, low power'),
  balanced(2, 'Balanced', 'Auto-tuned CPU threads, 30s VAD chunks, balanced efficiency'),
  performance(3, 'Performance', 'Max safe CPU threads, larger throughput, thermal guard active');

  final int code;
  final String displayName;
  final String description;

  const PerformanceProfile(this.code, this.displayName, this.description);

  static PerformanceProfile fromName(String? name) {
    return PerformanceProfile.values.firstWhere(
      (e) => e.name == name,
      orElse: () => PerformanceProfile.auto,
    );
  }
}

enum ExecutionMode {
  local('Local AI', '100% offline on-device C++ Whisper & ONNX inference'),
  cloudApi('Cloud API', 'User-configured remote API endpoint with API key'),
  userHostedServer('User Server', 'Self-hosted PC, Termux, LAN, or Colab server');

  final String displayName;
  final String description;

  const ExecutionMode(this.displayName, this.description);

  static ExecutionMode fromName(String? name) {
    return ExecutionMode.values.firstWhere(
      (e) => e.name == name,
      orElse: () => ExecutionMode.local,
    );
  }
}

enum SubtitleOutputMode {
  originalOnly('Original Only', 'Keep spoken language subtitles only'),
  translatedOnly('Translated Only', 'Replace subtitles with translated dialogue'),
  bilingual('Bilingual (Dual)', 'Show original and translated subtitles together');

  final String displayName;
  final String description;

  const SubtitleOutputMode(this.displayName, this.description);

  static SubtitleOutputMode fromName(String? name) {
    return SubtitleOutputMode.values.firstWhere(
      (e) => e.name == name,
      orElse: () => SubtitleOutputMode.translatedOnly,
    );
  }
}
