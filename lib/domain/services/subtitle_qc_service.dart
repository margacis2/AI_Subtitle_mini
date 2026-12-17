import '../entities/subtitle_cue.dart';

enum CueIssueType {
  overlap('Overlaps next cue'),
  emptyText('Empty subtitle'),
  duplicateText('Duplicate text'),
  tooShort('Duration < 0.5s'),
  tooLong('Duration > 7.0s'),
  highCps('High CPS (> 20 chars/s)'),
  longLine('Line > 42 chars');

  final String label;
  const CueIssueType(this.label);
}

class CueQcIssue {
  final int cueArrayIndex;
  final int cueNumber;
  final CueIssueType type;
  final String detail;

  const CueQcIssue({
    required this.cueArrayIndex,
    required this.cueNumber,
    required this.type,
    required this.detail,
  });
}

class SubtitleQcReport {
  final List<CueQcIssue> issues;
  final Map<int, List<CueQcIssue>> issuesByCueIndex;
  final Map<int, double> cpsByCueIndex;

  const SubtitleQcReport({
    required this.issues,
    required this.issuesByCueIndex,
    required this.cpsByCueIndex,
  });

  int get overlapCount =>
      issues.where((i) => i.type == CueIssueType.overlap).length;
  int get emptyCount =>
      issues.where((i) => i.type == CueIssueType.emptyText).length;
  int get duplicateCount =>
      issues.where((i) => i.type == CueIssueType.duplicateText).length;
  int get highCpsCount =>
      issues.where((i) => i.type == CueIssueType.highCps).length;
  int get longLineCount =>
      issues.where((i) => i.type == CueIssueType.longLine).length;
  int get durationIssueCount => issues
      .where((i) => i.type == CueIssueType.tooShort || i.type == CueIssueType.tooLong)
      .length;
  bool get hasIssues => issues.isNotEmpty;
}

/// Validates subtitle timing, CPS readability, overlaps, empty/duplicate cues,
/// and provides deterministic automated timing correction helpers.
class SubtitleQcService {
  SubtitleQcService._();

  static const double warnCpsThreshold = 20.0;
  static const int maxCharsPerLine = 42;
  static const int minCueDurationMs = 500;
  static const int maxCueDurationMs = 7000;

  static double computeCps(SubtitleCue cue) {
    final durSec = ((cue.endMs - cue.startMs).clamp(100, 600000)) / 1000.0;
    final visibleChars = cue.text.replaceAll(RegExp(r'\s+'), ' ').trim().length;
    return visibleChars / durSec;
  }

  static SubtitleQcReport analyze(List<SubtitleCue> cues) {
    final issues = <CueQcIssue>[];
    final byCue = <int, List<CueQcIssue>>{};
    final cpsMap = <int, double>{};

    void addIssue(int i, int cueNum, CueIssueType type, String detail) {
      final item = CueQcIssue(
        cueArrayIndex: i,
        cueNumber: cueNum,
        type: type,
        detail: detail,
      );
      issues.add(item);
      byCue.putIfAbsent(i, () => []).add(item);
    }

    String? prevNormText;

    for (int i = 0; i < cues.length; i++) {
      final cue = cues[i];
      final num = cue.cueIndex > 0 ? cue.cueIndex : (i + 1);
      final durMs = cue.endMs - cue.startMs;
      final cps = computeCps(cue);
      cpsMap[i] = cps;

      final trimmed = cue.text.trim();
      if (trimmed.isEmpty) {
        addIssue(i, num, CueIssueType.emptyText, 'Cue #$num has empty text');
      } else {
        final norm = trimmed.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
        if (prevNormText != null && norm == prevNormText) {
          addIssue(i, num, CueIssueType.duplicateText, 'Cue #$num duplicates previous cue');
        }
        prevNormText = norm;

        if (cps > warnCpsThreshold) {
          addIssue(
            i,
            num,
            CueIssueType.highCps,
            '${cps.toStringAsFixed(1)} chars/sec (> ${warnCpsThreshold.toInt()})',
          );
        }

        final lines = trimmed.split('\n');
        for (final line in lines) {
          if (line.trim().length > maxCharsPerLine) {
            addIssue(
              i,
              num,
              CueIssueType.longLine,
              'Line has ${line.trim().length} chars (> $maxCharsPerLine)',
            );
            break;
          }
        }
      }

      if (durMs < minCueDurationMs) {
        addIssue(i, num, CueIssueType.tooShort, 'Duration ${(durMs / 1000).toStringAsFixed(2)}s < 0.5s');
      } else if (durMs > maxCueDurationMs) {
        addIssue(i, num, CueIssueType.tooLong, 'Duration ${(durMs / 1000).toStringAsFixed(2)}s > 7.0s');
      }

      if (i + 1 < cues.length && cue.endMs > cues[i + 1].startMs) {
        addIssue(
          i,
          num,
          CueIssueType.overlap,
          'Overlaps cue #${cues[i + 1].cueIndex} by ${cue.endMs - cues[i + 1].startMs} ms',
        );
      }
    }

    return SubtitleQcReport(
      issues: issues,
      issuesByCueIndex: byCue,
      cpsByCueIndex: cpsMap,
    );
  }

  /// Resolves overlapping cue boundaries and enforces positive durations while
  /// keeping cue chronological order intact.
  static List<SubtitleCue> fixOverlapsAndTiming(
    List<SubtitleCue> cues, {
    int minGapMs = 40,
    int minDurationMs = 700,
    bool removeEmpty = true,
  }) {
    final filtered = cues
        .where((c) => !removeEmpty || c.text.trim().isNotEmpty)
        .map((c) => c.copyWith())
        .toList();
    if (filtered.isEmpty) return [];

    filtered.sort((a, b) => a.startMs.compareTo(b.startMs));

    for (int i = 0; i < filtered.length; i++) {
      var start = filtered[i].startMs < 0 ? 0 : filtered[i].startMs;
      var end = filtered[i].endMs;

      if (i > 0) {
        final prevEnd = filtered[i - 1].endMs;
        if (start < prevEnd + minGapMs) {
          // Prefer tightening previous cue if it remains above minDurationMs
          final prevStart = filtered[i - 1].startMs;
          final candidatePrevEnd = start - minGapMs;
          if (candidatePrevEnd - prevStart >= minDurationMs) {
            filtered[i - 1] = filtered[i - 1].copyWith(endMs: candidatePrevEnd);
          } else {
            start = prevEnd + minGapMs;
          }
        }
      }

      if (end - start < minDurationMs) {
        end = start + minDurationMs;
      }
      if (i + 1 < filtered.length && end > filtered[i + 1].startMs - minGapMs) {
        final capped = filtered[i + 1].startMs - minGapMs;
        if (capped - start >= 400) {
          end = capped;
        }
      }

      filtered[i] = filtered[i].copyWith(
        cueIndex: i + 1,
        startMs: start,
        endMs: end,
      );
    }

    return filtered;
  }
}
