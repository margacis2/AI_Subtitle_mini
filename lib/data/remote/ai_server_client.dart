import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import '../../core/platform/secure_storage_service.dart';
import '../../domain/entities/performance_profile.dart';
import '../../domain/entities/server_config.dart';
import '../../domain/entities/subtitle_cue.dart';

class ServerCapabilities {
  final bool asyncJobs;
  final bool sseEvents;
  final List<String> transcriptionModels;
  final bool translationSupported;
  final String? device;
  final String? version;

  const ServerCapabilities({
    this.asyncJobs = false,
    this.sseEvents = false,
    this.transcriptionModels = const [],
    this.translationSupported = false,
    this.device,
    this.version,
  });

  factory ServerCapabilities.fromJson(Map<String, dynamic> json) {
    final models = (json['transcription_models'] as List? ?? json['models'] as List? ?? [])
        .map((e) => e.toString())
        .toList();
    return ServerCapabilities(
      asyncJobs: json['async_jobs'] == true,
      sseEvents: json['sse_events'] == true,
      transcriptionModels: models,
      translationSupported: json['translation_supported'] == true,
      device: json['device']?.toString(),
      version: json['version']?.toString(),
    );
  }
}

class ServerConnectionStatus {
  final bool ok;
  final int latencyMs;
  final String message;
  final List<String> availableModels;
  final String? deviceAccelerator;
  final ServerCapabilities? capabilities;

  const ServerConnectionStatus({
    required this.ok,
    required this.latencyMs,
    required this.message,
    this.availableModels = const [],
    this.deviceAccelerator,
    this.capabilities,
  });
}

class AiServerClient {
  static final AiServerClient _instance = AiServerClient._internal();
  factory AiServerClient() => _instance;
  AiServerClient._internal();

  static String secretKeyForServer(String serverId) => 'ai_server_secret_$serverId';

  Future<void> saveApiKey(String serverId, String apiKey) async {
    final trimmed = apiKey.trim();
    if (trimmed.isEmpty) {
      await SecureStorageService().deleteSecret(secretKeyForServer(serverId));
    } else {
      await SecureStorageService().writeSecret(secretKeyForServer(serverId), trimmed);
    }
  }

  Future<String?> readApiKey(String serverId) async {
    return await SecureStorageService().readSecret(secretKeyForServer(serverId));
  }

  Dio _buildDio(AiServerConfig config, String? apiKey) {
    final headers = <String, dynamic>{};
    if (apiKey != null && apiKey.isNotEmpty) {
      final headerName = config.authHeaderName.trim().isEmpty ? 'Authorization' : config.authHeaderName.trim();
      headers[headerName] = headerName.toLowerCase() == 'authorization' && !apiKey.startsWith('Bearer ')
          ? 'Bearer $apiKey'
          : apiKey;
    }

    return Dio(BaseOptions(
      baseUrl: config.effectiveEndpoint,
      connectTimeout: Duration(seconds: config.timeoutSeconds.clamp(10, 600)),
      receiveTimeout: Duration(seconds: config.timeoutSeconds.clamp(15, 900)),
      sendTimeout: Duration(seconds: config.timeoutSeconds.clamp(15, 900)),
      headers: headers,
    ));
  }

  Future<T> _withRetry<T>(int retries, Future<T> Function() fn) async {
    int attempt = 0;
    while (true) {
      try {
        return await fn();
      } on DioException catch (e) {
        attempt++;
        final statusCode = e.response?.statusCode ?? 0;
        final isRetryable = statusCode == 0 || statusCode == 429 || statusCode >= 500;
        if (!isRetryable || attempt > retries) {
          rethrow;
        }
        await Future.delayed(Duration(milliseconds: 800 * (1 << (attempt - 1))));
      }
    }
  }

  Future<ServerConnectionStatus> testConnection(AiServerConfig config, {String? overrideApiKey}) async {
    final endpoint = config.effectiveEndpoint;
    if (endpoint.isEmpty) {
      return const ServerConnectionStatus(
        ok: false,
        latencyMs: 0,
        message: 'Server URL is empty.',
      );
    }

    final key = overrideApiKey ?? await readApiKey(config.id);
    final dio = _buildDio(config, key);
    final sw = Stopwatch()..start();

    try {
      Response<dynamic> resp;
      ServerCapabilities? caps;
      if (config.apiFormat == ServerApiFormat.aiSubServer) {
        try {
          resp = await dio.get('/v1/capabilities');
          if (resp.data is Map) {
            caps = ServerCapabilities.fromJson(Map<String, dynamic>.from(resp.data as Map));
          }
        } on DioException catch (e) {
          if (e.response?.statusCode == 404) {
            resp = await dio.get('/api/v1/health');
          } else {
            rethrow;
          }
        }
      } else {
        resp = await dio.get('/v1/models');
      }
      sw.stop();

      final data = resp.data;
      final models = <String>[...(caps?.transcriptionModels ?? const [])];
      String? accel = caps?.device;

      if (data is Map) {
        if (models.isEmpty && data['models'] is List) {
          for (final m in data['models'] as List) {
            if (m is String) models.add(m);
          }
        } else if (models.isEmpty && data['data'] is List) {
          for (final m in data['data'] as List) {
            if (m is Map && m['id'] != null) models.add(m['id'].toString());
          }
        }
        if (accel == null && data['device'] != null) accel = data['device'].toString();
      }

      return ServerConnectionStatus(
        ok: true,
        latencyMs: sw.elapsedMilliseconds,
        message: 'Connected (${resp.statusCode}) in ${sw.elapsedMilliseconds} ms',
        availableModels: models,
        deviceAccelerator: accel,
        capabilities: caps,
      );
    } on DioException catch (e) {
      sw.stop();
      final status = e.response?.statusCode;
      final detail = status != null ? 'HTTP $status' : (e.message ?? 'Connection failed');
      return ServerConnectionStatus(
        ok: false,
        latencyMs: sw.elapsedMilliseconds,
        message: 'Connection failed: $detail',
      );
    } catch (e) {
      sw.stop();
      return ServerConnectionStatus(
        ok: false,
        latencyMs: sw.elapsedMilliseconds,
        message: 'Connection error: $e',
      );
    } finally {
      dio.close();
    }
  }

  Future<List<SubtitleCue>> transcribeRemote({
    required AiServerConfig config,
    required String audioPath,
    required String projectId,
    required String language,
    void Function(double progress, String status)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final file = File(audioPath);
    if (!await file.exists()) {
      throw Exception('Audio file not found: $audioPath');
    }

    final apiKey = await readApiKey(config.id);
    final dio = _buildDio(config, apiKey);
    final cancelToken = CancelToken();

    try {
      onProgress?.call(0.02, 'Uploading audio to ${config.name}...');

      dynamic responseData;

      if (config.apiFormat == ServerApiFormat.aiSubServer) {
        bool usedAsyncJobs = false;
        try {
          final createResp = await _withRetry(config.retryCount, () async {
            if (isCancelled?.call() == true) {
              cancelToken.cancel('Cancelled by user');
              throw Exception('Job cancelled by user.');
            }
            final formMap = <String, dynamic>{
              'file': await MultipartFile.fromFile(audioPath, filename: file.uri.pathSegments.last),
              'model': config.transcriptionModelId,
              if (language.isNotEmpty && language != 'auto') 'language': language,
            };
            return await dio.post(
              '/v1/jobs',
              data: FormData.fromMap(formMap),
              cancelToken: cancelToken,
              onSendProgress: (sent, total) {
                if (isCancelled?.call() == true) {
                  cancelToken.cancel('Cancelled by user');
                  return;
                }
                if (total > 0) {
                  final frac = (sent / total).clamp(0.0, 1.0);
                  onProgress?.call(frac * 0.35, 'Uploading audio (${(frac * 100).toStringAsFixed(0)}%)...');
                }
              },
            );
          });

          if (createResp.data is Map && (createResp.data as Map)['job_id'] != null) {
            usedAsyncJobs = true;
            final remoteJobId = (createResp.data as Map)['job_id'].toString();
            onProgress?.call(0.35, 'Uploaded. Streaming remote progress...');

            bool gotTerminal = false;
            try {
              final sseResp = await dio.get<ResponseBody>(
                '/v1/jobs/$remoteJobId/events',
                cancelToken: cancelToken,
                options: Options(
                  responseType: ResponseType.stream,
                  headers: const {'Accept': 'text/event-stream'},
                ),
              );
              final stream = sseResp.data?.stream;
              if (stream != null) {
                final lines = stream
                    .map<List<int>>((chunk) => chunk)
                    .transform(utf8.decoder)
                    .transform(const LineSplitter());
                await for (final line in lines) {
                  if (isCancelled?.call() == true) {
                    try {
                      await dio.post('/v1/jobs/$remoteJobId/cancel');
                    } catch (_) {}
                    throw Exception('Job cancelled by user.');
                  }
                  if (!line.startsWith('data:')) continue;
                  final payload = line.substring(5).trim();
                  if (payload.isEmpty) continue;
                  final parsed = jsonDecode(payload);
                  if (parsed is! Map) continue;
                  final jobData = Map<String, dynamic>.from(parsed);
                  final status = jobData['status']?.toString() ?? 'queued';
                  final serverProgress =
                      (jobData['progress'] as num?)?.toDouble() ?? 0.0;
                  final msg = jobData['message']?.toString() ?? 'Remote $status...';

                  if (status == 'completed') {
                    responseData = jobData['result'];
                    gotTerminal = true;
                    break;
                  } else if (status == 'failed') {
                    throw Exception(
                      jobData['error']?.toString() ?? 'Remote job failed.',
                    );
                  } else if (status == 'cancelled') {
                    throw Exception('Remote job cancelled.');
                  }

                  onProgress?.call(
                    (0.35 + serverProgress * 0.60).clamp(0.35, 0.95),
                    msg,
                  );
                }
              }
            } catch (e) {
              if (e.toString().contains('cancelled') ||
                  e.toString().contains('Remote job failed')) {
                rethrow;
              }
              // Fall back cleanly to polling if SSE drops or is unsupported
            }

            while (!gotTerminal) {
              if (isCancelled?.call() == true) {
                try {
                  await dio.post('/v1/jobs/$remoteJobId/cancel');
                } catch (_) {}
                throw Exception('Job cancelled by user.');
              }

              final pollResp = await dio.get('/v1/jobs/$remoteJobId');
              final jobData = Map<String, dynamic>.from(pollResp.data as Map);
              final status = jobData['status']?.toString() ?? 'queued';
              final serverProgress = (jobData['progress'] as num?)?.toDouble() ?? 0.0;
              final msg = jobData['message']?.toString() ?? 'Remote $status...';

              if (status == 'completed') {
                responseData = jobData['result'];
                break;
              } else if (status == 'failed') {
                throw Exception(jobData['error']?.toString() ?? 'Remote job failed.');
              } else if (status == 'cancelled') {
                throw Exception('Remote job cancelled.');
              }

              onProgress?.call(
                (0.35 + serverProgress * 0.60).clamp(0.35, 0.95),
                msg,
              );
              await Future.delayed(const Duration(milliseconds: 600));
            }
          }
        } on DioException catch (e) {
          if (e.response?.statusCode != 404 && e.response?.statusCode != 405) {
            rethrow;
          }
        }

        if (!usedAsyncJobs) {
          responseData = await _withRetry(config.retryCount, () async {
            if (isCancelled?.call() == true) {
              cancelToken.cancel('Cancelled by user');
              throw Exception('Job cancelled by user.');
            }
            final formMap = <String, dynamic>{
              'file': await MultipartFile.fromFile(audioPath, filename: file.uri.pathSegments.last),
              'model': config.transcriptionModelId,
              if (language.isNotEmpty && language != 'auto') 'language': language,
            };
            final resp = await dio.post(
              '/api/v1/transcribe',
              data: FormData.fromMap(formMap),
              cancelToken: cancelToken,
              onSendProgress: (sent, total) {
                if (isCancelled?.call() == true) {
                  cancelToken.cancel('Cancelled by user');
                  return;
                }
                if (total > 0) {
                  final frac = (sent / total).clamp(0.0, 1.0);
                  onProgress?.call(frac * 0.45, 'Uploading audio (${(frac * 100).toStringAsFixed(0)}%)...');
                }
              },
            );
            return resp.data;
          });
        }
      } else {
        responseData = await _withRetry(config.retryCount, () async {
          if (isCancelled?.call() == true) {
            cancelToken.cancel('Cancelled by user');
            throw Exception('Job cancelled by user.');
          }
          final formMap = <String, dynamic>{
            'file': await MultipartFile.fromFile(audioPath, filename: file.uri.pathSegments.last),
            'model': config.transcriptionModelId,
            if (language.isNotEmpty && language != 'auto') 'language': language,
            'response_format': 'verbose_json',
          };
          final resp = await dio.post(
            '/v1/audio/transcriptions',
            data: FormData.fromMap(formMap),
            cancelToken: cancelToken,
            onSendProgress: (sent, total) {
              if (isCancelled?.call() == true) {
                cancelToken.cancel('Cancelled by user');
                return;
              }
              if (total > 0) {
                final frac = (sent / total).clamp(0.0, 1.0);
                onProgress?.call(frac * 0.45, 'Uploading audio (${(frac * 100).toStringAsFixed(0)}%)...');
              }
            },
          );
          return resp.data;
        });
      }

      onProgress?.call(0.96, 'Parsing remote transcription segments...');

      final cues = <SubtitleCue>[];
      if (responseData is Map) {
        final rawSegments = responseData['segments'] as List?;
        if (rawSegments != null && rawSegments.isNotEmpty) {
          int idx = 1;
          for (final seg in rawSegments) {
            if (seg is! Map) continue;
            final text = (seg['text'] as String? ?? '').trim();
            if (text.isEmpty) continue;

            int startMs;
            int endMs;
            if (seg.containsKey('start_ms') && seg.containsKey('end_ms')) {
              startMs = (seg['start_ms'] as num).toInt();
              endMs = (seg['end_ms'] as num).toInt();
            } else {
              startMs = ((seg['start'] as num? ?? 0) * 1000).round();
              endMs = ((seg['end'] as num? ?? 0) * 1000).round();
            }
            if (endMs <= startMs) endMs = startMs + 500;

            cues.add(SubtitleCue(
              projectId: projectId,
              cueIndex: idx++,
              startMs: startMs,
              endMs: endMs,
              text: text,
            ));
          }
        } else if (responseData['text'] is String && (responseData['text'] as String).trim().isNotEmpty) {
          cues.add(SubtitleCue(
            projectId: projectId,
            cueIndex: 1,
            startMs: 0,
            endMs: 5000,
            text: (responseData['text'] as String).trim(),
          ));
        }
      }

      if (cues.isEmpty) {
        throw Exception('Remote server returned no subtitle segments.');
      }

      onProgress?.call(1.0, 'Remote transcription completed (${cues.length} cues).');
      return cues;
    } finally {
      dio.close();
    }
  }

  Future<List<SubtitleCue>> translateRemote({
    required AiServerConfig config,
    required List<SubtitleCue> cues,
    required String sourceLang,
    required String targetLang,
    SubtitleOutputMode outputMode = SubtitleOutputMode.translatedOnly,
    void Function(double progress, String status)? onProgress,
    bool Function()? isCancelled,
  }) async {
    if (cues.isEmpty) return [];

    final apiKey = await readApiKey(config.id);
    final dio = _buildDio(config, apiKey);
    const batchSize = 20;
    final out = <SubtitleCue>[];

    try {
      for (int offset = 0; offset < cues.length; offset += batchSize) {
        if (isCancelled?.call() == true) {
          throw Exception('Translation cancelled by user.');
        }

        final end = (offset + batchSize).clamp(0, cues.length);
        final slice = cues.sublist(offset, end);
        final sourceTexts = slice.map((c) => c.originalText ?? c.text).toList();

        List<String> translatedTexts;
        if (config.apiFormat == ServerApiFormat.aiSubServer) {
          translatedTexts = await _withRetry(config.retryCount, () async {
            final resp = await dio.post('/api/v1/translate', data: {
              'texts': sourceTexts,
              'source_lang': sourceLang,
              'target_lang': targetLang,
              'model': config.translationModelId,
            });
            final list = (resp.data['translations'] as List? ?? []).map((e) => e.toString()).toList();
            return list;
          });
        } else {
          translatedTexts = await _translateViaOpenAiChat(
            dio: dio,
            model: config.translationModelId.isEmpty || config.translationModelId == 'default'
                ? 'gpt-4o-mini'
                : config.translationModelId,
            texts: sourceTexts,
            sourceLang: sourceLang,
            targetLang: targetLang,
            retries: config.retryCount,
          );
        }

        for (int i = 0; i < slice.length; i++) {
          final cue = slice[i];
          final orig = sourceTexts[i];
          final trans = i < translatedTexts.length && translatedTexts[i].trim().isNotEmpty
              ? translatedTexts[i].trim()
              : orig;
          final display = outputMode == SubtitleOutputMode.bilingual ? '$orig\n$trans' : trans;
          out.add(cue.copyWith(text: display, originalText: orig));
        }

        onProgress?.call(end / cues.length, 'Translated $end / ${cues.length} cues remotely...');
      }

      return out;
    } finally {
      dio.close();
    }
  }

  Future<List<String>> _translateViaOpenAiChat({
    required Dio dio,
    required String model,
    required List<String> texts,
    required String sourceLang,
    required String targetLang,
    required int retries,
  }) async {
    final payload = jsonEncode(texts);
    final respData = await _withRetry(retries, () async {
      final resp = await dio.post('/v1/chat/completions', data: {
        'model': model,
        'temperature': 0.1,
        'messages': [
          {
            'role': 'system',
            'content':
                'Translate the JSON array of subtitle strings from "$sourceLang" to "$targetLang". Preserve meaning and line breaks. Respond ONLY with a JSON array of the exact same length.',
          },
          {
            'role': 'user',
            'content': payload,
          },
        ],
      });
      return resp.data;
    });

    final content = respData['choices']?[0]?['message']?['content']?.toString() ?? '';
    final startIdx = content.indexOf('[');
    final endIdx = content.lastIndexOf(']');
    if (startIdx != -1 && endIdx > startIdx) {
      final parsed = jsonDecode(content.substring(startIdx, endIdx + 1));
      if (parsed is List) {
        return parsed.map((e) => e.toString()).toList();
      }
    }
    return texts;
  }
}
