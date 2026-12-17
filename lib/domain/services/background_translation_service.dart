import 'dart:async';
import 'dart:isolate';
import 'package:flutter/foundation.dart';
import '../../native/translation/onnx_translation_engine.dart';
import '../entities/performance_profile.dart';
import '../entities/subtitle_cue.dart';
import 'translation_cache_glossary.dart';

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
  final Map<int, String> failedCueErrors;
  final int cacheHitCount;

  TranslationFinishedEvent({
    required this.cues,
    required this.successCount,
    required this.failedCount,
    this.failedCueErrors = const {},
    this.cacheHitCount = 0,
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
  final List<Map<String, dynamic>> glossaryRules;
  final bool contextAware;
  final List<int> cachedCueIndexes;

  const _WorkerParams({
    required this.sendPort,
    required this.rawCues,
    required this.sourceLang,
    required this.targetLang,
    required this.packLocalPath,
    required this.outputMode,
    this.retryCueIndexes,
    this.glossaryRules = const [],
    this.contextAware = true,
    this.cachedCueIndexes = const [],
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
    List<GlossaryRule> glossaryRules = const [],
    bool contextAware = true,
    Set<int> cachedCueIndexes = const {},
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
      glossaryRules: glossaryRules.map((g) => g.toMap()).toList(),
      contextAware: contextAware,
      cachedCueIndexes: cachedCueIndexes.toList(),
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
          final rawErrMap = (message['failedErrors'] as Map?) ?? const {};
          final errMap = <int, String>{
            for (final entry in rawErrMap.entries)
              int.tryParse(entry.key.toString()) ?? 0: entry.value.toString(),
          };
          if (!controller.isClosed) {
            controller.add(TranslationFinishedEvent(
              cues: listCues,
              successCount: message['success'] as int? ?? 0,
              failedCount: message['failed'] as int? ?? 0,
              failedCueErrors: errMap,
              cacheHitCount: message['cacheHits'] as int? ?? 0,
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
    int cacheHitCount = 0;
    final Map<int, String> failedErrors = {};
    final retrySet = params.retryCueIndexes?.toSet();
    final cachedSet = params.cachedCueIndexes.toSet();
    final rules = params.glossaryRules.map(GlossaryRule.fromMap).toList();
    String? previousIncompleteSource;

    for (int i = 0; i < totalCues; i++) {
      if (cancelRequested) break;

      final cueMap = params.rawCues[i];
      final cue = SubtitleCue.fromMap(cueMap);

      if (cachedSet.contains(cue.cueIndex)) {
        results.add(cueMap);
        cacheHitCount++;
        successCount++;
        final prevRaw = (cue.originalText ?? cue.text).trim();
        previousIncompleteSource =
            (prevRaw.isNotEmpty && !RegExp(r'[.?!।]$').hasMatch(prevRaw))
                ? prevRaw
                : null;
        continue;
      }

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
        final protectedTags = TranslationCacheGlossary.protectSubtitleTags(sourceText);
        final exactGlossary =
            TranslationCacheGlossary.matchExactGlossary(protectedTags.cleanText, rules);

        String translatedCore;
        if (exactGlossary != null) {
          translatedCore = exactGlossary;
        } else {
          final hint = params.contextAware ? previousIncompleteSource : null;
          final rawOut = await engine.translateText(
            text: protectedTags.cleanText,
            sourceLang: params.sourceLang,
            targetLang: params.targetLang,
            packLocalPath: params.packLocalPath,
            cueIndex: cue.cueIndex,
            previousContext: hint,
          );
          translatedCore = TranslationCacheGlossary.applyGlossaryAndPunctuationPostEdit(
            sourceText: protectedTags.cleanText,
            translatedText: rawOut,
            rules: rules,
          );
        }

        final translatedText =
            TranslationCacheGlossary.restoreSubtitleTags(translatedCore, protectedTags);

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
        previousIncompleteSource =
            !RegExp(r'[.?!।]$').hasMatch(sourceText) ? sourceText : null;
      } catch (err) {
        failedCount++;
        failedErrors[cue.cueIndex] = err.toString();
        results.add(cueMap);
        previousIncompleteSource = null;
        if (kDebugMode) {
          debugPrint('Worker translation error on cue #${cue.cueIndex}: $err');
        }
      }

      final elapsedMs = stopwatch.elapsedMilliseconds;
      int? etaMs;
      final done = successCount + failedCount;
      final inferredCount = (done - cacheHitCount).clamp(0, totalCues);
      if (inferredCount > 0 && elapsedMs > 0) {
        final avgMs = elapsedMs / inferredCount;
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
      'failedErrors': {
        for (final e in failedErrors.entries) e.key.toString(): e.value,
      },
      'cacheHits': cacheHitCount,
    });
  }
}
