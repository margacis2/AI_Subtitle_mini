import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:dio/dio.dart';

class DownloadProgressStats {
  final int downloadedBytes;
  final int totalBytes;
  final double currentSpeedBytesPerSec;
  final double averageSpeedBytesPerSec;
  final int? etaSeconds;
  final int activeParts;
  final int completedParts;
  final int totalParts;
  final bool supportsRange;

  const DownloadProgressStats({
    required this.downloadedBytes,
    required this.totalBytes,
    required this.currentSpeedBytesPerSec,
    required this.averageSpeedBytesPerSec,
    this.etaSeconds,
    required this.activeParts,
    required this.completedParts,
    required this.totalParts,
    required this.supportsRange,
  });

  double get fraction => totalBytes > 0 ? (downloadedBytes / totalBytes).clamp(0.0, 1.0) : 0.0;
}

/// Streaming, memory-safe segmented HTTP Range downloader with automatic
/// single-stream fallback and persistent `.partN` recovery.
class SegmentedDownloader {
  static Future<void> downloadFile({
    required String url,
    required String destPath,
    required CancelToken cancelToken,
    required void Function(DownloadProgressStats stats) onProgress,
    int maxSegments = 3,
    int minSegmentedBytes = 8 * 1024 * 1024,
    int fallbackTotalBytes = 0,
    Dio? dioOverride,
  }) async {
    final dio = dioOverride ??
        Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 20),
            receiveTimeout: const Duration(minutes: 5),
            followRedirects: true,
          ),
        );

    try {
      bool supportsRange = false;
      int totalBytes = fallbackTotalBytes;

      try {
        final headResp = await dio.head<void>(
          url,
          cancelToken: cancelToken,
          options: Options(
            followRedirects: true,
            validateStatus: (s) => s != null && s >= 200 && s < 400,
          ),
        );
        final acceptRanges =
            headResp.headers.value('accept-ranges')?.toLowerCase() ?? '';
        supportsRange = acceptRanges.contains('bytes');
        final lenHeader = headResp.headers.value('content-length');
        final parsedLen = lenHeader != null ? int.tryParse(lenHeader) ?? 0 : 0;
        if (parsedLen > 0) totalBytes = parsedLen;
      } catch (_) {
        // Proceed with single-stream if HEAD is blocked by CDN
      }

      final useSegmented = supportsRange &&
          totalBytes >= minSegmentedBytes &&
          maxSegments > 1;

      if (useSegmented) {
        await _downloadSegmented(
          dio: dio,
          url: url,
          destPath: destPath,
          totalBytes: totalBytes,
          segmentsCount: maxSegments.clamp(2, 4),
          cancelToken: cancelToken,
          onProgress: onProgress,
        );
      } else {
        await _downloadSingleStream(
          dio: dio,
          url: url,
          destPath: destPath,
          fallbackTotalBytes: totalBytes,
          supportsRange: supportsRange,
          cancelToken: cancelToken,
          onProgress: onProgress,
        );
      }
    } finally {
      if (dioOverride == null) {
        dio.close();
      }
    }
  }

  static Future<void> _downloadSegmented({
    required Dio dio,
    required String url,
    required String destPath,
    required int totalBytes,
    required int segmentsCount,
    required CancelToken cancelToken,
    required void Function(DownloadProgressStats stats) onProgress,
  }) async {
    final metaFile = File('$destPath.seg_meta.json');
    final chunkSize = (totalBytes / segmentsCount).ceil();
    final List<({int index, int start, int end})> ranges = [];

    for (int i = 0; i < segmentsCount; i++) {
      final start = i * chunkSize;
      if (start >= totalBytes) break;
      final end = min(totalBytes - 1, (i + 1) * chunkSize - 1);
      ranges.add((index: i, start: start, end: end));
    }

    await metaFile.writeAsString(jsonEncode({
      'url': url,
      'totalBytes': totalBytes,
      'segments': ranges.length,
    }));

    final partBytes = List<int>.filled(ranges.length, 0);
    final partDone = List<bool>.filled(ranges.length, false);
    int initialSum = 0;

    for (final r in ranges) {
      final partFile = File('$destPath.part${r.index}');
      if (await partFile.exists()) {
        final len = await partFile.length();
        final expectedLen = r.end - r.start + 1;
        if (len > expectedLen) {
          await partFile.delete();
        } else {
          partBytes[r.index] = len;
          initialSum += len;
          if (len == expectedLen) {
            partDone[r.index] = true;
          }
        }
      }
    }

    final sw = Stopwatch()..start();
    int lastWindowMs = 0;
    int lastWindowBytes = initialSum;
    double currentSpeed = 0.0;

    void emitProgress() {
      final totalDownloaded = partBytes.fold<int>(0, (a, b) => a + b);
      final nowMs = sw.elapsedMilliseconds;
      final dtSec = (nowMs - lastWindowMs) / 1000.0;
      if (dtSec >= 0.4) {
        final delta = (totalDownloaded - lastWindowBytes).clamp(0, totalBytes);
        currentSpeed = delta / dtSec;
        lastWindowMs = nowMs;
        lastWindowBytes = totalDownloaded;
      }
      final avgSpeed = nowMs > 300
          ? ((totalDownloaded - initialSum).clamp(0, totalBytes) / (nowMs / 1000.0))
          : currentSpeed;
      final remaining = (totalBytes - totalDownloaded).clamp(0, totalBytes);
      final effectiveSpeed = currentSpeed > 1024 ? currentSpeed : avgSpeed;
      final eta = effectiveSpeed > 1024 ? (remaining / effectiveSpeed).round() : null;

      final completedCount = partDone.where((d) => d).length;
      final activeCount = ranges.length - completedCount;

      onProgress(DownloadProgressStats(
        downloadedBytes: totalDownloaded,
        totalBytes: totalBytes,
        currentSpeedBytesPerSec: currentSpeed,
        averageSpeedBytesPerSec: avgSpeed,
        etaSeconds: eta,
        activeParts: activeCount,
        completedParts: completedCount,
        totalParts: ranges.length,
        supportsRange: true,
      ));
    }

    emitProgress();

    await Future.wait(ranges.map((r) async {
      if (partDone[r.index]) return;
      final partFile = File('$destPath.part${r.index}');
      final expectedLen = r.end - r.start + 1;

      const maxSegmentAttempts = 3;
      for (int attempt = 1; attempt <= maxSegmentAttempts; attempt++) {
        try {
          final existing = await partFile.exists() ? await partFile.length() : 0;
          partBytes[r.index] = existing;
          if (existing == expectedLen) {
            partDone[r.index] = true;
            emitProgress();
            return;
          } else if (existing > expectedLen) {
            partBytes[r.index] = 0;
            await partFile.delete();
          }

          final curExisting = partBytes[r.index];
          final rangeStart = r.start + curExisting;

          final resp = await dio.get<ResponseBody>(
            url,
            cancelToken: cancelToken,
            options: Options(
              responseType: ResponseType.stream,
              headers: {'Range': 'bytes=$rangeStart-${r.end}'},
              followRedirects: true,
              validateStatus: (s) => s != null && (s == 200 || s == 206),
            ),
          );

          final isPartial = resp.statusCode == 206;
          if (!isPartial && curExisting > 0) {
            partBytes[r.index] = 0;
            if (await partFile.exists()) await partFile.delete();
          }

          final sink =
              partFile.openWrite(mode: isPartial ? FileMode.append : FileMode.write);
          int lastNotify = 0;
          try {
            await for (final chunk in resp.data!.stream) {
              if (cancelToken.isCancelled) {
                throw DioException.requestCancelled(
                  requestOptions: resp.requestOptions,
                  reason: cancelToken.cancelError?.toString() ?? 'Cancelled',
                );
              }
              sink.add(chunk);
              partBytes[r.index] += chunk.length;
              final now = sw.elapsedMilliseconds;
              if (now - lastNotify >= 180) {
                lastNotify = now;
                emitProgress();
              }
            }
            await sink.flush();
          } finally {
            await sink.close();
          }

          final actualLen = await partFile.length();
          if (actualLen != expectedLen) {
            throw FileSystemException(
              'Segment ${r.index} incomplete ($actualLen / $expectedLen bytes)',
              partFile.path,
            );
          }
          partDone[r.index] = true;
          emitProgress();
          return;
        } on DioException catch (e) {
          if (cancelToken.isCancelled || CancelToken.isCancel(e)) rethrow;
          final sc = e.response?.statusCode;
          if (sc == 403 || sc == 404 || sc == 416 || attempt == maxSegmentAttempts) {
            rethrow;
          }
          await Future<void>.delayed(Duration(milliseconds: 500 * attempt));
        } catch (_) {
          if (cancelToken.isCancelled || attempt == maxSegmentAttempts) rethrow;
          await Future<void>.delayed(Duration(milliseconds: 500 * attempt));
        }
      }
    }));

    // Merge verified segments sequentially into .download then rename
    final mergedTemp = File('$destPath.download');
    final outSink = mergedTemp.openWrite(mode: FileMode.write);
    try {
      for (final r in ranges) {
        final pf = File('$destPath.part${r.index}');
        await outSink.addStream(pf.openRead());
      }
      await outSink.flush();
    } finally {
      await outSink.close();
    }

    final finalLen = await mergedTemp.length();
    if (finalLen != totalBytes) {
      throw FileSystemException(
        'Merged file size mismatch ($finalLen != $totalBytes)',
        mergedTemp.path,
      );
    }

    final destFile = File(destPath);
    if (await destFile.exists()) await destFile.delete();
    await mergedTemp.rename(destPath);

    for (final r in ranges) {
      final pf = File('$destPath.part${r.index}');
      if (await pf.exists()) await pf.delete();
    }
    if (await metaFile.exists()) await metaFile.delete();
  }

  static Future<void> _downloadSingleStream({
    required Dio dio,
    required String url,
    required String destPath,
    required int fallbackTotalBytes,
    required bool supportsRange,
    required CancelToken cancelToken,
    required void Function(DownloadProgressStats stats) onProgress,
  }) async {
    final tempFile = File('$destPath.download');
    const maxAttempts = 3;

    for (int attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        int existingBytes = await tempFile.exists() ? await tempFile.length() : 0;
        if (fallbackTotalBytes > 0 && existingBytes >= fallbackTotalBytes) {
          existingBytes = 0;
          await tempFile.delete();
        }

        final headers = <String, dynamic>{};
        if (existingBytes > 0) {
          headers['Range'] = 'bytes=$existingBytes-';
        }

        final resp = await dio.get<ResponseBody>(
          url,
          cancelToken: cancelToken,
          options: Options(
            responseType: ResponseType.stream,
            headers: headers,
            followRedirects: true,
            validateStatus: (s) => s != null && s >= 200 && s < 400,
          ),
        );

        final isPartial = resp.statusCode == 206 && existingBytes > 0;
        if (!isPartial && await tempFile.exists()) {
          existingBytes = 0;
          await tempFile.delete();
        }

        final lenHeader = resp.headers.value('content-length');
        final remLen = lenHeader != null ? int.tryParse(lenHeader) ?? 0 : 0;
        final totalBytes = isPartial
            ? (existingBytes + remLen)
            : (remLen > 0 ? remLen : fallbackTotalBytes);

        final sink =
            tempFile.openWrite(mode: isPartial ? FileMode.append : FileMode.write);
        final sw = Stopwatch()..start();
        int received = existingBytes;
        int lastWindowMs = 0;
        int lastWindowBytes = existingBytes;
        double currentSpeed = 0.0;

        try {
          await for (final chunk in resp.data!.stream) {
            if (cancelToken.isCancelled) {
              throw DioException.requestCancelled(
                requestOptions: resp.requestOptions,
                reason: cancelToken.cancelError?.toString() ?? 'Cancelled',
              );
            }
            sink.add(chunk);
            received += chunk.length;

            final nowMs = sw.elapsedMilliseconds;
            final dt = (nowMs - lastWindowMs) / 1000.0;
            if (dt >= 0.25) {
              currentSpeed = (received - lastWindowBytes)
                      .clamp(0, totalBytes > 0 ? totalBytes : received) /
                  dt;
              lastWindowMs = nowMs;
              lastWindowBytes = received;

              final avgSpeed = nowMs > 300
                  ? (received - existingBytes) / (nowMs / 1000.0)
                  : currentSpeed;
              final eff = currentSpeed > 1024 ? currentSpeed : avgSpeed;
              final eta = (totalBytes > 0 && eff > 1024)
                  ? ((totalBytes - received).clamp(0, totalBytes) / eff).round()
                  : null;

              onProgress(DownloadProgressStats(
                downloadedBytes: received,
                totalBytes: totalBytes,
                currentSpeedBytesPerSec: currentSpeed,
                averageSpeedBytesPerSec: avgSpeed,
                etaSeconds: eta,
                activeParts: 1,
                completedParts: 0,
                totalParts: 1,
                supportsRange: supportsRange,
              ));
            }
          }
          await sink.flush();
          final totalElapsed = sw.elapsedMilliseconds / 1000.0;
          final avgFinal = totalElapsed > 0.01
              ? (received - existingBytes) / totalElapsed
              : 0.0;
          onProgress(DownloadProgressStats(
            downloadedBytes: received,
            totalBytes: totalBytes > 0 ? totalBytes : received,
            currentSpeedBytesPerSec: avgFinal,
            averageSpeedBytesPerSec: avgFinal,
            etaSeconds: 0,
            activeParts: 0,
            completedParts: 1,
            totalParts: 1,
            supportsRange: supportsRange,
          ));
        } finally {
          await sink.close();
        }

        final destFile = File(destPath);
        if (await destFile.exists()) await destFile.delete();
        await tempFile.rename(destPath);
        return;
      } on DioException catch (e) {
        if (cancelToken.isCancelled || CancelToken.isCancel(e)) rethrow;
        final sc = e.response?.statusCode;
        if (sc == 403 || sc == 404 || sc == 416 || attempt == maxAttempts) {
          rethrow;
        }
        await Future<void>.delayed(Duration(milliseconds: 600 * attempt));
      } catch (_) {
        if (cancelToken.isCancelled || attempt == maxAttempts) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 600 * attempt));
      }
    }
  }

  /// Calculates total already-downloaded bytes across `.partN` or `.download` files
  /// so paused/interrupted downloads show real progress immediately on restart.
  static Future<int> getPartialBytes(String destPath) async {
    int sum = 0;
    for (int i = 0; i < 4; i++) {
      final pf = File('$destPath.part$i');
      if (await pf.exists()) sum += await pf.length();
    }
    if (sum > 0) return sum;
    final df = File('$destPath.download');
    if (await df.exists()) return await df.length();
    return 0;
  }

  static Future<void> deletePartialFiles(String destPath) async {
    for (int i = 0; i < 4; i++) {
      final pf = File('$destPath.part$i');
      if (await pf.exists()) await pf.delete();
    }
    final df = File('$destPath.download');
    if (await df.exists()) await df.delete();
    final mf = File('$destPath.seg_meta.json');
    if (await mf.exists()) await mf.delete();
  }
}
