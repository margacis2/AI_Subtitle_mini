import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'package:flutter/foundation.dart';
import '../../domain/entities/subtitle_cue.dart';
import '../../domain/services/chunk_merger.dart';
import '../bindings/native_engine_ffi.dart';
import '../media/wav_utils.dart';

class WhisperTranscriptionMetrics {
  final List<SubtitleCue> cues;
  final int loadTimeMs;
  final int processTimeMs;
  final int audioDurationMs;
  final double rtf;
  final String? detectedLanguage;
  final double? languageConfidence;
  final int recoveredChunks;

  const WhisperTranscriptionMetrics({
    required this.cues,
    required this.loadTimeMs,
    required this.processTimeMs,
    required this.audioDurationMs,
    required this.rtf,
    this.detectedLanguage,
    this.languageConfidence,
    this.recoveredChunks = 0,
  });
}

class _IsolateTranscodeArgs {
  final SendPort sendPort;
  final String audioPath;
  final String modelPath;
  final String projectId;
  final String language;
  final int threadCount;
  final int targetChunkMs;
  final int startChunkIndex;
  final int availableRamBytes;
  final bool enableVad;
  final bool normalizeAudio;
  final bool noiseReduction;
  final bool wordTimestamps;
  final bool suppressHallucinations;
  final double vadSilenceThreshold;
  final List<Map<String, dynamic>> existingCues;

  const _IsolateTranscodeArgs({
    required this.sendPort,
    required this.audioPath,
    required this.modelPath,
    required this.projectId,
    required this.language,
    required this.threadCount,
    required this.targetChunkMs,
    required this.startChunkIndex,
    required this.availableRamBytes,
    required this.enableVad,
    required this.normalizeAudio,
    required this.noiseReduction,
    required this.wordTimestamps,
    required this.suppressHallucinations,
    required this.vadSilenceThreshold,
    required this.existingCues,
  });
}

class WhisperEngine {
  static final WhisperEngine _instance = WhisperEngine._internal();
  factory WhisperEngine() => _instance;
  WhisperEngine._internal();

  /// Runs genuine on-device C++ whisper.cpp inference inside a dedicated worker Isolate.
  /// Keeps the Flutter UI at 60 FPS, caches the loaded model across all chunks,
  /// streams audio windows in C++, applies VAD + 1.5s overlap deduplication,
  /// and supports immediate atomic cancellation or clean pause.
  Future<WhisperTranscriptionMetrics> transcribe({
    required String audioPath,
    required String modelPath,
    required String projectId,
    String language = 'auto',
    int threadCount = 4,
    int targetChunkMs = 30000,
    int startChunkIndex = 0,
    int availableRamBytes = 0,
    bool enableVad = true,
    bool normalizeAudio = true,
    bool noiseReduction = false,
    bool wordTimestamps = false,
    bool suppressHallucinations = true,
    double vadSilenceThreshold = 0.0022,
    List<SubtitleCue>? existingCues,
    Future<void> Function(List<SubtitleCue> newlyGenerated, List<SubtitleCue> allAccumulated)? onCuesGenerated,
    required void Function(double progress, String step) onProgress,
    void Function({
      required double progress,
      required String step,
      int? currentChunk,
      int? totalChunks,
      Duration? elapsed,
      Duration? estimatedRemaining,
      Duration? audioDuration,
      double? rtf,
    })? onDetailedProgress,
    bool Function()? isCancelled,
    bool Function()? isPaused,
  }) async {
    final audioFile = File(audioPath);
    if (!await audioFile.exists()) {
      throw Exception('Audio file not found: $audioPath');
    }
    if (modelPath.isEmpty || !await File(modelPath).exists()) {
      throw Exception(
        'Speech model file not found at: $modelPath. Download a model from AI Models first.',
      );
    }

    final receivePort = ReceivePort();
    Isolate? worker;
    bool cancelledSignalled = false;

    final cancelPoll = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!cancelledSignalled && (isCancelled?.call() == true || isPaused?.call() == true)) {
        cancelledSignalled = true;
        NativeEngineFfi().requestCancel();
      }
    });

    final completer = Completer<WhisperTranscriptionMetrics>();

    try {
      worker = await Isolate.spawn<_IsolateTranscodeArgs>(
        _whisperWorkerEntry,
        _IsolateTranscodeArgs(
          sendPort: receivePort.sendPort,
          audioPath: audioPath,
          modelPath: modelPath,
          projectId: projectId,
          language: language,
          threadCount: threadCount,
          targetChunkMs: targetChunkMs,
          startChunkIndex: startChunkIndex,
          availableRamBytes: availableRamBytes,
          enableVad: enableVad,
          normalizeAudio: normalizeAudio,
          noiseReduction: noiseReduction,
          wordTimestamps: wordTimestamps,
          suppressHallucinations: suppressHallucinations,
          vadSilenceThreshold: vadSilenceThreshold,
          existingCues: (existingCues ?? []).map((c) => c.toMap()).toList(),
        ),
      );

      receivePort.listen((msg) async {
        if (msg is! Map<String, dynamic>) return;
        final type = msg['type'] as String?;

        if (type == 'progress') {
          final progress = (msg['progress'] as num).toDouble();
          final step = msg['step'] as String;
          final currentChunk = msg['currentChunk'] as int?;
          final totalChunks = msg['totalChunks'] as int?;
          final elapsedMs = msg['elapsedMs'] as int?;
          final etaMs = msg['etaMs'] as int?;
          final audioDurMs = msg['audioDurationMs'] as int?;
          final rtf = (msg['rtf'] as num?)?.toDouble();

          onProgress(progress, step);
          onDetailedProgress?.call(
            progress: progress,
            step: step,
            currentChunk: currentChunk,
            totalChunks: totalChunks,
            elapsed: elapsedMs != null ? Duration(milliseconds: elapsedMs) : null,
            estimatedRemaining: etaMs != null ? Duration(milliseconds: etaMs) : null,
            audioDuration: audioDurMs != null ? Duration(milliseconds: audioDurMs) : null,
            rtf: rtf,
          );
        } else if (type == 'chunk_cues') {
          final newMaps = (msg['newCues'] as List).cast<Map<String, dynamic>>();
          final allMaps = (msg['allCues'] as List).cast<Map<String, dynamic>>();
          final newCues = newMaps.map(SubtitleCue.fromMap).toList();
          final allCues = allMaps.map(SubtitleCue.fromMap).toList();
          await onCuesGenerated?.call(newCues, allCues);
        } else if (type == 'done') {
          final allMaps = (msg['cues'] as List).cast<Map<String, dynamic>>();
          final metrics = WhisperTranscriptionMetrics(
            cues: allMaps.map(SubtitleCue.fromMap).toList(),
            loadTimeMs: msg['loadTimeMs'] as int? ?? 0,
            processTimeMs: msg['processTimeMs'] as int? ?? 0,
            audioDurationMs: msg['audioDurationMs'] as int? ?? 0,
            rtf: (msg['rtf'] as num?)?.toDouble() ?? 0.0,
            detectedLanguage: msg['detectedLanguage'] as String?,
            languageConfidence: (msg['languageConfidence'] as num?)?.toDouble(),
            recoveredChunks: msg['recoveredChunks'] as int? ?? 0,
          );
          if (!completer.isCompleted) completer.complete(metrics);
        } else if (type == 'error') {
          final err = msg['error'] as String? ?? 'Unknown native transcription error';
          if (!completer.isCompleted) completer.completeError(Exception(err));
        }
      });

      return await completer.future;
    } finally {
      cancelPoll.cancel();
      receivePort.close();
      worker?.kill(priority: Isolate.immediate);
    }
  }

  void unloadCachedModel() {
    NativeEngineFfi().unloadModel();
  }

  static void _whisperWorkerEntry(_IsolateTranscodeArgs args) {
    final ffi = NativeEngineFfi();

    try {
      if (!ffi.isAvailable) {
        args.sendPort.send({
          'type': 'error',
          'error': 'Native C++ engine (libai_sub_engine.so) is unavailable on this platform.',
        });
        return;
      }

      ffi.resetCancel();

      args.sendPort.send({
        'type': 'progress',
        'progress': 0.05,
        'step': 'Inspecting audio stream & planning VAD chunks...',
      });

      final audioInfo = ffi.inspectWav(args.audioPath);
      final totalAudioMs = audioInfo?.durationMs ?? WavUtils.getDurationMs(File(args.audioPath));
      if (totalAudioMs <= 0) {
        args.sendPort.send({
          'type': 'error',
          'error': 'Audio track has zero duration or invalid WAV header.',
        });
        return;
      }

      // Plan chunks using C++ streaming energy/ZCR VAD
      final chunks = ffi.planVadChunks(
        args.audioPath,
        targetChunkMs: args.targetChunkMs,
        overlapMs: 1500,
        silenceRmsThreshold: args.enableVad ? args.vadSilenceThreshold : 0.0,
      );

      if (chunks == null || chunks.isEmpty) {
        args.sendPort.send({
          'type': 'error',
          'error': 'Failed to segment audio track into processing windows.',
        });
        return;
      }

      args.sendPort.send({
        'type': 'progress',
        'progress': 0.12,
        'step': 'Loading Whisper model into native memory...',
        'totalChunks': chunks.length,
        'audioDurationMs': totalAudioMs,
      });

      final loadResult = ffi.loadModel(args.modelPath, availableRamBytes: args.availableRamBytes);
      if (loadResult.status == 2) {
        args.sendPort.send({
          'type': 'error',
          'error': 'Insufficient available RAM to safely load this Whisper model. Select a smaller quantized model (e.g. Tiny Q5_1 or Base Q5_1).',
        });
        return;
      }
      if (loadResult.status != 0) {
        args.sendPort.send({
          'type': 'error',
          'error': 'Native Whisper model initialization failed (code ${loadResult.status}).',
        });
        return;
      }

      final jobStopwatch = Stopwatch()..start();
      List<SubtitleCue> allCues = args.existingCues.map(SubtitleCue.fromMap).toList();
      String? detectedLanguage;
      double? languageConfidence;
      int recoveredChunks = 0;
      double emaChunkMs = 0.0;
      int totalAudioProcessedMs = 0;

      for (int i = args.startChunkIndex; i < chunks.length; i++) {
        final chunk = chunks[i];
        final completedCount = i - args.startChunkIndex;
        final remaining = chunks.length - i;
        final etaMs = (completedCount > 0 && emaChunkMs > 0) ? (emaChunkMs * remaining).round() : null;
        final rtfSoFar = totalAudioProcessedMs > 0
            ? jobStopwatch.elapsedMilliseconds / totalAudioProcessedMs
            : null;

        final startLabel = WavUtils.formatDuration(Duration(milliseconds: chunk.startMs));
        final endLabel = WavUtils.formatDuration(Duration(milliseconds: chunk.endMs));

        args.sendPort.send({
          'type': 'progress',
          'progress': (i / chunks.length).clamp(0.0, 1.0),
          'step': chunk.hasSpeech
              ? 'Transcribing chunk ${i + 1} of ${chunks.length} ($startLabel - $endLabel)...'
              : 'Skipping silent segment ${i + 1} of ${chunks.length} ($startLabel - $endLabel)...',
          'currentChunk': i + 1,
          'totalChunks': chunks.length,
          'elapsedMs': jobStopwatch.elapsedMilliseconds,
          'etaMs': etaMs,
          'audioDurationMs': totalAudioMs,
          'rtf': rtfSoFar,
        });

        if (args.enableVad && !chunk.hasSpeech) {
          continue;
        }

        final chunkWatch = Stopwatch()..start();
        var res = ffi.transcribeWindow(
          wavPath: args.audioPath,
          modelPath: args.modelPath,
          startMs: chunk.startMs,
          endMs: chunk.endMs,
          language: args.language,
          threads: args.threadCount,
          translateToEn: false,
          normalizeAudio: args.normalizeAudio,
          noiseReduction: args.noiseReduction,
          wordTimestamps: args.wordTimestamps,
          suppressHallucinations: args.suppressHallucinations,
        );
        chunkWatch.stop();

        var status = res['status'] as int? ?? 4;
        if (status == 3) {
          args.sendPort.send({'type': 'error', 'error': 'Transcription cancelled by user.'});
          return;
        }
        // Chunk failure recovery: retry once with safe fallback params if transient chunk failure
        if (status != 0 && status != 2) {
          final retryRes = ffi.transcribeWindow(
            wavPath: args.audioPath,
            modelPath: args.modelPath,
            startMs: chunk.startMs,
            endMs: chunk.endMs,
            language: args.language,
            threads: 2,
            translateToEn: false,
            normalizeAudio: false,
            noiseReduction: false,
            wordTimestamps: false,
            suppressHallucinations: args.suppressHallucinations,
          );
          final retryStatus = retryRes['status'] as int? ?? 4;
          if (retryStatus == 3) {
            args.sendPort.send({'type': 'error', 'error': 'Transcription cancelled by user.'});
            return;
          }
          if (retryStatus == 0) {
            res = retryRes;
            status = 0;
            recoveredChunks++;
          }
        }
        if (status == 2) {
          args.sendPort.send({
            'type': 'error',
            'error': res['error'] as String? ?? 'Whisper model failed to load (status $status)',
          });
          return;
        }
        if (status != 0) {
          // Skip faulty single chunk rather than discarding the rest of a long file
          continue;
        }

        final lang = res['detected_language'] as String?;
        if (lang != null && lang.isNotEmpty) {
          detectedLanguage ??= lang;
        }
        final langConf = (res['language_confidence'] as num?)?.toDouble();
        if (langConf != null && langConf > 0) {
          languageConfidence ??= langConf;
        }

        final chunkElapsedMs = chunkWatch.elapsedMilliseconds;
        emaChunkMs = emaChunkMs <= 0 ? chunkElapsedMs.toDouble() : (0.35 * chunkElapsedMs + 0.65 * emaChunkMs);
        totalAudioProcessedMs += (chunk.endMs - chunk.startMs);

        final rawSegments = (res['segments'] as List? ?? []).cast<Map<String, dynamic>>();
        final incomingCues = <SubtitleCue>[];
        for (final seg in rawSegments) {
          final text = (seg['text'] as String? ?? '').trim();
          if (text.isEmpty) continue;
          final sMs = (seg['start_ms'] as num).toInt().clamp(0, totalAudioMs);
          final eMs = (seg['end_ms'] as num).toInt().clamp(sMs + 250, totalAudioMs);
          incomingCues.add(SubtitleCue(
            projectId: args.projectId,
            cueIndex: 0,
            startMs: sMs,
            endMs: eMs,
            text: text,
          ));
        }

        if (incomingCues.isNotEmpty) {
          final prevLen = allCues.length;
          allCues = ChunkMerger.mergeSegments(
            accumulated: allCues,
            incoming: incomingCues,
            projectId: args.projectId,
          );
          final newlyAdded = allCues.length > prevLen ? allCues.sublist(prevLen) : <SubtitleCue>[];
          args.sendPort.send({
            'type': 'chunk_cues',
            'newCues': newlyAdded.map((c) => c.toMap()).toList(),
            'allCues': allCues.map((c) => c.toMap()).toList(),
          });
        }
      }

      jobStopwatch.stop();
      if (allCues.isEmpty) {
        args.sendPort.send({
          'type': 'error',
          'error': 'No speech detected in the selected audio.',
        });
        return;
      }

      final rtf = totalAudioMs > 0 ? jobStopwatch.elapsedMilliseconds / totalAudioMs : 0.0;
      args.sendPort.send({
        'type': 'done',
        'cues': allCues.map((c) => c.toMap()).toList(),
        'loadTimeMs': loadResult.loadMs,
        'processTimeMs': jobStopwatch.elapsedMilliseconds,
        'audioDurationMs': totalAudioMs,
        'rtf': rtf,
        'detectedLanguage': detectedLanguage,
        'languageConfidence': languageConfidence,
        'recoveredChunks': recoveredChunks,
      });
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Whisper worker exception: $e');
      }
      args.sendPort.send({'type': 'error', 'error': e.toString()});
    }
  }
}
