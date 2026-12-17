import 'package:flutter/material.dart';
import 'performance_profile.dart';

enum AppBrightnessPreference {
  system('System Default'),
  light('Light'),
  dark('Dark'),
  amoled('AMOLED Pure Black');

  final String displayName;
  const AppBrightnessPreference(this.displayName);

  static AppBrightnessPreference fromName(String? name) {
    return AppBrightnessPreference.values.firstWhere(
      (e) => e.name == name,
      orElse: () => AppBrightnessPreference.dark,
    );
  }
}

enum CensorMaskType {
  none,
  partial,
  full,
  placeholder;

  String get displayName {
    switch (this) {
      case CensorMaskType.none:
        return 'Preserve authentic spoken dialogue without automatic masking (Default: ON)';
      case CensorMaskType.partial:
        return 'Partially mask word (f**k)';
      case CensorMaskType.full:
        return 'Full asterisk masking (****)';
      case CensorMaskType.placeholder:
        return 'Placeholder ([censored])';
    }
  }
}

class UserSettings {
  final ThemeMode themeMode;
  final String defaultExportFormat;
  final CensorMaskType censorMaskType;
  final String censorPlaceholder;
  final String selectedModelId;
  final int threadCount;
  final bool exportToPublicDownloads;
  final String? customExportDirectoryUri;
  final String? customExportDirectoryName;
  final PerformanceProfile performanceProfile;
  final ExecutionMode defaultExecutionMode;
  final SubtitleOutputMode defaultOutputMode;
  final bool enableVad;
  final bool normalizeAudio;
  final bool sequentialBatchOnly;
  final String? customModelDirectory;
  final String appLocaleCode;
  final bool hasSelectedAppLanguage;
  final AppBrightnessPreference brightnessPreference;
  final bool useLiquidGlass;
  final bool enableHaptics;
  final bool noiseReduction;
  final bool wordTimestamps;
  final bool suppressHallucinations;
  final double vadSilenceThreshold;
  final bool autoPreventTimelineOverlap;
  final bool contextAwareTranslation;
  final bool useTranslationMemory;

  const UserSettings({
    this.themeMode = ThemeMode.dark,
    this.defaultExportFormat = 'srt',
    this.censorMaskType = CensorMaskType.none,
    this.censorPlaceholder = '[censored]',
    this.selectedModelId = 'base-q5_1',
    this.threadCount = 4,
    this.exportToPublicDownloads = true,
    this.customExportDirectoryUri,
    this.customExportDirectoryName,
    this.performanceProfile = PerformanceProfile.auto,
    this.defaultExecutionMode = ExecutionMode.local,
    this.defaultOutputMode = SubtitleOutputMode.translatedOnly,
    this.enableVad = true,
    this.normalizeAudio = true,
    this.sequentialBatchOnly = true,
    this.customModelDirectory,
    this.appLocaleCode = 'en',
    this.hasSelectedAppLanguage = false,
    this.brightnessPreference = AppBrightnessPreference.dark,
    this.useLiquidGlass = false,
    this.enableHaptics = true,
    this.noiseReduction = false,
    this.wordTimestamps = false,
    this.suppressHallucinations = true,
    this.vadSilenceThreshold = 0.0022,
    this.autoPreventTimelineOverlap = true,
    this.contextAwareTranslation = true,
    this.useTranslationMemory = true,
  });

  UserSettings copyWith({
    ThemeMode? themeMode,
    String? defaultExportFormat,
    CensorMaskType? censorMaskType,
    String? censorPlaceholder,
    String? selectedModelId,
    int? threadCount,
    bool? exportToPublicDownloads,
    String? customExportDirectoryUri,
    String? customExportDirectoryName,
    bool clearCustomDirectory = false,
    PerformanceProfile? performanceProfile,
    ExecutionMode? defaultExecutionMode,
    SubtitleOutputMode? defaultOutputMode,
    bool? enableVad,
    bool? normalizeAudio,
    bool? sequentialBatchOnly,
    String? customModelDirectory,
    bool clearCustomModelDir = false,
    String? appLocaleCode,
    bool? hasSelectedAppLanguage,
    AppBrightnessPreference? brightnessPreference,
    bool? useLiquidGlass,
    bool? enableHaptics,
    bool? noiseReduction,
    bool? wordTimestamps,
    bool? suppressHallucinations,
    double? vadSilenceThreshold,
    bool? autoPreventTimelineOverlap,
    bool? contextAwareTranslation,
    bool? useTranslationMemory,
  }) {
    return UserSettings(
      themeMode: themeMode ?? this.themeMode,
      defaultExportFormat: defaultExportFormat ?? this.defaultExportFormat,
      censorMaskType: censorMaskType ?? this.censorMaskType,
      censorPlaceholder: censorPlaceholder ?? this.censorPlaceholder,
      selectedModelId: selectedModelId ?? this.selectedModelId,
      threadCount: threadCount ?? this.threadCount,
      exportToPublicDownloads: exportToPublicDownloads ?? this.exportToPublicDownloads,
      customExportDirectoryUri: clearCustomDirectory ? null : (customExportDirectoryUri ?? this.customExportDirectoryUri),
      customExportDirectoryName: clearCustomDirectory ? null : (customExportDirectoryName ?? this.customExportDirectoryName),
      performanceProfile: performanceProfile ?? this.performanceProfile,
      defaultExecutionMode: defaultExecutionMode ?? this.defaultExecutionMode,
      defaultOutputMode: defaultOutputMode ?? this.defaultOutputMode,
      enableVad: enableVad ?? this.enableVad,
      normalizeAudio: normalizeAudio ?? this.normalizeAudio,
      sequentialBatchOnly: sequentialBatchOnly ?? this.sequentialBatchOnly,
      customModelDirectory: clearCustomModelDir ? null : (customModelDirectory ?? this.customModelDirectory),
      appLocaleCode: appLocaleCode ?? this.appLocaleCode,
      hasSelectedAppLanguage: hasSelectedAppLanguage ?? this.hasSelectedAppLanguage,
      brightnessPreference: brightnessPreference ?? this.brightnessPreference,
      useLiquidGlass: useLiquidGlass ?? this.useLiquidGlass,
      enableHaptics: enableHaptics ?? this.enableHaptics,
      noiseReduction: noiseReduction ?? this.noiseReduction,
      wordTimestamps: wordTimestamps ?? this.wordTimestamps,
      suppressHallucinations: suppressHallucinations ?? this.suppressHallucinations,
      vadSilenceThreshold: vadSilenceThreshold ?? this.vadSilenceThreshold,
      autoPreventTimelineOverlap: autoPreventTimelineOverlap ?? this.autoPreventTimelineOverlap,
      contextAwareTranslation: contextAwareTranslation ?? this.contextAwareTranslation,
      useTranslationMemory: useTranslationMemory ?? this.useTranslationMemory,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'themeMode': themeMode.name,
      'defaultExportFormat': defaultExportFormat,
      'censorMaskType': censorMaskType.name,
      'censorPlaceholder': censorPlaceholder,
      'selectedModelId': selectedModelId,
      'threadCount': threadCount,
      'exportToPublicDownloads': exportToPublicDownloads ? 1 : 0,
      'customExportDirectoryUri': customExportDirectoryUri,
      'customExportDirectoryName': customExportDirectoryName,
      'performanceProfile': performanceProfile.name,
      'defaultExecutionMode': defaultExecutionMode.name,
      'defaultOutputMode': defaultOutputMode.name,
      'enableVad': enableVad ? 1 : 0,
      'normalizeAudio': normalizeAudio ? 1 : 0,
      'sequentialBatchOnly': sequentialBatchOnly ? 1 : 0,
      'customModelDirectory': customModelDirectory,
      'appLocaleCode': appLocaleCode,
      'hasSelectedAppLanguage': hasSelectedAppLanguage ? 1 : 0,
      'brightnessPreference': brightnessPreference.name,
      'useLiquidGlass': useLiquidGlass ? 1 : 0,
      'enableHaptics': enableHaptics ? 1 : 0,
      'noiseReduction': noiseReduction ? 1 : 0,
      'wordTimestamps': wordTimestamps ? 1 : 0,
      'suppressHallucinations': suppressHallucinations ? 1 : 0,
      'vadSilenceThreshold': vadSilenceThreshold,
      'autoPreventTimelineOverlap': autoPreventTimelineOverlap ? 1 : 0,
      'contextAwareTranslation': contextAwareTranslation ? 1 : 0,
      'useTranslationMemory': useTranslationMemory ? 1 : 0,
    };
  }

  factory UserSettings.fromMap(Map<String, dynamic> map) {
    ThemeMode parseTheme(String? v) {
      if (v == 'light') return ThemeMode.light;
      if (v == 'system') return ThemeMode.system;
      return ThemeMode.dark;
    }

    CensorMaskType parseMask(String? v) {
      return CensorMaskType.values.firstWhere(
        (e) => e.name == v,
        orElse: () => CensorMaskType.none,
      );
    }

    AppBrightnessPreference parseBrightness(Map<String, dynamic> m) {
      if (m['brightnessPreference'] != null) {
        return AppBrightnessPreference.fromName(m['brightnessPreference'] as String?);
      }
      if (m['useAmoledBlack'] == 1 || m['useAmoledBlack'] == true) {
        return AppBrightnessPreference.amoled;
      }
      final tm = parseTheme(m['themeMode']);
      if (tm == ThemeMode.light) return AppBrightnessPreference.light;
      if (tm == ThemeMode.system) return AppBrightnessPreference.system;
      return AppBrightnessPreference.dark;
    }

    return UserSettings(
      themeMode: parseTheme(map['themeMode']),
      defaultExportFormat: map['defaultExportFormat'] ?? 'srt',
      censorMaskType: parseMask(map['censorMaskType']),
      censorPlaceholder: map['censorPlaceholder'] ?? '[censored]',
      selectedModelId: map['selectedModelId'] ?? 'base-q5_1',
      threadCount: map['threadCount'] ?? 4,
      exportToPublicDownloads: map['exportToPublicDownloads'] == 1 || map['exportToPublicDownloads'] == true,
      customExportDirectoryUri: map['customExportDirectoryUri'] as String?,
      customExportDirectoryName: map['customExportDirectoryName'] as String?,
      performanceProfile: PerformanceProfile.fromName(map['performanceProfile'] as String?),
      defaultExecutionMode: ExecutionMode.fromName(map['defaultExecutionMode'] as String?),
      defaultOutputMode: SubtitleOutputMode.fromName(map['defaultOutputMode'] as String?),
      enableVad: map['enableVad'] == null ? true : (map['enableVad'] == 1 || map['enableVad'] == true),
      normalizeAudio: map['normalizeAudio'] == null ? true : (map['normalizeAudio'] == 1 || map['normalizeAudio'] == true),
      sequentialBatchOnly: map['sequentialBatchOnly'] == null ? true : (map['sequentialBatchOnly'] == 1 || map['sequentialBatchOnly'] == true),
      customModelDirectory: map['customModelDirectory'] as String?,
      appLocaleCode: (map['appLocaleCode'] as String?) ?? 'en',
      hasSelectedAppLanguage: map['hasSelectedAppLanguage'] == 1 || map['hasSelectedAppLanguage'] == true,
      brightnessPreference: parseBrightness(map),
      useLiquidGlass: map['useLiquidGlass'] == 1 || map['useLiquidGlass'] == true,
      enableHaptics: map['enableHaptics'] == null ? true : (map['enableHaptics'] == 1 || map['enableHaptics'] == true),
      noiseReduction: map['noiseReduction'] == 1 || map['noiseReduction'] == true,
      wordTimestamps: map['wordTimestamps'] == 1 || map['wordTimestamps'] == true,
      suppressHallucinations: map['suppressHallucinations'] == null ? true : (map['suppressHallucinations'] == 1 || map['suppressHallucinations'] == true),
      vadSilenceThreshold: (map['vadSilenceThreshold'] as num?)?.toDouble() ?? 0.0022,
      autoPreventTimelineOverlap: map['autoPreventTimelineOverlap'] == null ? true : (map['autoPreventTimelineOverlap'] == 1 || map['autoPreventTimelineOverlap'] == true),
      contextAwareTranslation: map['contextAwareTranslation'] == null ? true : (map['contextAwareTranslation'] == 1 || map['contextAwareTranslation'] == true),
      useTranslationMemory: map['useTranslationMemory'] == null ? true : (map['useTranslationMemory'] == 1 || map['useTranslationMemory'] == true),
    );
  }
}
