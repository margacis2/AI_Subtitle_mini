import 'dart:async';
import 'dart:isolate';
import 'package:flutter/foundation.dart';
import '../../native/translation/onnx_translation_engine.dart';
import '../entities/performance_profile.dart';
import '../entities/subtitle_cue.dart';

sealed class TranslationEvent {}

class TranslationProgressEvent extends TranslationEvent {
  final int completedCues;
  final int totalCues;
  final int failedCues;
  final SubtitleCue? lastTranslatedCue;
  final Duration elapsed;
  final Duration? estimatedRemaining;

  TranslationProgressEvent({
    required this.completedCues,
    required this.totalCues,
    required this.failedCues,
    this.lastTranslatedCue,
    required this.elapsed,
    this.estimatedRemaining,
  });
}

class TranslationFinishedEvent extends TranslationEvent {
  final List<SubtitleCue> cues;
  final int successCount;
  final int failedCount;

  TranslationFinishedEvent({
    required this.cues,
    required this.successCount,
    required this.failedCount,
  });
}

class TranslationErrorEvent extends TranslationEvent {
  final String error;
  TranslationErrorEvent(this.error);
}

class _WorkerParams {
  final SendPort sendPort;
  final List<Map<String, dynamic>> rawCues;
  final String sourceLang;
  final String targetLang;
  final String packLocalPath;
  final SubtitleOutputMode outputMode;
  final List<int>? retryCueIndexes;

  const _WorkerParams({
    required this.sendPort,
    required this.rawCues,
    required this.sourceLang,
    required this.targetLang,
    required this.packLocalPath,
    required this.outputMode,
    this.retryCueIndexes,
  });
}

class BackgroundTranslationHandle {
  final Stream<TranslationEvent> stream;
  final VoidCallback cancel;

  const BackgroundTranslationHandle({
    required this.stream,
    required this.cancel,
  });
}

class BackgroundTranslationService {
  static BackgroundTranslationHandle translateCues({
    required List<SubtitleCue> cues,
    required String sourceLang,
    required String targetLang,
    required String packLocalPath,
    SubtitleOutputMode outputMode = SubtitleOutputMode.translatedOnly,
    List<int>? retryCueIndexes,
  }) {
    final controller = StreamController<TranslationEvent>.broadcast();
    final receivePort = ReceivePort();
    Isolate? isolate;
    SendPort? controlPort;
    bool isCancelled = false;

    void cancel() {
      if (isCancelled) return;
      isCancelled = true;
      try {
        controlPort?.send('cancel');
        isolate?.kill(priority: Isolate.immediate);
      } catch (_) {}
      receivePort.close();
      if (!controller.isClosed) controller.close();
    }

    final params = _WorkerParams(
      sendPort: receivePort.sendPort,
      rawCues: cues.map((c) => c.toMap()).toList(),
      sourceLang: sourceLang,
      targetLang: targetLang,
      packLocalPath: packLocalPath,
      outputMode: outputMode,
      retryCueIndexes: retryCueIndexes,
    );

    Isolate.spawn<_WorkerParams>(_workerEntryPoint, params).then((spawned) {
      isolate = spawned;
    }).catchError((err) {
      if (!controller.isClosed) {
        controller.add(TranslationErrorEvent('Failed to spawn translation worker: $err'));
        controller.close();
      }
      receivePort.close();
    });

    receivePort.listen((message) {
      if (message is SendPort) {
        controlPort = message;
      } else if (message is Map<String, dynamic>) {
        final type = message['type'] as String?;
        if (type == 'progress') {
          final cueMap = message['lastCue'] as Map<String, dynamic>?;
          final cue = cueMap != null ? SubtitleCue.fromMap(cueMap) : null;
          final elapsedMs = message['elapsedMs'] as int? ?? 0;
          final etaMs = message['etaMs'] as int?;
          if (!controller.isClosed) {
            controller.add(TranslationProgressEvent(
              completedCues: message['completed'] as int? ?? 0,
              totalCues: message['total'] as int? ?? 0,
              failedCues: message['failed'] as int? ?? 0,
              lastTranslatedCue: cue,
              elapsed: Duration(milliseconds: elapsedMs),
              estimatedRemaining: etaMs != null ? Duration(milliseconds: etaMs) : null,
            ));
          }
        } else if (type == 'finished') {
          final listMaps = message['cues'] as List<dynamic>? ?? [];
          final listCues = listMaps.map((m) => SubtitleCue.fromMap(m as Map<String, dynamic>)).toList();
          if (!controller.isClosed) {
            controller.add(TranslationFinishedEvent(
              cues: listCues,
              successCount: message['success'] as int? ?? 0,
              failedCount: message['failed'] as int? ?? 0,
            ));
            controller.close();
          }
          receivePort.close();
        } else if (type == 'error') {
          if (!controller.isClosed) {
            controller.add(TranslationErrorEvent(message['error'] as String? ?? 'Unknown worker error'));
            controller.close();
          }
          receivePort.close();
        }
      }
    }, onDone: () {
      if (!controller.isClosed) controller.close();
    });

    return BackgroundTranslationHandle(
      stream: controller.stream,
      cancel: cancel,
    );
  }

  static Future<void> _workerEntryPoint(_WorkerParams params) async {
    final controlPort = ReceivePort();
    params.sendPort.send(controlPort.sendPort);

    bool cancelRequested = false;
    controlPort.listen((msg) {
      if (msg == 'cancel') cancelRequested = true;
    });

    final engine = OnnxTranslationEngine();
    try {
      await engine.loadPack(params.packLocalPath);
    } catch (e) {
      params.sendPort.send({'type': 'error', 'error': e.toString()});
      return;
    }

    final totalCues = params.rawCues.length;
    final stopwatch = Stopwatch()..start();
    final List<Map<String, dynamic>> results = [];
    int successCount = 0;
    int failedCount = 0;
    final retrySet = params.retryCueIndexes?.toSet();

    for (int i = 0; i < totalCues; i++) {
      if (cancelRequested) break;

      final cueMap = params.rawCues[i];
      final cue = SubtitleCue.fromMap(cueMap);

      if (retrySet != null && !retrySet.contains(cue.cueIndex)) {
        results.add(cueMap);
        continue;
      }

      final sourceText = (cue.originalText ?? cue.text).trim();
      if (sourceText.isEmpty) {
        results.add(cueMap);
        continue;
      }

      Map<String, dynamic>? updatedCueMap;
      try {
        final translatedText = await engine.translateText(
          text: sourceText,
          sourceLang: params.sourceLang,
          targetLang: params.targetLang,
          packLocalPath: params.packLocalPath,
          cueIndex: cue.cueIndex,
        );

        final displayText = params.outputMode == SubtitleOutputMode.bilingual
            ? '$sourceText\n$translatedText'
            : translatedText;

        final updatedCue = cue.copyWith(
          text: displayText,
          originalText: sourceText,
        );
        updatedCueMap = updatedCue.toMap();
        results.add(updatedCueMap);
        successCount++;
      } catch (err) {
        failedCount++;
        results.add(cueMap);
        if (kDebugMode) {
          debugPrint('Worker translation error on cue #${cue.cueIndex}: $err');
        }
      }

      final elapsedMs = stopwatch.elapsedMilliseconds;
      int? etaMs;
      final done = successCount + failedCount;
      if (done > 0) {
        final avgMs = elapsedMs / done;
        etaMs = (avgMs * (totalCues - done)).round();
      }

      params.sendPort.send({
        'type': 'progress',
        'completed': done,
        'total': totalCues,
        'failed': failedCount,
        'lastCue': updatedCueMap,
        'elapsedMs': elapsedMs,
        'etaMs': etaMs,
      });
    }

    stopwatch.stop();
    engine.dispose();

    params.sendPort.send({
      'type': 'finished',
      'cues': results,
      'success': successCount,
      'failed': failedCount,
    });
  }
}
