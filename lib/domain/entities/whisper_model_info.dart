import 'package:equatable/equatable.dart';

class WhisperModelInfo extends Equatable {
  final String id;
  final String displayName;
  final String fileName;
  final String downloadUrl;
  final int sizeBytes;
  final int minRamMb;
  final String quantization;
  final String supportedLanguages;
  final String ramRequirement;
  final String description;
  final String? sha256;
  final bool isInstalled;
  final String? localPath;

  const WhisperModelInfo({
    required this.id,
    required this.displayName,
    required this.fileName,
    required this.downloadUrl,
    required this.sizeBytes,
    required this.minRamMb,
    required this.quantization,
    this.supportedLanguages = '99+ languages (Multilingual)',
    required this.ramRequirement,
    required this.description,
    this.sha256,
    this.isInstalled = false,
    this.localPath,
  });

  String get formattedSize {
    final mb = sizeBytes / (1024 * 1024);
    if (mb >= 1000) {
      return '${(mb / 1024).toStringAsFixed(2)} GB';
    }
    return '${mb.toStringAsFixed(1)} MB';
  }

  bool isRamCompatible(int availableRamMb) {
    if (availableRamMb <= 0) return true;
    return availableRamMb >= minRamMb;
  }

  WhisperModelInfo copyWith({
    String? id,
    String? displayName,
    String? fileName,
    String? downloadUrl,
    int? sizeBytes,
    int? minRamMb,
    String? quantization,
    String? supportedLanguages,
    String? ramRequirement,
    String? description,
    String? sha256,
    bool? isInstalled,
    String? localPath,
  }) {
    return WhisperModelInfo(
      id: id ?? this.id,
      displayName: displayName ?? this.displayName,
      fileName: fileName ?? this.fileName,
      downloadUrl: downloadUrl ?? this.downloadUrl,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      minRamMb: minRamMb ?? this.minRamMb,
      quantization: quantization ?? this.quantization,
      supportedLanguages: supportedLanguages ?? this.supportedLanguages,
      ramRequirement: ramRequirement ?? this.ramRequirement,
      description: description ?? this.description,
      sha256: sha256 ?? this.sha256,
      isInstalled: isInstalled ?? this.isInstalled,
      localPath: localPath ?? this.localPath,
    );
  }

  static const List<WhisperModelInfo> catalog = [
    WhisperModelInfo(
      id: 'tiny-q5_1',
      displayName: 'Whisper Tiny Q5_1',
      fileName: 'ggml-tiny-q5_1.bin',
      downloadUrl: 'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-tiny-q5_1.bin',
      sizeBytes: 32152673,
      minRamMb: 220,
      quantization: 'Q5_1 (5-bit Quantized)',
      ramRequirement: '~220 MB RAM',
      description: 'Smallest quantized model for battery-saver mode and entry-level 4 GB devices.',
      sha256: '818710568da3ca15689e31a743197b520007872ff9576237bda97bd1b469c3d7',
    ),
    WhisperModelInfo(
      id: 'tiny',
      displayName: 'Whisper Tiny (F16)',
      fileName: 'ggml-tiny.bin',
      downloadUrl: 'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-tiny.bin',
      sizeBytes: 77691713,
      minRamMb: 390,
      quantization: 'F16 (GGML)',
      ramRequirement: '~390 MB RAM',
      description: 'Ultra-fast speech recognition with minimal memory footprint. Ideal for fast drafts.',
      sha256: 'be07e048e1e599ad46341c8d2a135645097a538221678b7acdd1b1919c6e1b21',
    ),
    WhisperModelInfo(
      id: 'base-q5_1',
      displayName: 'Whisper Base Q5_1',
      fileName: 'ggml-base-q5_1.bin',
      downloadUrl: 'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base-q5_1.bin',
      sizeBytes: 59707625,
      minRamMb: 280,
      quantization: 'Q5_1 (5-bit Quantized)',
      ramRequirement: '~280 MB RAM',
      description: 'Recommended compact model. Delivers Base accuracy at ~40% of the storage & RAM.',
      sha256: '422f1ae452ade6f30a004d7e5c6a43195e4433bc370bf23fac9cc591f01a8898',
    ),
    WhisperModelInfo(
      id: 'base-q8_0',
      displayName: 'Whisper Base Q8_0',
      fileName: 'ggml-base-q8_0.bin',
      downloadUrl: 'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base-q8_0.bin',
      sizeBytes: 81768585,
      minRamMb: 340,
      quantization: 'Q8_0 (INT8 Quantized)',
      ramRequirement: '~340 MB RAM',
      description: 'INT8 quantized Base model with near-F16 accuracy and lower memory bandwidth.',
      sha256: 'c577b9a86e7e048a0b7eada054f4dd79a56bbfa911fbdacf900ac5b567cbb7d9',
    ),
    WhisperModelInfo(
      id: 'base',
      displayName: 'Whisper Base (F16)',
      fileName: 'ggml-base.bin',
      downloadUrl: 'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.bin',
      sizeBytes: 147951465,
      minRamMb: 500,
      quantization: 'F16 (GGML)',
      ramRequirement: '~500 MB RAM',
      description: 'Recommended standard model. Balanced speed and accuracy across 99+ languages.',
      sha256: '60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe',
    ),
    WhisperModelInfo(
      id: 'small-q5_1',
      displayName: 'Whisper Small Q5_1',
      fileName: 'ggml-small-q5_1.bin',
      downloadUrl: 'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small-q5_1.bin',
      sizeBytes: 190085487,
      minRamMb: 550,
      quantization: 'Q5_1 (5-bit Quantized)',
      ramRequirement: '~550 MB RAM',
      description: 'Quantized Small model enabling high-accuracy transcription on 4–6 GB phones.',
      sha256: 'ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb',
    ),
    WhisperModelInfo(
      id: 'small-q8_0',
      displayName: 'Whisper Small Q8_0',
      fileName: 'ggml-small-q8_0.bin',
      downloadUrl: 'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small-q8_0.bin',
      sizeBytes: 264464607,
      minRamMb: 700,
      quantization: 'Q8_0 (INT8 Quantized)',
      ramRequirement: '~700 MB RAM',
      description: 'INT8 quantized Small model preserving high multilingual precision.',
      sha256: '49c8fb02b65e6049d5fa6c04f81f53b867b5ec9540406812c643f177317f779f',
    ),
    WhisperModelInfo(
      id: 'small',
      displayName: 'Whisper Small (F16)',
      fileName: 'ggml-small.bin',
      downloadUrl: 'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small.bin',
      sizeBytes: 487601967,
      minRamMb: 1024,
      quantization: 'F16 (GGML)',
      ramRequirement: '~1.0 GB RAM',
      description: 'High accuracy model for complex accents, noisy audio, and multi-speaker scenes.',
      sha256: '1be3a9b2063867b937e64e2ec7483364a79917e157fa98c5d94b5c1fffea987b',
    ),
    WhisperModelInfo(
      id: 'medium-q8_0',
      displayName: 'Whisper Medium Q8_0',
      fileName: 'ggml-medium-q8_0.bin',
      downloadUrl: 'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-medium-q8_0.bin',
      sizeBytes: 823369779,
      minRamMb: 1500,
      quantization: 'Q8_0 (INT8 Quantized)',
      ramRequirement: '~1.5 GB RAM',
      description: 'INT8 quantized Medium model for high-RAM devices (6–8 GB+ RAM).',
      sha256: '42a1ffcbe4167d224232443396968db4d02d4e8e87e213d3ee2e03095dea6502',
    ),
    WhisperModelInfo(
      id: 'medium',
      displayName: 'Whisper Medium (F16)',
      fileName: 'ggml-medium.bin',
      downloadUrl: 'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-medium.bin',
      sizeBytes: 1533763059,
      minRamMb: 2600,
      quantization: 'F16 (GGML)',
      ramRequirement: '~2.6 GB RAM',
      description: 'Highest local accuracy. Recommended only on 8 GB+ RAM devices.',
      sha256: '6c14d5adee5f86394037b4e4e8b59f1673b6cee10e3cf0b11bbdbee79c156208',
    ),
  ];

  @override
  List<Object?> get props => [
        id,
        displayName,
        fileName,
        downloadUrl,
        sizeBytes,
        minRamMb,
        quantization,
        supportedLanguages,
        ramRequirement,
        description,
        sha256,
        isInstalled,
        localPath,
      ];
}
