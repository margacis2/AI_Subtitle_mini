import 'package:equatable/equatable.dart';

class ProcessingBenchmark extends Equatable {
  final String id;
  final String jobId;
  final String modelId;
  final String backend;
  final String deviceAbi;
  final int audioDurationMs;
  final int loadTimeMs;
  final int processTimeMs;
  final double rtf;
  final int availableRamMbBefore;
  final int threads;
  final DateTime createdAt;

  const ProcessingBenchmark({
    required this.id,
    required this.jobId,
    required this.modelId,
    required this.backend,
    required this.deviceAbi,
    required this.audioDurationMs,
    required this.loadTimeMs,
    required this.processTimeMs,
    required this.rtf,
    required this.availableRamMbBefore,
    required this.threads,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'job_id': jobId,
      'model_id': modelId,
      'backend': backend,
      'device_abi': deviceAbi,
      'audio_duration_ms': audioDurationMs,
      'load_time_ms': loadTimeMs,
      'process_time_ms': processTimeMs,
      'rtf': rtf,
      'available_ram_mb': availableRamMbBefore,
      'threads': threads,
      'created_at': createdAt.toIso8601String(),
    };
  }

  factory ProcessingBenchmark.fromMap(Map<String, dynamic> map) {
    return ProcessingBenchmark(
      id: map['id'] as String,
      jobId: map['job_id'] as String,
      modelId: map['model_id'] as String,
      backend: map['backend'] as String,
      deviceAbi: map['device_abi'] as String? ?? 'unknown',
      audioDurationMs: map['audio_duration_ms'] as int? ?? 0,
      loadTimeMs: map['load_time_ms'] as int? ?? 0,
      processTimeMs: map['process_time_ms'] as int? ?? 0,
      rtf: (map['rtf'] as num?)?.toDouble() ?? 0.0,
      availableRamMbBefore: map['available_ram_mb'] as int? ?? 0,
      threads: map['threads'] as int? ?? 4,
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }

  @override
  List<Object?> get props => [
        id,
        jobId,
        modelId,
        backend,
        deviceAbi,
        audioDurationMs,
        loadTimeMs,
        processTimeMs,
        rtf,
        availableRamMbBefore,
        threads,
        createdAt,
      ];
}
