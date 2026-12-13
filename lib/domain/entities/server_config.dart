import 'package:equatable/equatable.dart';
import 'performance_profile.dart';

enum ServerApiFormat {
  openAiCompatible('OpenAI-Compatible (/v1/audio/transcriptions & /chat/completions)'),
  aiSubServer('AI Sub Mini Server (/api/v1/transcribe & /api/v1/translate)');

  final String displayName;
  const ServerApiFormat(this.displayName);

  static ServerApiFormat fromName(String? name) {
    return ServerApiFormat.values.firstWhere(
      (e) => e.name == name,
      orElse: () => ServerApiFormat.aiSubServer,
    );
  }
}

class AiServerConfig extends Equatable {
  final String id;
  final String name;
  final ExecutionMode mode;
  final ServerApiFormat apiFormat;
  final String baseUrl;
  final int? port;
  final String transcriptionModelId;
  final String translationModelId;
  final int timeoutSeconds;
  final int retryCount;
  final String authHeaderName;
  final bool isActive;
  final DateTime createdAt;
  final DateTime updatedAt;

  const AiServerConfig({
    required this.id,
    required this.name,
    required this.mode,
    this.apiFormat = ServerApiFormat.aiSubServer,
    required this.baseUrl,
    this.port,
    this.transcriptionModelId = 'small',
    this.translationModelId = 'default',
    this.timeoutSeconds = 120,
    this.retryCount = 2,
    this.authHeaderName = 'Authorization',
    this.isActive = false,
    required this.createdAt,
    required this.updatedAt,
  });

  String get effectiveEndpoint {
    final trimmed = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.isEmpty) return '';
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return trimmed;
    if (port != null && port! > 0 && !uri.hasPort) {
      return uri.replace(port: port).toString();
    }
    return trimmed;
  }

  AiServerConfig copyWith({
    String? id,
    String? name,
    ExecutionMode? mode,
    ServerApiFormat? apiFormat,
    String? baseUrl,
    int? port,
    bool clearPort = false,
    String? transcriptionModelId,
    String? translationModelId,
    int? timeoutSeconds,
    int? retryCount,
    String? authHeaderName,
    bool? isActive,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return AiServerConfig(
      id: id ?? this.id,
      name: name ?? this.name,
      mode: mode ?? this.mode,
      apiFormat: apiFormat ?? this.apiFormat,
      baseUrl: baseUrl ?? this.baseUrl,
      port: clearPort ? null : (port ?? this.port),
      transcriptionModelId: transcriptionModelId ?? this.transcriptionModelId,
      translationModelId: translationModelId ?? this.translationModelId,
      timeoutSeconds: timeoutSeconds ?? this.timeoutSeconds,
      retryCount: retryCount ?? this.retryCount,
      authHeaderName: authHeaderName ?? this.authHeaderName,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'mode': mode.name,
      'api_format': apiFormat.name,
      'base_url': baseUrl,
      'port': port,
      'transcription_model_id': transcriptionModelId,
      'translation_model_id': translationModelId,
      'timeout_seconds': timeoutSeconds,
      'retry_count': retryCount,
      'auth_header_name': authHeaderName,
      'is_active': isActive ? 1 : 0,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
  }

  factory AiServerConfig.fromMap(Map<String, dynamic> map) {
    return AiServerConfig(
      id: map['id'] as String,
      name: map['name'] as String,
      mode: ExecutionMode.fromName(map['mode'] as String?),
      apiFormat: ServerApiFormat.fromName(map['api_format'] as String?),
      baseUrl: map['base_url'] as String? ?? '',
      port: map['port'] as int?,
      transcriptionModelId: map['transcription_model_id'] as String? ?? 'small',
      translationModelId: map['translation_model_id'] as String? ?? 'default',
      timeoutSeconds: map['timeout_seconds'] as int? ?? 120,
      retryCount: map['retry_count'] as int? ?? 2,
      authHeaderName: map['auth_header_name'] as String? ?? 'Authorization',
      isActive: (map['is_active'] as int? ?? 0) == 1,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }

  @override
  List<Object?> get props => [
        id,
        name,
        mode,
        apiFormat,
        baseUrl,
        port,
        transcriptionModelId,
        translationModelId,
        timeoutSeconds,
        retryCount,
        authHeaderName,
        isActive,
        createdAt,
        updatedAt,
      ];
}
