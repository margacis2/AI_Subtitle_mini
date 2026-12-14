import '../../native/translation/onnx_translation_engine.dart';
import '../entities/performance_profile.dart';
import '../entities/subtitle_cue.dart';

class CueTranslationFailure {
  final int cueIndex;
  final String originalText;
  final String error;

  const CueTranslationFailure({
    required this.cueIndex,
    required this.originalText,
    required this.error,
  });
}

class OfflineTranslationEngine {
  final OnnxTranslationEngine _onnx = OnnxTranslationEngine();
  final List<CueTranslationFailure> lastFailures = [];

  Future<List<SubtitleCue>> translateCues({
    required List<SubtitleCue> cues,
    required String sourceLang,
    required String targetLang,
    String? packLocalPath,
    SubtitleOutputMode outputMode = SubtitleOutputMode.translatedOnly,
    required void Function(double progress, String status) onProgress,
    bool Function()? isCancelled,
  }) async {
    final List<SubtitleCue> translatedList = [];
    lastFailures.clear();
    final total = cues.length;

    for (int i = 0; i < total; i++) {
      if (isCancelled?.call() == true) {
        throw Exception('Translation cancelled by user.');
      }
      final cue = cues[i];
      final sourceText = cue.originalText ?? cue.text;
      try {
        final translatedText = await _onnx.translateText(
          text: sourceText,
          sourceLang: sourceLang,
          targetLang: targetLang,
          packLocalPath: packLocalPath,
          cueIndex: cue.cueIndex,
        );

        final finalDisplay = outputMode == SubtitleOutputMode.bilingual
            ? '$sourceText\n$translatedText'
            : translatedText;

        translatedList.add(cue.copyWith(
          text: finalDisplay,
          originalText: sourceText,
        ));
      } catch (e) {
        // Cue-level fault recovery: preserve original cue and continue job
        lastFailures.add(CueTranslationFailure(
          cueIndex: cue.cueIndex,
          originalText: sourceText,
          error: e.toString(),
        ));
        translatedList.add(cue.copyWith(
          text: sourceText,
          originalText: sourceText,
        ));
      }

      final failSuffix = lastFailures.isNotEmpty ? ' (${lastFailures.length} skipped)' : '';
      onProgress((i + 1) / total, 'Translating cue ${i + 1} of $total$failSuffix...');
    }

    return translatedList;
  }
}
