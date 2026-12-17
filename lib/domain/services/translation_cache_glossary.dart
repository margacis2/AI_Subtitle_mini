import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../data/database/app_database.dart';

class GlossaryRule {
  final String id;
  final String sourceTerm;
  final String targetTerm;
  final String sourceLang;
  final String targetLang;
  final bool caseSensitive;

  const GlossaryRule({
    required this.id,
    required this.sourceTerm,
    required this.targetTerm,
    this.sourceLang = '*',
    this.targetLang = '*',
    this.caseSensitive = false,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'source_term': sourceTerm,
        'target_term': targetTerm,
        'source_lang': sourceLang,
        'target_lang': targetLang,
        'case_sensitive': caseSensitive ? 1 : 0,
      };

  factory GlossaryRule.fromMap(Map<String, dynamic> map) {
    return GlossaryRule(
      id: map['id'] as String? ?? '',
      sourceTerm: map['source_term'] as String? ?? '',
      targetTerm: map['target_term'] as String? ?? '',
      sourceLang: map['source_lang'] as String? ?? '*',
      targetLang: map['target_lang'] as String? ?? '*',
      caseSensitive:
          (map['case_sensitive'] as int? ?? 0) == 1 || map['case_sensitive'] == true,
    );
  }
}

class ProtectedSubtitleText {
  final String cleanText;
  final String leadingTags;
  final String trailingTags;

  const ProtectedSubtitleText({
    required this.cleanText,
    required this.leadingTags,
    required this.trailingTags,
  });
}

/// Deterministic helpers for Translation Memory caching, custom terminology
/// enforcement, inline tag preservation, and decoder n-gram loop prevention.
class TranslationCacheGlossary {
  TranslationCacheGlossary._();

  static final RegExp _leadingTagRe =
      RegExp(r'^((?:\{\\[^}]*\}|<\/?[a-zA-Z][^>]*>)\s*)+');
  static final RegExp _trailingTagRe =
      RegExp(r'(\s*(?:\{\\[^}]*\}|<\/?[a-zA-Z][^>]*>))+$');

  static String normalizeForCache(String text) {
    return text.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String buildGlossarySignature(List<GlossaryRule> rules) {
    if (rules.isEmpty) return 'none';
    final normalized = rules
        .map((r) =>
            '${r.sourceTerm.trim()}=>${r.targetTerm.trim()}:${r.caseSensitive ? 1 : 0}')
        .toList()
      ..sort();
    return sha256.convert(utf8.encode(normalized.join('|'))).toString().substring(0, 12);
  }

  static String buildCacheKey({
    required String sourceText,
    required String sourceLang,
    required String targetLang,
    required String modelId,
    String glossarySignature = 'none',
  }) {
    final norm = normalizeForCache(sourceText);
    final payload =
        '${sourceLang.toLowerCase()}|${targetLang.toLowerCase()}|${modelId.toLowerCase()}|$glossarySignature|$norm';
    return sha256.convert(utf8.encode(payload)).toString();
  }

  /// Strips leading/trailing SRT HTML tags (`<i>`, `<b>`) or ASS override blocks
  /// (`{\an8}`) before neural inference and restores them afterwards.
  static ProtectedSubtitleText protectSubtitleTags(String raw) {
    String working = raw;
    String leading = '';
    String trailing = '';

    final leadMatch = _leadingTagRe.firstMatch(working);
    if (leadMatch != null) {
      leading = leadMatch.group(0) ?? '';
      working = working.substring(leading.length);
    }

    final trailMatch = _trailingTagRe.firstMatch(working);
    if (trailMatch != null) {
      trailing = trailMatch.group(0) ?? '';
      working = working.substring(0, working.length - trailing.length);
    }

    return ProtectedSubtitleText(
      cleanText: working.trim(),
      leadingTags: leading,
      trailingTags: trailing,
    );
  }

  static String restoreSubtitleTags(
    String translated,
    ProtectedSubtitleText protected,
  ) {
    return '${protected.leadingTags}$translated${protected.trailingTags}'.trim();
  }

  /// Checks whether [sourceText] matches a glossary term verbatim.
  static String? matchExactGlossary(String sourceText, List<GlossaryRule> rules) {
    final trimmed = sourceText.trim();
    if (trimmed.isEmpty || rules.isEmpty) return null;
    for (final rule in rules) {
      if (rule.sourceTerm.trim().isEmpty || rule.targetTerm.trim().isEmpty) continue;
      final eq = rule.caseSensitive
          ? trimmed == rule.sourceTerm.trim()
          : trimmed.toLowerCase() == rule.sourceTerm.trim().toLowerCase();
      if (eq) return rule.targetTerm.trim();
    }
    return null;
  }

  /// Substitutes untranslated glossary terms left intact by the model and
  /// preserves terminal punctuation (`?` / `!`) when the target omits it.
  static String applyGlossaryAndPunctuationPostEdit({
    required String sourceText,
    required String translatedText,
    required List<GlossaryRule> rules,
  }) {
    var result = translatedText.trim();
    if (result.isEmpty) return result;

    // Sort longest sourceTerm first to avoid partial overlapping replacements.
    final sorted = [...rules]
      ..sort((a, b) => b.sourceTerm.length.compareTo(a.sourceTerm.length));

    for (final rule in sorted) {
      final srcTerm = rule.sourceTerm.trim();
      final tgtTerm = rule.targetTerm.trim();
      if (srcTerm.isEmpty || tgtTerm.isEmpty) continue;

      final pattern = RegExp(
        '(?<![\\p{L}\\p{N}_])${RegExp.escape(srcTerm)}(?![\\p{L}\\p{N}_])',
        caseSensitive: rule.caseSensitive,
        unicode: true,
      );
      if (pattern.hasMatch(result)) {
        result = result.replaceAll(pattern, tgtTerm);
      }
    }

    // Ensure key terminal punctuation ('?' or '!') is preserved if source used it
    // and model output ended without punctuation or with a bare period.
    final srcTrim = sourceText.trim();
    if (srcTrim.endsWith('?') && !result.endsWith('?')) {
      if (result.endsWith('.')) {
        result = '${result.substring(0, result.length - 1)}?';
      } else if (!result.endsWith('!') && !result.endsWith('।')) {
        result = '$result?';
      }
    } else if (srcTrim.endsWith('!') && !result.endsWith('!') && !result.endsWith('?')) {
      if (result.endsWith('.')) {
        result = '${result.substring(0, result.length - 1)}!';
      } else {
        result = '$result!';
      }
    }

    return result.trim();
  }

  /// Prevents seq2seq greedy decoding from repeating identical [ngramSize]-grams
  /// (common failure mode in ONNX quantized NLLB-200 when output loops endlessly).
  static bool wouldRepeatNgram(
    List<int> generatedIds,
    int candidateTokenId, {
    int ngramSize = 3,
  }) {
    if (ngramSize < 2 || generatedIds.length < ngramSize - 1) return false;
    final prefixLen = ngramSize - 1;
    final suffix = generatedIds.sublist(generatedIds.length - prefixLen);

    for (int i = 0; i <= generatedIds.length - ngramSize; i++) {
      bool prefixMatches = true;
      for (int k = 0; k < prefixLen; k++) {
        if (generatedIds[i + k] != suffix[k]) {
          prefixMatches = false;
          break;
        }
      }
      if (prefixMatches && generatedIds[i + prefixLen] == candidateTokenId) {
        return true;
      }
    }
    return false;
  }

  static Future<List<GlossaryRule>> loadRulesForPair(
    AppDatabase db, {
    required String sourceLang,
    required String targetLang,
  }) async {
    final rows = await db.getGlossaryTerms(
      sourceLang: sourceLang.toLowerCase(),
      targetLang: targetLang.toLowerCase(),
    );
    return rows.map(GlossaryRule.fromMap).toList();
  }
}
