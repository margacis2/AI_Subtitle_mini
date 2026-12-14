import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/database/app_database.dart';
import '../entities/translation_pack_info.dart';
import 'translation_pack_manager.dart';

class LanguageEntry {
  final String code;
  final String name;
  final String nativeName;
  final String? nllbCode;

  const LanguageEntry({
    required this.code,
    required this.name,
    required this.nativeName,
    this.nllbCode,
  });

  bool matchesQuery(String query) {
    if (query.isEmpty) return true;
    final q = query.toLowerCase().trim();
    return code.toLowerCase().contains(q) ||
        name.toLowerCase().contains(q) ||
        nativeName.toLowerCase().contains(q);
  }
}

enum TranslationSupportStatus {
  localInstalled,
  localDownloadable,
  cloudAvailable,
  unsupported,
}

class TranslationPairResolution {
  final String sourceCode;
  final String targetCode;
  final TranslationSupportStatus status;
  final TranslationPackInfo? matchingPack;
  final String explanation;

  const TranslationPairResolution({
    required this.sourceCode,
    required this.targetCode,
    required this.status,
    this.matchingPack,
    required this.explanation,
  });

  bool get isImmediatelyRunnable =>
      status == TranslationSupportStatus.localInstalled ||
      status == TranslationSupportStatus.cloudAvailable;
}

class LanguageCatalogueService {
  static final LanguageCatalogueService _instance = LanguageCatalogueService._internal();
  factory LanguageCatalogueService() => _instance;
  LanguageCatalogueService._internal();

  static const String _recentSourceKey = 'recent_source_languages_v2';
  static const String _recentTargetKey = 'recent_target_languages_v2';
  static const String _cacheId = 'nllb_200_catalogue';

  static const LanguageEntry autoDetect = LanguageEntry(
    code: 'auto',
    name: 'Auto Detect',
    nativeName: 'Automatic Language Detection',
  );

  /// Full 99-language Whisper speech recognition catalogue with native names
  /// and Flores-200/NLLB-200 codes where mapped.
  static const List<LanguageEntry> whisperLanguages = [
    LanguageEntry(code: 'en', name: 'English', nativeName: 'English', nllbCode: 'eng_Latn'),
    LanguageEntry(code: 'zh', name: 'Chinese', nativeName: '中文', nllbCode: 'zho_Hans'),
    LanguageEntry(code: 'de', name: 'German', nativeName: 'Deutsch', nllbCode: 'deu_Latn'),
    LanguageEntry(code: 'es', name: 'Spanish', nativeName: 'Español', nllbCode: 'spa_Latn'),
    LanguageEntry(code: 'ru', name: 'Russian', nativeName: 'Русский', nllbCode: 'rus_Cyrl'),
    LanguageEntry(code: 'ko', name: 'Korean', nativeName: '한국어', nllbCode: 'kor_Hang'),
    LanguageEntry(code: 'fr', name: 'French', nativeName: 'Français', nllbCode: 'fra_Latn'),
    LanguageEntry(code: 'ja', name: 'Japanese', nativeName: '日本語', nllbCode: 'jpn_Jpan'),
    LanguageEntry(code: 'pt', name: 'Portuguese', nativeName: 'Português', nllbCode: 'por_Latn'),
    LanguageEntry(code: 'tr', name: 'Turkish', nativeName: 'Türkçe', nllbCode: 'tur_Latn'),
    LanguageEntry(code: 'pl', name: 'Polish', nativeName: 'Polski', nllbCode: 'pol_Latn'),
    LanguageEntry(code: 'ca', name: 'Catalan', nativeName: 'Català', nllbCode: 'cat_Latn'),
    LanguageEntry(code: 'nl', name: 'Dutch', nativeName: 'Nederlands', nllbCode: 'nld_Latn'),
    LanguageEntry(code: 'ar', name: 'Arabic', nativeName: 'العربية', nllbCode: 'arb_Arab'),
    LanguageEntry(code: 'sv', name: 'Swedish', nativeName: 'Svenska', nllbCode: 'swe_Latn'),
    LanguageEntry(code: 'it', name: 'Italian', nativeName: 'Italiano', nllbCode: 'ita_Latn'),
    LanguageEntry(code: 'id', name: 'Indonesian', nativeName: 'Bahasa Indonesia', nllbCode: 'ind_Latn'),
    LanguageEntry(code: 'hi', name: 'Hindi', nativeName: 'हिन्दी', nllbCode: 'hin_Deva'),
    LanguageEntry(code: 'fi', name: 'Finnish', nativeName: 'Suomi', nllbCode: 'fin_Latn'),
    LanguageEntry(code: 'vi', name: 'Vietnamese', nativeName: 'Tiếng Việt', nllbCode: 'vie_Latn'),
    LanguageEntry(code: 'he', name: 'Hebrew', nativeName: 'עברית', nllbCode: 'heb_Hebr'),
    LanguageEntry(code: 'uk', name: 'Ukrainian', nativeName: 'Українська', nllbCode: 'ukr_Cyrl'),
    LanguageEntry(code: 'el', name: 'Greek', nativeName: 'Ελληνικά', nllbCode: 'ell_Grek'),
    LanguageEntry(code: 'ms', name: 'Malay', nativeName: 'Bahasa Melayu', nllbCode: 'zsm_Latn'),
    LanguageEntry(code: 'cs', name: 'Czech', nativeName: 'Čeština', nllbCode: 'ces_Latn'),
    LanguageEntry(code: 'ro', name: 'Romanian', nativeName: 'Română', nllbCode: 'ron_Latn'),
    LanguageEntry(code: 'da', name: 'Danish', nativeName: 'Dansk', nllbCode: 'dan_Latn'),
    LanguageEntry(code: 'hu', name: 'Hungarian', nativeName: 'Magyar', nllbCode: 'hun_Latn'),
    LanguageEntry(code: 'ta', name: 'Tamil', nativeName: 'தமிழ்', nllbCode: 'tam_Taml'),
    LanguageEntry(code: 'no', name: 'Norwegian', nativeName: 'Norsk', nllbCode: 'nob_Latn'),
    LanguageEntry(code: 'th', name: 'Thai', nativeName: 'ไทย', nllbCode: 'tha_Thai'),
    LanguageEntry(code: 'ur', name: 'Urdu', nativeName: 'اردو', nllbCode: 'urd_Arab'),
    LanguageEntry(code: 'hr', name: 'Croatian', nativeName: 'Hrvatski', nllbCode: 'hrv_Latn'),
    LanguageEntry(code: 'bg', name: 'Bulgarian', nativeName: 'Български', nllbCode: 'bul_Cyrl'),
    LanguageEntry(code: 'lt', name: 'Lithuanian', nativeName: 'Lietuvių', nllbCode: 'lit_Latn'),
    LanguageEntry(code: 'la', name: 'Latin', nativeName: 'Latina'),
    LanguageEntry(code: 'mi', name: 'Maori', nativeName: 'Māori', nllbCode: 'mri_Latn'),
    LanguageEntry(code: 'ml', name: 'Malayalam', nativeName: 'മലയാളം', nllbCode: 'mal_Mlym'),
    LanguageEntry(code: 'cy', name: 'Welsh', nativeName: 'Cymraeg', nllbCode: 'cym_Latn'),
    LanguageEntry(code: 'sk', name: 'Slovak', nativeName: 'Slovenčina', nllbCode: 'slk_Latn'),
    LanguageEntry(code: 'te', name: 'Telugu', nativeName: 'తెలుగు', nllbCode: 'tel_Telu'),
    LanguageEntry(code: 'fa', name: 'Persian', nativeName: 'فارسی', nllbCode: 'pes_Arab'),
    LanguageEntry(code: 'lv', name: 'Latvian', nativeName: 'Latviešu', nllbCode: 'lvs_Latn'),
    LanguageEntry(code: 'bn', name: 'Bengali', nativeName: 'বাংলা', nllbCode: 'ben_Beng'),
    LanguageEntry(code: 'sr', name: 'Serbian', nativeName: 'Српски', nllbCode: 'srp_Cyrl'),
    LanguageEntry(code: 'az', name: 'Azerbaijani', nativeName: 'Azərbaycan', nllbCode: 'azj_Latn'),
    LanguageEntry(code: 'sl', name: 'Slovenian', nativeName: 'Slovenščina', nllbCode: 'slv_Latn'),
    LanguageEntry(code: 'kn', name: 'Kannada', nativeName: 'ಕನ್ನಡ', nllbCode: 'kan_Knda'),
    LanguageEntry(code: 'et', name: 'Estonian', nativeName: 'Eesti', nllbCode: 'est_Latn'),
    LanguageEntry(code: 'mk', name: 'Macedonian', nativeName: 'Македонски', nllbCode: 'mkd_Cyrl'),
    LanguageEntry(code: 'br', name: 'Breton', nativeName: 'Brezhoneg'),
    LanguageEntry(code: 'eu', name: 'Basque', nativeName: 'Euskara', nllbCode: 'eus_Latn'),
    LanguageEntry(code: 'is', name: 'Icelandic', nativeName: 'Íslenska', nllbCode: 'isl_Latn'),
    LanguageEntry(code: 'hy', name: 'Armenian', nativeName: 'Հայերեն', nllbCode: 'hye_Armn'),
    LanguageEntry(code: 'ne', name: 'Nepali', nativeName: 'नेपाली', nllbCode: 'npi_Deva'),
    LanguageEntry(code: 'mn', name: 'Mongolian', nativeName: 'Монгол', nllbCode: 'khk_Cyrl'),
    LanguageEntry(code: 'bs', name: 'Bosnian', nativeName: 'Bosanski', nllbCode: 'bos_Latn'),
    LanguageEntry(code: 'kk', name: 'Kazakh', nativeName: 'Қазақша', nllbCode: 'kaz_Cyrl'),
    LanguageEntry(code: 'sq', name: 'Albanian', nativeName: 'Shqip', nllbCode: 'als_Latn'),
    LanguageEntry(code: 'sw', name: 'Swahili', nativeName: 'Kiswahili', nllbCode: 'swh_Latn'),
    LanguageEntry(code: 'gl', name: 'Galician', nativeName: 'Galego', nllbCode: 'glg_Latn'),
    LanguageEntry(code: 'mr', name: 'Marathi', nativeName: 'मराठी', nllbCode: 'mar_Deva'),
    LanguageEntry(code: 'pa', name: 'Punjabi', nativeName: 'ਪੰਜਾਬੀ', nllbCode: 'pan_Guru'),
    LanguageEntry(code: 'si', name: 'Sinhala', nativeName: 'සිංහල', nllbCode: 'sin_Sinh'),
    LanguageEntry(code: 'km', name: 'Khmer', nativeName: 'ខ្មែរ', nllbCode: 'khm_Khmr'),
    LanguageEntry(code: 'sn', name: 'Shona', nativeName: 'chiShona', nllbCode: 'sna_Latn'),
    LanguageEntry(code: 'yo', name: 'Yoruba', nativeName: 'Yorùbá', nllbCode: 'yor_Latn'),
    LanguageEntry(code: 'so', name: 'Somali', nativeName: 'Soomaali', nllbCode: 'som_Latn'),
    LanguageEntry(code: 'af', name: 'Afrikaans', nativeName: 'Afrikaans', nllbCode: 'afr_Latn'),
    LanguageEntry(code: 'oc', name: 'Occitan', nativeName: 'Occitan', nllbCode: 'oci_Latn'),
    LanguageEntry(code: 'ka', name: 'Georgian', nativeName: 'ქართული', nllbCode: 'kat_Geor'),
    LanguageEntry(code: 'be', name: 'Belarusian', nativeName: 'Беларуская', nllbCode: 'bel_Cyrl'),
    LanguageEntry(code: 'tg', name: 'Tajik', nativeName: 'Тоҷикӣ', nllbCode: 'tgk_Cyrl'),
    LanguageEntry(code: 'sd', name: 'Sindhi', nativeName: 'سنڌي', nllbCode: 'snd_Arab'),
    LanguageEntry(code: 'gu', name: 'Gujarati', nativeName: 'ગુજરાતી', nllbCode: 'guj_Gujr'),
    LanguageEntry(code: 'am', name: 'Amharic', nativeName: 'አማርኛ', nllbCode: 'amh_Ethi'),
    LanguageEntry(code: 'yi', name: 'Yiddish', nativeName: 'ייִדיש', nllbCode: 'ydd_Hebr'),
    LanguageEntry(code: 'lo', name: 'Lao', nativeName: 'ລາວ', nllbCode: 'lao_Laoo'),
    LanguageEntry(code: 'uz', name: 'Uzbek', nativeName: 'Oʻzbekcha', nllbCode: 'uzn_Latn'),
    LanguageEntry(code: 'fo', name: 'Faroese', nativeName: 'Føroyskt', nllbCode: 'fao_Latn'),
    LanguageEntry(code: 'ht', name: 'Haitian Creole', nativeName: 'Kreyòl Ayisyen', nllbCode: 'hat_Latn'),
    LanguageEntry(code: 'ps', name: 'Pashto', nativeName: 'پښتو', nllbCode: 'pbt_Arab'),
    LanguageEntry(code: 'tk', name: 'Turkmen', nativeName: 'Türkmençe', nllbCode: 'tuk_Latn'),
    LanguageEntry(code: 'nn', name: 'Nynorsk', nativeName: 'Nynorsk', nllbCode: 'nno_Latn'),
    LanguageEntry(code: 'mt', name: 'Maltese', nativeName: 'Malti', nllbCode: 'mlt_Latn'),
    LanguageEntry(code: 'sa', name: 'Sanskrit', nativeName: 'संस्कृतम्', nllbCode: 'san_Deva'),
    LanguageEntry(code: 'lb', name: 'Luxembourgish', nativeName: 'Lëtzebuergesch', nllbCode: 'ltz_Latn'),
    LanguageEntry(code: 'my', name: 'Myanmar', nativeName: 'မြန်မာ', nllbCode: 'mya_Mymr'),
    LanguageEntry(code: 'bo', name: 'Tibetan', nativeName: 'བོད་སྐད', nllbCode: 'bod_Tibt'),
    LanguageEntry(code: 'tl', name: 'Tagalog', nativeName: 'Tagalog', nllbCode: 'tgl_Latn'),
    LanguageEntry(code: 'mg', name: 'Malagasy', nativeName: 'Malagasy', nllbCode: 'plt_Latn'),
    LanguageEntry(code: 'as', name: 'Assamese', nativeName: 'অসমীয়া', nllbCode: 'asm_Beng'),
    LanguageEntry(code: 'tt', name: 'Tatar', nativeName: 'Татарча', nllbCode: 'tat_Cyrl'),
    LanguageEntry(code: 'haw', name: 'Hawaiian', nativeName: 'ʻŌlelo Hawaiʻi'),
    LanguageEntry(code: 'ln', name: 'Lingala', nativeName: 'Lingála', nllbCode: 'lin_Latn'),
    LanguageEntry(code: 'ha', name: 'Hausa', nativeName: 'Hausa', nllbCode: 'hau_Latn'),
    LanguageEntry(code: 'ba', name: 'Bashkir', nativeName: 'Башҡортса', nllbCode: 'bak_Cyrl'),
    LanguageEntry(code: 'jw', name: 'Javanese', nativeName: 'Basa Jawa', nllbCode: 'jav_Latn'),
    LanguageEntry(code: 'su', name: 'Sundanese', nativeName: 'Basa Sunda', nllbCode: 'sun_Latn'),
  ];

  /// Returns the languages supported by the selected Whisper model.
  /// English-only models (e.g. `tiny.en`, `base.en`) only recognize English.
  List<LanguageEntry> getSpeechLanguagesForModel(String modelId) {
    final lower = modelId.toLowerCase();
    if (lower.endsWith('.en') || lower.contains('.en-')) {
      return [whisperLanguages.firstWhere((l) => l.code == 'en')];
    }
    return [autoDetect, ...whisperLanguages];
  }

  /// Target languages that have NLLB-200 or OPUS-MT support.
  List<LanguageEntry> getTranslationLanguages() {
    return whisperLanguages.where((l) => l.nllbCode != null).toList();
  }

  LanguageEntry? findByCode(String code) {
    if (code == 'auto') return autoDetect;
    for (final l in whisperLanguages) {
      if (l.code == code) return l;
    }
    return null;
  }

  Future<List<String>> getRecentLanguages({required bool isSource}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getStringList(isSource ? _recentSourceKey : _recentTargetKey) ?? [];
    } catch (_) {
      return [];
    }
  }

  Future<void> recordRecentLanguage(String code, {required bool isSource}) async {
    if (code.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = isSource ? _recentSourceKey : _recentTargetKey;
      final list = List<String>.from(prefs.getStringList(key) ?? []);
      list.remove(code);
      list.insert(0, code);
      if (list.length > 6) list.removeRange(6, list.length);
      await prefs.setStringList(key, list);
    } catch (_) {}
  }

  /// Resolves whether `sourceCode -> targetCode` is supported locally (installed
  /// or downloadable) or via configured Cloud/Server AI, without silently
  /// substituting a different target language.
  Future<TranslationPairResolution> resolveTranslationPair({
    required String sourceCode,
    required String targetCode,
    required bool hasRemoteServer,
    List<TranslationPackInfo>? overridePacks,
  }) async {
    final packs = overridePacks ?? await TranslationPackManager().getPacksWithStatus();

    // 1. Exact OPUS-MT pack match
    final exactOpus = packs
        .where((p) => p.sourceLang == sourceCode && p.targetLang == targetCode)
        .firstOrNull;
    if (exactOpus != null) {
      if (exactOpus.isInstalled) {
        return TranslationPairResolution(
          sourceCode: sourceCode,
          targetCode: targetCode,
          status: TranslationSupportStatus.localInstalled,
          matchingPack: exactOpus,
          explanation: '${exactOpus.displayName} is installed for offline translation.',
        );
      }
      return TranslationPairResolution(
        sourceCode: sourceCode,
        targetCode: targetCode,
        status: TranslationSupportStatus.localDownloadable,
        matchingPack: exactOpus,
        explanation:
            '${exactOpus.displayName} (${exactOpus.formattedSize}) can be downloaded for offline use.',
      );
    }

    // 2. NLLB-200 multilingual pack check (requires valid Flores-200 mappings for both or auto source)
    final srcEntry = sourceCode == 'auto' ? null : findByCode(sourceCode);
    final tgtEntry = findByCode(targetCode);
    final nllbSupportsPair = (sourceCode == 'auto' || srcEntry?.nllbCode != null) &&
        tgtEntry?.nllbCode != null;

    if (nllbSupportsPair) {
      final nllbPack = packs.where((p) => p.id == 'nllb-200-600m').firstOrNull;
      if (nllbPack != null) {
        if (nllbPack.isInstalled) {
          return TranslationPairResolution(
            sourceCode: sourceCode,
            targetCode: targetCode,
            status: TranslationSupportStatus.localInstalled,
            matchingPack: nllbPack,
            explanation:
                'Multilingual NLLB-200 is installed and supports $sourceCode → $targetCode offline.',
          );
        }
        return TranslationPairResolution(
          sourceCode: sourceCode,
          targetCode: targetCode,
          status: TranslationSupportStatus.localDownloadable,
          matchingPack: nllbPack,
          explanation:
              'NLLB-200 (${nllbPack.formattedSize}) supports $sourceCode → $targetCode and can be downloaded.',
        );
      }
    }

    // 3. Cloud / User-Hosted Server fallback
    if (hasRemoteServer) {
      return TranslationPairResolution(
        sourceCode: sourceCode,
        targetCode: targetCode,
        status: TranslationSupportStatus.cloudAvailable,
        explanation:
            'No local pack for $sourceCode → $targetCode; configured Cloud/Server backend can translate remotely.',
      );
    }

    return TranslationPairResolution(
      sourceCode: sourceCode,
      targetCode: targetCode,
      status: TranslationSupportStatus.unsupported,
      explanation:
          'No local translation model supports $sourceCode → $targetCode, and no Cloud/Server endpoint is configured.',
    );
  }

  /// Refreshes remote NLLB-200 language metadata from HuggingFace when online
  /// and caches it in SQLite (`language_catalogue_cache`).
  Future<({bool refreshed, int languageCount, DateTime updatedAt})> refreshOnlineCatalogue() async {
    final db = AppDatabase();
    try {
      final dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 6)));
      final resp = await dio.get<Map<String, dynamic>>(
        'https://huggingface.co/Xenova/nllb-200-distilled-600M/raw/main/tokenizer_config.json',
      );
      final data = resp.data;
      if (data != null) {
        final tokens = (data['additional_special_tokens'] as List?)?.cast<String>() ?? [];
        final langTokens = tokens.where((t) => t.contains('_') && t.length <= 10).toList();
        final now = DateTime.now();
        await db.saveLanguageCatalogueCache(
          _cacheId,
          jsonEncode({'tokens': langTokens}),
          'nllb-200-hf-${langTokens.length}',
        );
        return (refreshed: true, languageCount: langTokens.length, updatedAt: now);
      }
    } catch (_) {}

    final cached = await db.getLanguageCatalogueCache(_cacheId);
    if (cached != null) {
      final decoded = jsonDecode(cached['payload_json'] as String) as Map<String, dynamic>;
      final count = (decoded['tokens'] as List?)?.length ?? whisperLanguages.length;
      return (
        refreshed: false,
        languageCount: count,
        updatedAt: DateTime.parse(cached['updated_at'] as String),
      );
    }

    return (
      refreshed: false,
      languageCount: whisperLanguages.where((l) => l.nllbCode != null).length,
      updatedAt: DateTime.now(),
    );
  }
}
