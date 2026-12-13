import '../../native/translation/onnx_translation_engine.dart';
import '../entities/performance_profile.dart';
import '../entities/subtitle_cue.dart';

class OfflineTranslationEngine {
  final OnnxTranslationEngine _onnx = OnnxTranslationEngine();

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
    final total = cues.length;

    for (int i = 0; i < total; i++) {
      if (isCancelled?.call() == true) {
        throw Exception('Translation cancelled by user.');
      }
      final cue = cues[i];
      final sourceText = cue.originalText ?? cue.text;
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

      onProgress((i + 1) / total, 'Translating cue ${i + 1} of $total...');
    }

    return translatedList;
  }
}
