import 'dart:async';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;

import '../../core/platform/device_info_service.dart';
import '../../core/platform/foreground_service_bridge.dart';
import '../../domain/entities/whisper_model_info.dart';
import '../storage/segmented_downloader.dart';
import 'whisper_model_manager.dart';

enum ModelDownloadState {
  idle,
  downloading,
  paused,
  verifying,
  completed,
  failed,
}

class ModelDownloadTask {
  final WhisperModelInfo model;
  final ModelDownloadState state;
  final double progress;
  final int downloadedBytes;
  final int totalBytes;
  final double? speedBytesPerSec;
  final double? averageSpeedBytesPerSec;
  final int? etaSeconds;
  final int activeParts;
  final int completedParts;
  final int totalParts;
  final String statusMessage;
  final String? errorMessage;

  const ModelDownloadTask({
    required this.model,
    required this.state,
    this.progress = 0.0,
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.speedBytesPerSec,
    this.averageSpeedBytesPerSec,
    this.etaSeconds,
    this.activeParts = 0,
    this.completedParts = 0,
    this.totalParts = 1,
    this.statusMessage = '',
    this.errorMessage,
  });

  String get formattedDownloaded =>
      '${(downloadedBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  String get formattedTotal =>
      '${((totalBytes > 0 ? totalBytes : model.sizeBytes) / (1024 * 1024)).toStringAsFixed(1)} MB';
  String? get formattedSpeed => speedBytesPerSec != null && speedBytesPerSec! > 0
      ? '${(speedBytesPerSec! / (1024 * 1024)).toStringAsFixed(1)} MB/s'
      : null;
  String? get formattedAverageSpeed =>
      averageSpeedBytesPerSec != null && averageSpeedBytesPerSec! > 0
          ? '${(averageSpeedBytesPerSec! / (1024 * 1024)).toStringAsFixed(1)} MB/s avg'
          : null;
  String? get formattedEta {
    if (etaSeconds == null || etaSeconds! < 0) return null;
    if (etaSeconds! < 60) return '${etaSeconds}s remaining';
    final m = etaSeconds! ~/ 60;
    final s = etaSeconds! % 60;
    return '${m}m ${s}s remaining';
  }
}

/// Singleton background model download manager supporting pause, resume,
/// cancel, storage validation, speed/ETA telemetry, and ForegroundService.
class ModelDownloadManager {
  static final ModelDownloadManager _instance = ModelDownloadManager._internal();
  factory ModelDownloadManager() => _instance;
  ModelDownloadManager._internal();

  final Map<String, ModelDownloadTask> _tasks = {};
  final Map<String, CancelToken> _cancelTokens = {};
  final Set<String> _pausedIds = {};
  final StreamController<Map<String, ModelDownloadTask>> _controller =
      StreamController<Map<String, ModelDownloadTask>>.broadcast();

  Stream<Map<String, ModelDownloadTask>> get tasksStream => _controller.stream;
  Map<String, ModelDownloadTask> get currentTasks => Map.unmodifiable(_tasks);

  void _emit() {
    if (!_controller.isClosed) {
      _controller.add(Map.unmodifiable(_tasks));
    }
  }

  Future<void> scanInterruptedDownloads({String? customDirectory}) async {
    try {
      final dir = await WhisperModelManager().getModelsDirectory(
        customDirectory: customDirectory,
      );
      for (final model in WhisperModelInfo.catalog) {
        if (_tasks.containsKey(model.id)) continue;
        final stagingPath = p.join(dir.path, '${model.fileName}.staged');
        final bytes = await SegmentedDownloader.getPartialBytes(stagingPath);
        if (bytes > 0 && bytes < model.sizeBytes) {
          _tasks[model.id] = ModelDownloadTask(
            model: model,
            state: ModelDownloadState.paused,
            progress: (bytes / model.sizeBytes).clamp(0.0, 0.94),
            downloadedBytes: bytes,
            totalBytes: model.sizeBytes,
            statusMessage:
                'Paused (${(bytes / (1024 * 1024)).toStringAsFixed(1)} / ${(model.sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB)',
          );
        }
      }
      _emit();
    } catch (_) {}
  }

  Future<void> startOrResumeDownload(
    WhisperModelInfo model, {
    String? customDirectory,
    void Function()? onCompleted,
  }) async {
    final existing = _tasks[model.id];
    if (existing != null && existing.state == ModelDownloadState.downloading) {
      return; // Prevent duplicate concurrent download for same model
    }

    // Pre-check available storage
    try {
      final diag = await DeviceInfoService().getDiagnostics();
      if (diag.internalFreeBytes > 0 &&
          diag.internalFreeBytes < model.sizeBytes + 32 * 1024 * 1024) {
        _tasks[model.id] = ModelDownloadTask(
          model: model,
          state: ModelDownloadState.failed,
          totalBytes: model.sizeBytes,
          statusMessage: 'Insufficient storage space',
          errorMessage:
              'Need at least ${model.formattedSize} + 32 MB free. Available: ${DeviceDiagnostics.formatBytes(diag.internalFreeBytes)}.',
        );
        _emit();
        return;
      }
    } catch (_) {}

    _pausedIds.remove(model.id);
    final cancelToken = CancelToken();
    _cancelTokens[model.id] = cancelToken;

    final dir = await WhisperModelManager().getModelsDirectory(
      customDirectory: customDirectory,
    );
    final stagingPath = p.join(dir.path, '${model.fileName}.staged');
    final initialBytes = await SegmentedDownloader.getPartialBytes(stagingPath);

    _tasks[model.id] = ModelDownloadTask(
      model: model,
      state: ModelDownloadState.downloading,
      progress: (initialBytes / model.sizeBytes).clamp(0.0, 0.94),
      downloadedBytes: initialBytes,
      totalBytes: model.sizeBytes,
      statusMessage: initialBytes > 0
          ? 'Resuming from ${(initialBytes / (1024 * 1024)).toStringAsFixed(1)} MB...'
          : 'Connecting to Hugging Face...',
    );
    _emit();

    await ForegroundServiceBridge().startOrUpdate(
      title: 'Downloading ${model.displayName}',
      stage: 'Starting model download...',
      progressPercent: (_tasks[model.id]!.progress * 100).round(),
    );

    DownloadProgressStats? latestStats;
    try {
      await WhisperModelManager().downloadModel(
        model: model,
        cancelToken: cancelToken,
        customDirectory: customDirectory,
        onStats: (stats) => latestStats = stats,
        onProgress: (pFrac, status) async {
          final st = latestStats;
          final isVerifying = pFrac >= 0.95;
          _tasks[model.id] = ModelDownloadTask(
            model: model,
            state: isVerifying
                ? ModelDownloadState.verifying
                : ModelDownloadState.downloading,
            progress: pFrac.clamp(0.0, 1.0),
            downloadedBytes: st?.downloadedBytes ?? initialBytes,
            totalBytes: (st != null && st.totalBytes > 0) ? st.totalBytes : model.sizeBytes,
            speedBytesPerSec: st?.currentSpeedBytesPerSec,
            averageSpeedBytesPerSec: st?.averageSpeedBytesPerSec,
            etaSeconds: st?.etaSeconds,
            activeParts: st?.activeParts ?? 1,
            completedParts: st?.completedParts ?? 0,
            totalParts: st?.totalParts ?? 1,
            statusMessage: status,
          );
          _emit();

          await ForegroundServiceBridge().startOrUpdate(
            title: 'Downloading ${model.displayName}',
            stage: status,
            progressPercent: (pFrac * 100).round(),
          );
        },
      );

      _tasks[model.id] = ModelDownloadTask(
        model: model,
        state: ModelDownloadState.completed,
        progress: 1.0,
        downloadedBytes: model.sizeBytes,
        totalBytes: model.sizeBytes,
        statusMessage: 'Installed & SHA-256 verified',
      );
      _emit();
      onCompleted?.call();
    } catch (e) {
      if (_pausedIds.contains(model.id)) {
        final pausedBytes = await SegmentedDownloader.getPartialBytes(stagingPath);
        _tasks[model.id] = ModelDownloadTask(
          model: model,
          state: ModelDownloadState.paused,
          progress: (pausedBytes / model.sizeBytes).clamp(0.0, 0.94),
          downloadedBytes: pausedBytes,
          totalBytes: model.sizeBytes,
          statusMessage:
              'Paused (${(pausedBytes / (1024 * 1024)).toStringAsFixed(1)} / ${(model.sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB)',
        );
      } else if (cancelToken.isCancelled) {
        _tasks.remove(model.id);
      } else {
        final errStr = e.toString();
        final isNetwork = errStr.contains('SocketException') ||
            errStr.contains('connection') ||
            errStr.contains('timeout');
        _tasks[model.id] = ModelDownloadTask(
          model: model,
          state: ModelDownloadState.failed,
          progress: (initialBytes / model.sizeBytes).clamp(0.0, 0.94),
          downloadedBytes: initialBytes,
          totalBytes: model.sizeBytes,
          statusMessage: isNetwork
              ? 'Network disconnected — tap Retry to resume'
              : 'Download failed — tap Retry',
          errorMessage: errStr,
        );
      }
      _emit();
    } finally {
      _cancelTokens.remove(model.id);
      final anyActive = _tasks.values.any((t) =>
          t.state == ModelDownloadState.downloading ||
          t.state == ModelDownloadState.verifying);
      if (!anyActive) {
        await ForegroundServiceBridge().stop();
      }
    }
  }

  void pauseDownload(String modelId) {
    _pausedIds.add(modelId);
    _cancelTokens[modelId]?.cancel('__PAUSE__');
  }

  Future<void> cancelDownload(String modelId, {String? customDirectory}) async {
    _pausedIds.remove(modelId);
    _cancelTokens[modelId]?.cancel('__CANCEL__');
    _cancelTokens.remove(modelId);
    _tasks.remove(modelId);
    _emit();

    try {
      final model = WhisperModelInfo.catalog.firstWhere((m) => m.id == modelId);
      final dir = await WhisperModelManager().getModelsDirectory(
        customDirectory: customDirectory,
      );
      final stagingPath = p.join(dir.path, '${model.fileName}.staged');
      await SegmentedDownloader.deletePartialFiles(stagingPath);
    } catch (_) {}
  }
}
