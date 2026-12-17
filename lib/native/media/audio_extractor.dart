import 'dart:async';
import 'dart:io';
import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/return_code.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class AudioExtractor {
  static final AudioExtractor _instance = AudioExtractor._internal();
  factory AudioExtractor() => _instance;
  AudioExtractor._internal();

  /// Extracts 16kHz 16-bit mono WAV audio required by Whisper speech engine.
  /// Reports genuine FFmpeg frame-time progress when [knownDurationMs] is available.
  Future<File> extractAudio({
    required String inputPath,
    required void Function(double progress, String status) onProgress,
    String? outputDir,
    int? knownDurationMs,
    bool applyNoiseReduction = false,
    bool Function()? isCancelled,
  }) async {
    final inputFile = File(inputPath);
    if (!await inputFile.exists()) {
      throw Exception('Media file not found at: $inputPath');
    }
    final inputLen = await inputFile.length();
    if (inputLen <= 0) {
      throw Exception('Media file is empty: $inputPath');
    }

    onProgress(0.05, 'Preparing 16kHz audio stream extraction...');
    final targetDir = outputDir != null ? Directory(outputDir) : await getTemporaryDirectory();
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }

    final safeBase = p.basenameWithoutExtension(inputPath).replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    final outputPath = p.join(targetDir.path, '${safeBase}_${DateTime.now().millisecondsSinceEpoch}_16k.wav');
    final outputFile = File(outputPath);

    if (await outputFile.exists()) {
      try {
        await outputFile.delete();
      } catch (_) {}
    }

    onProgress(0.10, 'Extracting 16kHz mono PCM track with FFmpeg...');

    // 1. Embedded FFmpegKit async execution with real statistics progress
    final ffmpegArgs = <String>[
      '-y',
      '-i',
      inputPath,
      '-vn',
      if (applyNoiseReduction) ...['-af', 'highpass=f=80,afftdn=nf=-25'],
      '-acodec',
      'pcm_s16le',
      '-ar',
      '16000',
      '-ac',
      '1',
      outputPath,
    ];

    if (Platform.isAndroid || Platform.isIOS) {
      final completer = Completer<ReturnCode?>();
      int? sessionId;
      String? lastLogs;

      try {
        final session = await FFmpegKit.executeWithArgumentsAsync(
          ffmpegArgs,
          (completedSession) async {
            final rc = await completedSession.getReturnCode();
            if (!ReturnCode.isSuccess(rc)) {
              lastLogs = await completedSession.getLogsAsString();
            }
            if (!completer.isCompleted) {
              completer.complete(rc);
            }
          },
          null,
          (stats) {
            if (isCancelled?.call() == true && sessionId != null) {
              FFmpegKit.cancel(sessionId);
              return;
            }
            if (knownDurationMs != null && knownDurationMs > 0) {
              final timeMs = stats.getTime();
              final frac = (timeMs / knownDurationMs).clamp(0.0, 0.98);
              onProgress(0.10 + frac * 0.88, 'Extracting audio (${(frac * 100).toStringAsFixed(0)}%)...');
            }
          },
        );
        sessionId = session.getSessionId();

        final rc = await completer.future;
        if (isCancelled?.call() == true) {
          if (await outputFile.exists()) await outputFile.delete();
          throw Exception('Audio extraction cancelled by user.');
        }

        if (ReturnCode.isSuccess(rc) && await outputFile.exists() && (await outputFile.length()) > 44) {
          onProgress(1.0, 'Audio extraction complete.');
          return outputFile;
        }
        if (lastLogs != null && lastLogs!.isNotEmpty) {
          throw Exception('FFmpeg extraction failed: ${lastLogs!.split('\n').last}');
        }
      } catch (e) {
        if (e.toString().contains('cancelled')) rethrow;
      }
    }

    // 2. Desktop CLI ffmpeg fallback
    if (!Platform.isAndroid && !Platform.isIOS) {
      try {
        final result = await Process.run('ffmpeg', ffmpegArgs);

        if (result.exitCode == 0 && await outputFile.exists() && (await outputFile.length()) > 44) {
          onProgress(1.0, 'Audio extraction complete.');
          return outputFile;
        }
      } catch (_) {}
    }

    // 3. Direct WAV passthrough only if valid RIFF/WAVE header (> 44 bytes)
    if (inputPath.toLowerCase().endsWith('.wav') && inputLen > 44) {
      final header = await inputFile.openRead(0, 12).first;
      if (header.length >= 12 &&
          String.fromCharCodes(header.sublist(0, 4)) == 'RIFF' &&
          String.fromCharCodes(header.sublist(8, 12)) == 'WAVE') {
        final copied = await inputFile.copy(outputPath);
        onProgress(1.0, 'Using source WAV track directly.');
        return copied;
      }
    }

    throw Exception(
      'Failed to extract 16kHz audio track from $inputPath. Verify the file is not corrupted and contains a valid audio stream.',
    );
  }
}
