import 'dart:io';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../data/database/app_database.dart';
import '../../domain/entities/whisper_model_info.dart';
import '../bindings/rust_scheduler_ffi.dart';

class WhisperModelManager {
  static final WhisperModelManager _instance = WhisperModelManager._internal();
  factory WhisperModelManager() => _instance;
  WhisperModelManager._internal();

  final AppDatabase _db = AppDatabase();
  final Dio _dio = Dio();

  Future<Directory> getModelsDirectory({String? customDirectory}) async {
    if (customDirectory != null && customDirectory.isNotEmpty) {
      final dir = Directory(p.join(customDirectory, 'whisper_models'));
      try {
        if (!await dir.exists()) await dir.create(recursive: true);
        return dir;
      } catch (_) {}
    }
    final appDir = await getApplicationSupportDirectory();
    final dir = Directory(p.join(appDir.path, 'whisper_models'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<List<WhisperModelInfo>> getModelsWithStatus({String? customDirectory}) async {
    final installed = await _db.getInstalledModels();
    final installedMap = {for (var i in installed) i['id'] as String: i['local_path'] as String};
    final modelsDir = await getModelsDirectory(customDirectory: customDirectory);

    return WhisperModelInfo.catalog.map((info) {
      final recordedPath = installedMap[info.id];
      final diskFile = File(p.join(modelsDir.path, info.fileName));

      final recordedExists = recordedPath != null && File(recordedPath).existsSync();
      final diskExists = diskFile.existsSync();
      final exists = recordedExists || diskExists;
      final actualPath = recordedExists ? recordedPath : (diskExists ? diskFile.path : null);

      return info.copyWith(
        isInstalled: exists,
        localPath: actualPath,
      );
    }).toList();
  }

  Future<int> getTotalModelsStorageBytes({String? customDirectory}) async {
    final models = await getModelsWithStatus(customDirectory: customDirectory);
    int total = 0;
    for (final m in models) {
      if (m.isInstalled && m.localPath != null) {
        final f = File(m.localPath!);
        if (await f.exists()) {
          total += await f.length();
        }
      }
    }
    return total;
  }

  /// Downloads a Whisper model with HTTP Range resumption and Rust SHA-256 verification.
  Future<void> downloadModel({
    required WhisperModelInfo model,
    required void Function(double progress, String status) onProgress,
    CancelToken? cancelToken,
    String? customDirectory,
  }) async {
    final modelsDir = await getModelsDirectory(customDirectory: customDirectory);
    final targetFile = File(p.join(modelsDir.path, model.fileName));
    final tempFile = File(p.join(modelsDir.path, '${model.fileName}.download'));

    int existingBytes = 0;
    if (await tempFile.exists()) {
      existingBytes = await tempFile.length();
      if (existingBytes >= model.sizeBytes) {
        existingBytes = 0;
        await tempFile.delete();
      }
    }

    onProgress(0.01, existingBytes > 0 ? 'Resuming download from ${(existingBytes / (1024 * 1024)).toStringAsFixed(1)} MB...' : 'Connecting to Hugging Face...');

    try {
      final headers = <String, dynamic>{};
      if (existingBytes > 0) {
        headers['Range'] = 'bytes=$existingBytes-';
      }

      final response = await _dio.get<ResponseBody>(
        model.downloadUrl,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.stream,
          headers: headers,
          followRedirects: true,
          validateStatus: (status) => status != null && status >= 200 && status < 400,
        ),
      );

      final isPartial = response.statusCode == 206 && existingBytes > 0;
      if (!isPartial && await tempFile.exists()) {
        existingBytes = 0;
        await tempFile.delete();
      }

      final contentLenHeader = response.headers.value('content-length');
      final remainingLen = contentLenHeader != null ? int.tryParse(contentLenHeader) ?? 0 : 0;
      final totalBytes = isPartial
          ? (existingBytes + remainingLen)
          : (remainingLen > 0 ? remainingLen : model.sizeBytes);

      final sink = tempFile.openWrite(mode: isPartial ? FileMode.append : FileMode.write);
      int received = existingBytes;
      int lastNotifyMs = 0;

      try {
        await for (final chunk in response.data!.stream) {
          if (cancelToken?.isCancelled == true) {
            throw DioException.requestCancelled(
              requestOptions: response.requestOptions,
              reason: 'Cancelled by user',
            );
          }
          sink.add(chunk);
          received += chunk.length;

          final now = DateTime.now().millisecondsSinceEpoch;
          if (now - lastNotifyMs >= 120) {
            lastNotifyMs = now;
            final frac = totalBytes > 0 ? (received / totalBytes).clamp(0.0, 1.0) : 0.0;
            final mbRec = (received / (1024 * 1024)).toStringAsFixed(1);
            final mbTot = (totalBytes / (1024 * 1024)).toStringAsFixed(1);
            onProgress(frac * 0.94, 'Downloading ${model.displayName} ($mbRec / $mbTot MB)...');
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      final downloadedBytes = await tempFile.length();
      if (downloadedBytes < 1024 * 1024) {
        throw Exception('Downloaded file is invalid or too small ($downloadedBytes bytes).');
      }

      // Verify GGML magic header ("lmgg" little-endian -> bytes 'l','m','g','g' or 'g','g','m','l')
      final headerBytes = await tempFile.openRead(0, 4).first;
      if (headerBytes.length < 4) {
        throw Exception('Invalid model file header.');
      }
      final magic = String.fromCharCodes(headerBytes);
      if (magic != 'lmgg' && magic != 'ggml' && magic != 'GGUF') {
        throw Exception('Invalid GGML/GGUF header ($magic). Download rejected.');
      }

      // Verify SHA-256 checksum via Rust streaming verifier
      onProgress(0.96, 'Verifying SHA-256 integrity...');
      if (model.sha256 != null && model.sha256!.isNotEmpty) {
        final ok = await RustSchedulerFfi().verifyFileSha256(tempFile.path, model.sha256!);
        if (!ok) {
          // Delete corrupt partial file so user doesn't resume bad bytes
          if (await tempFile.exists()) await tempFile.delete();
          throw Exception('SHA-256 verification failed for ${model.displayName}. Corrupt download rejected.');
        }
      }

      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      await tempFile.rename(targetFile.path);

      await _db.recordModelInstallation(
        id: model.id,
        displayName: model.displayName,
        fileName: model.fileName,
        localPath: targetFile.path,
        sizeBytes: downloadedBytes,
        sha256: model.sha256,
      );

      onProgress(1.0, '${model.displayName} installed and verified.');
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        // Keep .download file on user cancel so download can be resumed later!
        rethrow;
      }
      rethrow;
    }
  }

  Future<void> deleteModel(String modelId, {String? customDirectory}) async {
    final modelsDir = await getModelsDirectory(customDirectory: customDirectory);
    final modelInfo = WhisperModelInfo.catalog.firstWhere((m) => m.id == modelId);
    final targetFile = File(p.join(modelsDir.path, modelInfo.fileName));
    final tempFile = File(p.join(modelsDir.path, '${modelInfo.fileName}.download'));

    if (await targetFile.exists()) await targetFile.delete();
    if (await tempFile.exists()) await tempFile.delete();

    final installed = await _db.getInstalledModels();
    for (final row in installed) {
      if (row['id'] == modelId) {
        final path = row['local_path'] as String?;
        if (path != null && File(path).existsSync()) {
          await File(path).delete();
        }
      }
    }
    await _db.removeModelInstallation(modelId);
  }
}
