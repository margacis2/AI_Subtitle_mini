import '../entities/subtitle_cue.dart';

/// Merges transcribed segments from overlapping audio chunks without dropping
/// or duplicating boundary words and guarantees monotonic cue timestamps.
class ChunkMerger {
  ChunkMerger._();

  static List<SubtitleCue> mergeSegments({
    required List<SubtitleCue> accumulated,
    required List<SubtitleCue> incoming,
    required String projectId,
    int overlapToleranceMs = 1800,
  }) {
    if (incoming.isEmpty) return List<SubtitleCue>.from(accumulated);
    final merged = List<SubtitleCue>.from(accumulated);

    for (final rawCue in incoming) {
      final cleanText = rawCue.text.trim();
      if (cleanText.isEmpty) continue;

      if (merged.isEmpty) {
        merged.add(rawCue.copyWith(projectId: projectId, cueIndex: 1));
        continue;
      }

      final prev = merged.last;

      // Exact or near-duplicate segment inside overlap window
      final overlapsWindow = rawCue.startMs <= prev.endMs + overlapToleranceMs;
      if (overlapsWindow) {
        final dedupedText = _deduplicateBoundaryOverlap(prev.text, cleanText);
        if (dedupedText.isEmpty) {
          // Entire incoming cue was already covered at the tail of previous chunk
          if (rawCue.endMs > prev.endMs && _normalizeWords(prev.text) == _normalizeWords(cleanText)) {
            merged[merged.length - 1] = prev.copyWith(endMs: rawCue.endMs);
          }
          continue;
        }

        final safeStart = rawCue.startMs < prev.endMs ? prev.endMs : rawCue.startMs;
        final safeEnd = rawCue.endMs <= safeStart ? safeStart + 400 : rawCue.endMs;
        merged.add(rawCue.copyWith(
          projectId: projectId,
          cueIndex: merged.length + 1,
          startMs: safeStart,
          endMs: safeEnd,
          text: dedupedText,
        ));
      } else {
        final safeEnd = rawCue.endMs <= rawCue.startMs ? rawCue.startMs + 400 : rawCue.endMs;
        merged.add(rawCue.copyWith(
          projectId: projectId,
          cueIndex: merged.length + 1,
          endMs: safeEnd,
          text: cleanText,
        ));
      }
    }

    return merged;
  }

  static String _deduplicateBoundaryOverlap(String prevText, String nextText) {
    final prevWords = _tokenizeWords(prevText);
    final nextWords = _tokenizeWords(nextText);
    if (prevWords.isEmpty || nextWords.isEmpty) return nextText;

    final maxOverlap = prevWords.length < nextWords.length ? prevWords.length : nextWords.length;
    final checkCap = maxOverlap.clamp(0, 12);

    int matchedWords = 0;
    for (int k = checkCap; k >= 1; k--) {
      bool allMatch = true;
      for (int i = 0; i < k; i++) {
        final pw = _normalizeWord(prevWords[prevWords.length - k + i]);
        final nw = _normalizeWord(nextWords[i]);
        if (pw != nw) {
          allMatch = false;
          break;
        }
      }
      if (allMatch) {
        matchedWords = k;
        break;
      }
    }

    if (matchedWords == 0) return nextText;
    if (matchedWords >= nextWords.length) return '';
    return nextWords.sublist(matchedWords).join(' ').trim();
  }

  static List<String> _tokenizeWords(String text) {
    return text.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  }

  static String _normalizeWord(String w) {
    return w.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
  }

  static String _normalizeWords(String text) {
    return _tokenizeWords(text).map(_normalizeWord).where((w) => w.isNotEmpty).join(' ');
  }
}
