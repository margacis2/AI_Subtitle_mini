import 'package:equatable/equatable.dart';
import 'performance_profile.dart';

enum JobStage {
  queued,
  preparing,
  extractingAudio,
  running,
  transcribing,
  translating,
  formatting,
  paused,
  recoverable,
  completed,
  failed,
  cancelled;

  String get displayName {
    switch (this) {
      case JobStage.queued:
        return 'Queued';
      case JobStage.preparing:
        return 'Preparing';
      case JobStage.extractingAudio:
        return 'Extracting Audio';
      case JobStage.running:
        return 'Running';
      case JobStage.transcribing:
        return 'Transcribing';
      case JobStage.translating:
        return 'Translating';
      case JobStage.formatting:
        return 'Formatting Subtitles';
      case JobStage.paused:
        return 'Paused';
      case JobStage.recoverable:
        return 'Recoverable (Interrupted)';
      case JobStage.completed:
        return 'Completed';
      case JobStage.failed:
        return 'Failed';
      case JobStage.cancelled:
        return 'Cancelled';
    }
  }

  bool get isActive =>
      this == JobStage.queued ||
      this == JobStage.preparing ||
      this == JobStage.extractingAudio ||
      this == JobStage.running ||
      this == JobStage.transcribing ||
      this == JobStage.translating ||
      this == JobStage.formatting;

  bool get isRunning =>
      this == JobStage.preparing ||
      this == JobStage.extractingAudio ||
      this == JobStage.running ||
      this == JobStage.transcribing ||
      this == JobStage.translating ||
      this == JobStage.formatting;

  bool get isRecoverable => this == JobStage.recoverable;
  bool get isPaused => this == JobStage.paused;
}

class ProcessingJob extends Equatable {
  final String id;
  final String projectId;
  final String title;
  final JobStage stage;
  final double progress;
  final String? currentStep;
  final String? errorDetails;
  final DateTime createdAt;
  final DateTime? completedAt;
  final int retryCount;
  final String? inputPath;
  final String? outputPath;
  final String? settings;
  final String selectedModel;
  final int? elapsedSeconds;
  final int? etaSeconds;
  final int? audioDurationSeconds;
  final int? currentChunk;
  final int? totalChunks;
  final int priority;
  final ExecutionMode executionMode;
  final PerformanceProfile performanceProfile;
  final double? rtf;
  final int? pausedAtChunk;
  final String? remoteJobId;
  final String? remoteServerId;
  final double? uploadProgress;

  const ProcessingJob({
    required this.id,
    required this.projectId,
    required this.title,
    required this.stage,
    this.progress = 0.0,
    this.currentStep,
    this.errorDetails,
    required this.createdAt,
    this.completedAt,
    this.retryCount = 0,
    this.inputPath,
    this.outputPath,
    this.settings,
    this.selectedModel = 'base',
    this.elapsedSeconds,
    this.etaSeconds,
    this.audioDurationSeconds,
    this.currentChunk,
    this.totalChunks,
    this.priority = 100,
    this.executionMode = ExecutionMode.local,
    this.performanceProfile = PerformanceProfile.balanced,
    this.rtf,
    this.pausedAtChunk,
    this.remoteJobId,
    this.remoteServerId,
    this.uploadProgress,
  });

  String get projectName => title;
  String? get statusMessage => currentStep;

  String? get formattedElapsed => _fmtSecs(elapsedSeconds);
  String? get formattedEta => _fmtSecs(etaSeconds);
  String? get formattedAudioDuration => _fmtSecs(audioDurationSeconds);

  String? get formattedEstimatedTotal {
    if (elapsedSeconds == null || etaSeconds == null) return null;
    return _fmtSecs(elapsedSeconds! + etaSeconds!);
  }

  static String? _fmtSecs(int? totalSecs) {
    if (totalSecs == null) return null;
    final d = Duration(seconds: totalSecs.clamp(0, 864000));
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    final h = d.inHours;
    return h > 0 ? '${h.toString().padLeft(2, '0')}:$m:$s' : '$m:$s';
  }

  ProcessingJob copyWith({
    String? id,
    String? projectId,
    String? title,
    JobStage? stage,
    double? progress,
    String? currentStep,
    String? errorDetails,
    bool clearErrorDetails = false,
    DateTime? createdAt,
    DateTime? completedAt,
    bool clearCompletedAt = false,
    int? retryCount,
    String? inputPath,
    String? outputPath,
    String? settings,
    String? selectedModel,
    int? elapsedSeconds,
    int? etaSeconds,
    bool clearEta = false,
    int? audioDurationSeconds,
    int? currentChunk,
    int? totalChunks,
    int? priority,
    ExecutionMode? executionMode,
    PerformanceProfile? performanceProfile,
    double? rtf,
    int? pausedAtChunk,
    String? remoteJobId,
    String? remoteServerId,
    double? uploadProgress,
  }) {
    return ProcessingJob(
      id: id ?? this.id,
      projectId: projectId ?? this.projectId,
      title: title ?? this.title,
      stage: stage ?? this.stage,
      progress: progress ?? this.progress,
      currentStep: currentStep ?? this.currentStep,
      errorDetails: clearErrorDetails ? null : (errorDetails ?? this.errorDetails),
      createdAt: createdAt ?? this.createdAt,
      completedAt: clearCompletedAt ? null : (completedAt ?? this.completedAt),
      retryCount: retryCount ?? this.retryCount,
      inputPath: inputPath ?? this.inputPath,
      outputPath: outputPath ?? this.outputPath,
      settings: settings ?? this.settings,
      selectedModel: selectedModel ?? this.selectedModel,
      elapsedSeconds: elapsedSeconds ?? this.elapsedSeconds,
      etaSeconds: clearEta ? null : (etaSeconds ?? this.etaSeconds),
      audioDurationSeconds: audioDurationSeconds ?? this.audioDurationSeconds,
      currentChunk: currentChunk ?? this.currentChunk,
      totalChunks: totalChunks ?? this.totalChunks,
      priority: priority ?? this.priority,
      executionMode: executionMode ?? this.executionMode,
      performanceProfile: performanceProfile ?? this.performanceProfile,
      rtf: rtf ?? this.rtf,
      pausedAtChunk: pausedAtChunk ?? this.pausedAtChunk,
      remoteJobId: remoteJobId ?? this.remoteJobId,
      remoteServerId: remoteServerId ?? this.remoteServerId,
      uploadProgress: uploadProgress ?? this.uploadProgress,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'project_id': projectId,
      'title': title,
      'stage': stage.name,
      'progress': progress,
      'current_step': currentStep,
      'error_details': errorDetails,
      'created_at': createdAt.toIso8601String(),
      'completed_at': completedAt?.toIso8601String(),
      'retry_count': retryCount,
      'input_path': inputPath,
      'output_path': outputPath,
      'settings': settings,
      'selected_model': selectedModel,
      'elapsed_seconds': elapsedSeconds,
      'eta_seconds': etaSeconds,
      'audio_duration_seconds': audioDurationSeconds,
      'current_chunk': currentChunk,
      'total_chunks': totalChunks,
      'priority': priority,
      'execution_mode': executionMode.name,
      'performance_profile': performanceProfile.name,
      'rtf': rtf,
      'paused_at_chunk': pausedAtChunk,
      'remote_job_id': remoteJobId,
      'remote_server_id': remoteServerId,
      'upload_progress': uploadProgress,
    };
  }

  factory ProcessingJob.fromMap(Map<String, dynamic> map) {
    JobStage parseStage(String? s) {
      return JobStage.values.firstWhere(
        (e) => e.name == s,
        orElse: () => JobStage.queued,
      );
    }

    return ProcessingJob(
      id: map['id'] as String,
      projectId: map['project_id'] as String,
      title: map['title'] as String,
      stage: parseStage(map['stage'] as String?),
      progress: (map['progress'] as num?)?.toDouble() ?? 0.0,
      currentStep: map['current_step'] as String?,
      errorDetails: map['error_details'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
      completedAt: map['completed_at'] != null ? DateTime.parse(map['completed_at'] as String) : null,
      retryCount: map['retry_count'] as int? ?? 0,
      inputPath: map['input_path'] as String?,
      outputPath: map['output_path'] as String?,
      settings: map['settings'] as String?,
      selectedModel: map['selected_model'] as String? ?? 'base',
      elapsedSeconds: map['elapsed_seconds'] as int?,
      etaSeconds: map['eta_seconds'] as int?,
      audioDurationSeconds: map['audio_duration_seconds'] as int?,
      currentChunk: map['current_chunk'] as int?,
      totalChunks: map['total_chunks'] as int?,
      priority: map['priority'] as int? ?? 100,
      executionMode: ExecutionMode.fromName(map['execution_mode'] as String?),
      performanceProfile: PerformanceProfile.fromName(map['performance_profile'] as String?),
      rtf: (map['rtf'] as num?)?.toDouble(),
      pausedAtChunk: map['paused_at_chunk'] as int?,
      remoteJobId: map['remote_job_id'] as String?,
      remoteServerId: map['remote_server_id'] as String?,
      uploadProgress: (map['upload_progress'] as num?)?.toDouble(),
    );
  }

  @override
  List<Object?> get props => [
        id,
        projectId,
        title,
        stage,
        progress,
        currentStep,
        errorDetails,
        createdAt,
        completedAt,
        retryCount,
        inputPath,
        outputPath,
        settings,
        selectedModel,
        elapsedSeconds,
        etaSeconds,
        audioDurationSeconds,
        currentChunk,
        totalChunks,
        priority,
        executionMode,
        performanceProfile,
        rtf,
        pausedAtChunk,
        remoteJobId,
        remoteServerId,
        uploadProgress,
      ];
}
