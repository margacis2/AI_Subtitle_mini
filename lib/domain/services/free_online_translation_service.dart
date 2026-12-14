import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../entities/performance_profile.dart';
import '../entities/subtitle_cue.dart';

enum OnlineTranslationProvider {
  autoFree('Auto Free (GTX + MyMemory)'),
  myMemory('MyMemory Free Public API'),
  libreTranslate('LibreTranslate (Custom / Public URL)');

  final String displayName;
  const OnlineTranslationProvider(this.displayName);
}

/// Free, zero-API-key online subtitle translation service.
/// Supports Google Translate GTX, MyMemory public API, and configurable LibreTranslate.
/// Sends ONLY subtitle dialogue text (never audio/video) and preserves annotations.
class FreeOnlineTranslationService {
  static final FreeOnlineTranslationService _instance =
      FreeOnlineTranslationService._internal();
  factory FreeOnlineTranslationService() => _instance;
  FreeOnlineTranslationService._internal();

  static const String _privacyNoticeKey = 'online_translation_privacy_accepted_v1';
  static final RegExp _annotationPattern = RegExp(
    r'(\([^)\n]{1,40}\)|\[[^\]\n]{1,40}\]|♪[^♪\n]*♪|♪)',
  );

  Future<bool> hasAcceptedPrivacyNotice() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_privacyNoticeKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> markPrivacyNoticeAccepted() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_privacyNoticeKey, true);
    } catch (_) {}
  }

  Future<List<SubtitleCue>> translateCues({
    required List<SubtitleCue> cues,
    required String sourceLang,
    required String targetLang,
    OnlineTranslationProvider provider = OnlineTranslationProvider.autoFree,
    String? libreTranslateUrl,
    bool preserveAnnotations = true,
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
        final translated = await _translateWithAnnotations(
          dio: dio,
          text: orig,
          sl: sl,
          tl: targetLang,
          provider: provider,
          libreTranslateUrl: libreTranslateUrl,
          preserveAnnotations: preserveAnnotations,
        );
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

  Future<String> _translateWithAnnotations({
    required Dio dio,
    required String text,
    required String sl,
    required String tl,
    required OnlineTranslationProvider provider,
    String? libreTranslateUrl,
    required bool preserveAnnotations,
  }) async {
    if (text.trim().isEmpty) return text;

    if (!preserveAnnotations) {
      return _translateSingleWithRetry(dio, text, sl, tl, provider, libreTranslateUrl);
    }

    final annotations = <String>[];
    final dialogue = text.replaceAllMapped(_annotationPattern, (m) {
      annotations.add(m.group(0)!);
      return '';
    }).replaceAll(RegExp(r'\s+'), ' ').trim();

    if (dialogue.isEmpty) {
      return text; // Pure annotation cue e.g. "(music)"
    }

    final translatedDialogue = await _translateSingleWithRetry(
      dio,
      dialogue,
      sl,
      tl,
      provider,
      libreTranslateUrl,
    );
    if (annotations.isEmpty) return translatedDialogue;
    return '$translatedDialogue ${annotations.join(' ')}'.trim();
  }

  Future<String> _translateSingleWithRetry(
    Dio dio,
    String text,
    String sl,
    String tl,
    OnlineTranslationProvider provider,
    String? libreTranslateUrl,
  ) async {
    for (int attempt = 0; attempt < 2; attempt++) {
      try {
        return await _translateSingle(dio, text, sl, tl, provider, libreTranslateUrl);
      } on DioException catch (e) {
        if (e.response?.statusCode == 429 && attempt == 0) {
          await Future.delayed(const Duration(seconds: 2));
          continue;
        }
        rethrow;
      }
    }
    return _translateSingle(dio, text, sl, tl, provider, libreTranslateUrl);
  }

  Future<String> _translateSingle(
    Dio dio,
    String text,
    String sl,
    String tl,
    OnlineTranslationProvider provider,
    String? libreTranslateUrl,
  ) async {
    if (provider == OnlineTranslationProvider.libreTranslate &&
        libreTranslateUrl != null &&
        libreTranslateUrl.trim().isNotEmpty) {
      final base = libreTranslateUrl.trim().replaceAll(RegExp(r'/+$'), '');
      final resp = await dio.post<Map<String, dynamic>>(
        '$base/translate',
        data: {
          'q': text,
          'source': sl == 'auto' ? 'auto' : sl,
          'target': tl,
          'format': 'text',
        },
      );
      final res = resp.data?['translatedText']?.toString().trim();
      if (res != null && res.isNotEmpty) return res;
    }

    if (provider == OnlineTranslationProvider.autoFree) {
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
    }

    // MyMemory public API fallback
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
      'Free online translation failed for "$sl -> $tl". Check internet connection or configure LibreTranslate/Cloud.',
    );
  }
}
