import 'package:dio/dio.dart';

import '../entities/performance_profile.dart';
import '../entities/subtitle_cue.dart';

/// Free, zero-API-key online subtitle translation service.
/// Uses Google Translate GTX endpoint with MyMemory public fallback.
class FreeOnlineTranslationService {
  static final FreeOnlineTranslationService _instance =
      FreeOnlineTranslationService._internal();
  factory FreeOnlineTranslationService() => _instance;
  FreeOnlineTranslationService._internal();

  Future<List<SubtitleCue>> translateCues({
    required List<SubtitleCue> cues,
    required String sourceLang,
    required String targetLang,
    SubtitleOutputMode outputMode = SubtitleOutputMode.translatedOnly,
    void Function(double progress, String status)? onProgress,
    bool Function()? isCancelled,
    Dio? dioOverride,
  }) async {
    if (cues.isEmpty) return [];
    if (sourceLang == targetLang) return cues;

    final dio = dioOverride ??
        Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 10),
            receiveTimeout: const Duration(seconds: 15),
          ),
        );

    final out = <SubtitleCue>[];
    final sl = (sourceLang.isEmpty || sourceLang == 'auto') ? 'auto' : sourceLang;

    try {
      for (int i = 0; i < cues.length; i++) {
        if (isCancelled?.call() == true) {
          throw Exception('Translation cancelled by user.');
        }

        final cue = cues[i];
        final orig = cue.originalText ?? cue.text;
        final translated = await _translateSingle(dio, orig, sl, targetLang);
        final display = outputMode == SubtitleOutputMode.bilingual
            ? '$orig\n$translated'
            : translated;

        out.add(cue.copyWith(text: display, originalText: orig));
        onProgress?.call(
          (i + 1) / cues.length,
          'Translated ${i + 1} / ${cues.length} cues online...',
        );
      }
      return out;
    } finally {
      if (dioOverride == null) {
        dio.close();
      }
    }
  }

  Future<String> _translateSingle(
    Dio dio,
    String text,
    String sl,
    String tl,
  ) async {
    if (text.trim().isEmpty) return text;

    // 1. Primary: translate.googleapis.com GTX endpoint
    try {
      final resp = await dio.get<dynamic>(
        'https://translate.googleapis.com/translate_a/single',
        queryParameters: {
          'client': 'gtx',
          'sl': sl,
          'tl': tl,
          'dt': 't',
          'q': text,
        },
      );
      final data = resp.data;
      if (data is List && data.isNotEmpty && data[0] is List) {
        final buf = StringBuffer();
        for (final seg in data[0] as List) {
          if (seg is List && seg.isNotEmpty && seg[0] != null) {
            buf.write(seg[0].toString());
          }
        }
        final result = buf.toString().trim();
        if (result.isNotEmpty) return result;
      }
    } catch (_) {}

    // 2. Fallback: MyMemory free public API (requires explicit source lang; default to 'en' if 'auto')
    try {
      final mmSource = sl == 'auto' ? 'en' : sl;
      final resp = await dio.get<Map<String, dynamic>>(
        'https://api.mymemory.translated.net/get',
        queryParameters: {
          'q': text,
          'langpair': '$mmSource|$tl',
        },
      );
      final translated = resp.data?['responseData']?['translatedText']?.toString().trim();
      if (translated != null && translated.isNotEmpty) {
        return translated;
      }
    } catch (_) {}

    throw Exception(
      'Free online translation failed for "$sl -> $tl". Check internet connection or configure a Cloud/Server backend.',
    );
  }
}
