import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/platform/device_info_service.dart';
import '../../core/platform/foreground_service_bridge.dart';
import '../../data/database/app_database.dart';
import '../../native/storage/segmented_downloader.dart';
import '../../native/translation/onnx_translation_engine.dart';
import '../entities/translation_pack_info.dart';

enum PackDownloadState {
  idle,
  downloading,
  paused,
  verifying,
  completed,
  failed,
}

class PackDownloadTask {
  final TranslationPackInfo pack;
  final PackDownloadState state;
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

  const PackDownloadTask({
    required this.pack,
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
      '${((totalBytes > 0 ? totalBytes : pack.totalSizeBytes) / (1024 * 1024)).toStringAsFixed(1)} MB';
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

class TranslationPackManager {
  static final TranslationPackManager _instance =
      TranslationPackManager._internal();
  factory TranslationPackManager() => _instance;
  TranslationPackManager._internal();

  final AppDatabase _db = AppDatabase();
  final Map<String, PackDownloadTask> _tasks = {};
  final Map<String, CancelToken> _cancelTokens = {};
  final Set<String> _pausedIds = {};
  final StreamController<Map<String, PackDownloadTask>> _controller =
      StreamController<Map<String, PackDownloadTask>>.broadcast();

  Stream<Map<String, PackDownloadTask>> get tasksStream => _controller.stream;
  Map<String, PackDownloadTask> get currentTasks => Map.unmodifiable(_tasks);

  void _emit() {
    if (!_controller.isClosed) {
      _controller.add(Map.unmodifiable(_tasks));
    }
  }

  Future<Directory> _packDir(String packId) async {
    final appDir = await getApplicationSupportDirectory();
    final dir = Directory(p.join(appDir.path, 'translation_packs', packId));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<List<TranslationPackInfo>> getPacksWithStatus() async {
    final installed = await _db.getInstalledLanguagePacks();
    final installedMap = {
      for (var i in installed) i['id'] as String: i['local_path'] as String,
    };

    final result = <TranslationPackInfo>[];
    for (final info in TranslationPackInfo.catalog) {
      final localPath = installedMap[info.id];
      bool isInst = false;
      if (localPath != null && Directory(localPath).existsSync()) {
        final enc = File(p.join(localPath, 'encoder_model_quantized.onnx'));
        final dec = File(p.join(localPath, 'decoder_model_quantized.onnx'));
        final tok = File(p.join(localPath, 'tokenizer.json'));
        isInst = enc.existsSync() &&
            dec.existsSync() &&
            tok.existsSync() &&
            tok.lengthSync() > 512;
      }
      result.add(info.copyWith(isInstalled: isInst, localPath: localPath));
    }
    return result;
  }

  Future<void> scanInterruptedDownloads() async {
    try {
      final appDir = await getApplicationSupportDirectory();
      for (final pack in TranslationPackInfo.catalog) {
        if (_tasks.containsKey(pack.id)) continue;
        final dir = Directory(p.join(appDir.path, 'translation_packs', pack.id));
        if (!await dir.exists()) continue;

        final encPath = p.join(dir.path, 'encoder_model_quantized.onnx');
        final decPath = p.join(dir.path, 'decoder_model_quantized.onnx');
        final tokPath = p.join(dir.path, 'tokenizer.json');

        int bytes = 0;
        if (await File(tokPath).exists()) bytes += await File(tokPath).length();
        if (await File(encPath).exists()) {
          bytes += await File(encPath).length();
        } else {
          bytes += await SegmentedDownloader.getPartialBytes(encPath);
        }
        if (await File(decPath).exists()) {
          bytes += await File(decPath).length();
        } else {
          bytes += await SegmentedDownloader.getPartialBytes(decPath);
        }

        if (bytes > 0 && !(await File(encPath).exists() && await File(decPath).exists() && await File(tokPath).exists())) {
          _tasks[pack.id] = PackDownloadTask(
            pack: pack,
            state: PackDownloadState.paused,
            progress: (bytes / pack.totalSizeBytes).clamp(0.0, 0.96),
            downloadedBytes: bytes,
            totalBytes: pack.totalSizeBytes,
            statusMessage:
                'Paused (${(bytes / (1024 * 1024)).toStringAsFixed(1)} / ${(pack.totalSizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB)',
          );
        }
      }
      _emit();
    } catch (_) {}
  }

  Future<void> startOrResumePack(
    TranslationPackInfo pack, {
    void Function()? onCompleted,
  }) async {
    final existing = _tasks[pack.id];
    if (existing != null && existing.state == PackDownloadState.downloading) {
      return;
    }

    try {
      final diag = await DeviceInfoService().getDiagnostics();
      if (diag.internalFreeBytes > 0 &&
          diag.internalFreeBytes < pack.totalSizeBytes + 50 * 1024 * 1024) {
        _tasks[pack.id] = PackDownloadTask(
          pack: pack,
          state: PackDownloadState.failed,
          totalBytes: pack.totalSizeBytes,
          statusMessage: 'Insufficient storage space',
          errorMessage:
              'Need ${pack.formattedSize} + 50 MB free. Available: ${DeviceDiagnostics.formatBytes(diag.internalFreeBytes)}.',
        );
        _emit();
        return;
      }
    } catch (_) {}

    _pausedIds.remove(pack.id);
    final cancelToken = CancelToken();
    _cancelTokens[pack.id] = cancelToken;

    final packDir = await _packDir(pack.id);
    final encoderPath = p.join(packDir.path, 'encoder_model_quantized.onnx');
    final decoderPath = p.join(packDir.path, 'decoder_model_quantized.onnx');
    final tokenizerPath = p.join(packDir.path, 'tokenizer.json');

    await ForegroundServiceBridge().startOrUpdate(
      title: 'Downloading ${pack.displayName}',
      stage: 'Preparing neural pack...',
      progressPercent: 1,
    );

    try {
      // 1. Tokenizer (skip if already valid)
      final tokFile = File(tokenizerPath);
      if (!await tokFile.exists() || await tokFile.length() < 512) {
        _tasks[pack.id] = PackDownloadTask(
          pack: pack,
          state: PackDownloadState.downloading,
          progress: 0.02,
          totalBytes: pack.totalSizeBytes,
          statusMessage: 'Downloading tokenizer vocabulary...',
        );
        _emit();
        await SegmentedDownloader.downloadFile(
          url: pack.tokenizerUrl,
          destPath: tokenizerPath,
          cancelToken: cancelToken,
          maxSegments: 1,
          onProgress: (st) {
            _tasks[pack.id] = PackDownloadTask(
              pack: pack,
              state: PackDownloadState.downloading,
              progress: 0.02 + st.fraction * 0.04,
              downloadedBytes: st.downloadedBytes,
              totalBytes: pack.totalSizeBytes,
              speedBytesPerSec: st.currentSpeedBytesPerSec,
              averageSpeedBytesPerSec: st.averageSpeedBytesPerSec,
              etaSeconds: st.etaSeconds,
              activeParts: st.activeParts,
              completedParts: st.completedParts,
              totalParts: st.totalParts,
              statusMessage: 'Downloading tokenizer...',
            );
            _emit();
          },
        );
      }

      final tokSize = await tokFile.length();
      int completedBaseBytes = tokSize;

      // 2. Encoder (skip if already complete)
      final encFile = File(encoderPath);
      if (!await encFile.exists() || await encFile.length() < 100000) {
        await SegmentedDownloader.downloadFile(
          url: pack.encoderUrl,
          destPath: encoderPath,
          cancelToken: cancelToken,
          maxSegments: 3,
          onProgress: (st) {
            final overallBytes = completedBaseBytes + st.downloadedBytes;
            final frac = (overallBytes / pack.totalSizeBytes).clamp(0.0, 0.96);
            _tasks[pack.id] = PackDownloadTask(
              pack: pack,
              state: PackDownloadState.downloading,
              progress: frac,
              downloadedBytes: overallBytes,
              totalBytes: pack.totalSizeBytes,
              speedBytesPerSec: st.currentSpeedBytesPerSec,
              averageSpeedBytesPerSec: st.averageSpeedBytesPerSec,
              etaSeconds: st.etaSeconds,
              activeParts: st.activeParts,
              completedParts: st.completedParts,
              totalParts: st.totalParts,
              statusMessage: 'Downloading Encoder (${st.completedParts}/${st.totalParts} parts)...',
            );
            _emit();
            ForegroundServiceBridge().startOrUpdate(
              title: 'Downloading ${pack.displayName}',
              stage: 'Encoder ${(frac * 100).round()}%',
              progressPercent: (frac * 100).round(),
            );
          },
        );
      }

      completedBaseBytes += await encFile.length();

      // 3. Decoder (skip if already complete)
      final decFile = File(decoderPath);
      if (!await decFile.exists() || await decFile.length() < 100000) {
        await SegmentedDownloader.downloadFile(
          url: pack.decoderUrl,
          destPath: decoderPath,
          cancelToken: cancelToken,
          maxSegments: 3,
          onProgress: (st) {
            final overallBytes = completedBaseBytes + st.downloadedBytes;
            final frac = (overallBytes / pack.totalSizeBytes).clamp(0.0, 0.97);
            _tasks[pack.id] = PackDownloadTask(
              pack: pack,
              state: PackDownloadState.downloading,
              progress: frac,
              downloadedBytes: overallBytes,
              totalBytes: pack.totalSizeBytes,
              speedBytesPerSec: st.currentSpeedBytesPerSec,
              averageSpeedBytesPerSec: st.averageSpeedBytesPerSec,
              etaSeconds: st.etaSeconds,
              activeParts: st.activeParts,
              completedParts: st.completedParts,
              totalParts: st.totalParts,
              statusMessage: 'Downloading Decoder (${st.completedParts}/${st.totalParts} parts)...',
            );
            _emit();
            ForegroundServiceBridge().startOrUpdate(
              title: 'Downloading ${pack.displayName}',
              stage: 'Decoder ${(frac * 100).round()}%',
              progressPercent: (frac * 100).round(),
            );
          },
        );
      }

      _tasks[pack.id] = PackDownloadTask(
        pack: pack,
        state: PackDownloadState.verifying,
        progress: 0.98,
        downloadedBytes: pack.totalSizeBytes,
        totalBytes: pack.totalSizeBytes,
        statusMessage: 'Validating ONNX model & tokenizer...',
      );
      _emit();

      final validation = await OnnxTranslationEngine.validatePackFiles(packDir.path);
      if (!validation.ok) {
        throw FileSystemException(validation.error ?? 'Pack validation failed');
      }

      await _db.recordLanguagePackInstallation(
        id: pack.id,
        sourceLang: pack.sourceLang,
        targetLang: pack.targetLang,
        displayName: pack.displayName,
        localPath: packDir.path,
      );

      _tasks[pack.id] = PackDownloadTask(
        pack: pack,
        state: PackDownloadState.completed,
        progress: 1.0,
        downloadedBytes: pack.totalSizeBytes,
        totalBytes: pack.totalSizeBytes,
        statusMessage: 'Installed & Verified',
      );
      _emit();
      onCompleted?.call();
    } catch (e) {
      if (_pausedIds.contains(pack.id)) {
        // Retain all completed files & partial .partN files for resume!
        int bytes = 0;
        if (await File(tokenizerPath).exists()) bytes += await File(tokenizerPath).length();
        if (await File(encoderPath).exists()) {
          bytes += await File(encoderPath).length();
        } else {
          bytes += await SegmentedDownloader.getPartialBytes(encoderPath);
        }
        if (await File(decoderPath).exists()) {
          bytes += await File(decoderPath).length();
        } else {
          bytes += await SegmentedDownloader.getPartialBytes(decoderPath);
        }
        _tasks[pack.id] = PackDownloadTask(
          pack: pack,
          state: PackDownloadState.paused,
          progress: (bytes / pack.totalSizeBytes).clamp(0.0, 0.96),
          downloadedBytes: bytes,
          totalBytes: pack.totalSizeBytes,
          statusMessage:
              'Paused (${(bytes / (1024 * 1024)).toStringAsFixed(1)} / ${pack.formattedSize})',
        );
      } else if (cancelToken.isCancelled) {
        _tasks.remove(pack.id);
      } else {
        _tasks[pack.id] = PackDownloadTask(
          pack: pack,
          state: PackDownloadState.failed,
          totalBytes: pack.totalSizeBytes,
          statusMessage: 'Download failed — tap Retry to resume',
          errorMessage: e.toString(),
        );
      }
      _emit();
    } finally {
      _cancelTokens.remove(pack.id);
      final anyActive = _tasks.values.any((t) =>
          t.state == PackDownloadState.downloading ||
          t.state == PackDownloadState.verifying);
      if (!anyActive) {
        await ForegroundServiceBridge().stop();
      }
    }
  }

  void pausePack(String packId) {
    _pausedIds.add(packId);
    _cancelTokens[packId]?.cancel('__PAUSE__');
  }

  Future<void> cancelPack(String packId) async {
    _pausedIds.remove(packId);
    _cancelTokens[packId]?.cancel('__CANCEL__');
    _cancelTokens.remove(packId);
    _tasks.remove(packId);
    _emit();

    final appDir = await getApplicationSupportDirectory();
    final packDir = Directory(p.join(appDir.path, 'translation_packs', packId));
    if (await packDir.exists()) {
      await packDir.delete(recursive: true);
    }
  }

  Future<void> uninstallPack(String packId) async {
    final appDir = await getApplicationSupportDirectory();
    final packDir = Directory(p.join(appDir.path, 'translation_packs', packId));
    if (await packDir.exists()) {
      await packDir.delete(recursive: true);
    }
    await _db.removeLanguagePackInstallation(packId);
    _tasks.remove(packId);
    _emit();
  }
}
