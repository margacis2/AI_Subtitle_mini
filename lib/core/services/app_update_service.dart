import 'dart:io';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppUpdateInfo {
  final String currentVersion;
  final String latestTag;
  final String latestVersion;
  final String releaseUrl;
  final String? downloadUrl;
  final String releaseNotes;

  const AppUpdateInfo({
    required this.currentVersion,
    required this.latestTag,
    required this.latestVersion,
    required this.releaseUrl,
    this.downloadUrl,
    required this.releaseNotes,
  });

  String get preferredLaunchUrl => downloadUrl ?? releaseUrl;
}

/// Daily GitHub Release update checker with opt-out ("Don't show again") support.
class AppUpdateService {
  AppUpdateService._();

  static const String currentVersion = '2.0.4';
  static const String repoSlug = 'margacis2/AI_Subtitle_mini';
  static const String latestReleaseApiUrl =
      'https://api.github.com/repos/$repoSlug/releases/latest';
  static const String releasesPageUrl =
      'https://github.com/$repoSlug/releases';
  static const String serverSetupGuideUrl =
      'https://github.com/$repoSlug/blob/main/docs/SERVER_SETUP_GUIDE.md';
  static const String cloudProviderComparisonUrl =
      'https://github.com/$repoSlug/blob/main/CLOUD_PROVIDER_COMPARISON.md';

  static const String _prefLastCheckedMs = 'app_update_last_checked_ms';
  static const String _prefDontShowAgain = 'app_update_dont_show_again';

  /// Compares two semantic version strings (e.g. `v2.0.4` vs `2.0.3`).
  /// Returns > 0 if [remote] > [local], 0 if equal, < 0 if [remote] < [local].
  static int compareSemver(String remote, String local) {
    List<int> parse(String raw) {
      final clean = raw.trim().replaceFirst(RegExp(r'^[vV]'), '').split(RegExp(r'[-+]')).first;
      final parts = clean.split('.').map((p) => int.tryParse(p) ?? 0).toList();
      while (parts.length < 3) {
        parts.add(0);
      }
      return parts.take(3).toList();
    }

    final r = parse(remote);
    final l = parse(local);
    for (int i = 0; i < 3; i++) {
      if (r[i] != l[i]) return r[i].compareTo(l[i]);
    }
    return 0;
  }

  static Future<bool> isDontShowAgain({SharedPreferences? prefsOverride}) async {
    final prefs = prefsOverride ?? await SharedPreferences.getInstance();
    return prefs.getBool(_prefDontShowAgain) ?? false;
  }

  static Future<void> setDontShowAgain(
    bool suppress, {
    SharedPreferences? prefsOverride,
  }) async {
    final prefs = prefsOverride ?? await SharedPreferences.getInstance();
    await prefs.setBool(_prefDontShowAgain, suppress);
  }

  /// Checks GitHub Releases once every 24 hours unless [force] is `true`.
  /// Returns [AppUpdateInfo] if a newer version exists, or `null` otherwise.
  static Future<AppUpdateInfo?> checkForUpdate({
    bool force = false,
    Dio? dioOverride,
    SharedPreferences? prefsOverride,
    String? currentVersionOverride,
    DateTime? nowOverride,
  }) async {
    final prefs = prefsOverride ?? await SharedPreferences.getInstance();
    final now = nowOverride ?? DateTime.now();

    if (!force && (prefs.getBool(_prefDontShowAgain) ?? false)) {
      return null;
    }

    if (!force) {
      final lastMs = prefs.getInt(_prefLastCheckedMs) ?? 0;
      final elapsedMs = now.millisecondsSinceEpoch - lastMs;
      if (lastMs > 0 && elapsedMs < const Duration(hours: 24).inMilliseconds) {
        return null;
      }
    }

    final dio = dioOverride ??
        Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 5),
            receiveTimeout: const Duration(seconds: 6),
            headers: const {
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'AI-Subtitle-Mini-Updater',
            },
          ),
        );

    try {
      final response = await dio.get<Map<String, dynamic>>(latestReleaseApiUrl);
      final data = response.data;
      if (response.statusCode != 200 || data == null) return null;

      await prefs.setInt(_prefLastCheckedMs, now.millisecondsSinceEpoch);

      final tagName = (data['tag_name'] as String?)?.trim() ?? '';
      if (tagName.isEmpty) return null;

      final normalizedRemote = tagName.replaceFirst(RegExp(r'^[vV]'), '');
      final activeLocal = currentVersionOverride ?? currentVersion;

      if (compareSemver(normalizedRemote, activeLocal) <= 0) {
        return null;
      }

      final htmlUrl = (data['html_url'] as String?) ?? releasesPageUrl;
      final body = (data['body'] as String?)?.trim() ??
          'Bug fixes and performance updates.';

      String? apkUrl;
      final assets = data['assets'];
      if (assets is List) {
        final preferredNeedle = Platform.isAndroid ? 'arm64-v8a' : '.apk';
        for (final item in assets) {
          if (item is Map) {
            final name = (item['name'] as String?) ?? '';
            final url = item['browser_download_url'] as String?;
            if (url != null && name.contains(preferredNeedle)) {
              apkUrl = url;
              break;
            }
          }
        }
        apkUrl ??= assets
            .whereType<Map>()
            .map((a) => a['browser_download_url'] as String?)
            .firstWhere(
              (u) => u != null && u.endsWith('.apk'),
              orElse: () => null,
            );
      }

      return AppUpdateInfo(
        currentVersion: activeLocal,
        latestTag: tagName,
        latestVersion: normalizedRemote,
        releaseUrl: htmlUrl,
        downloadUrl: apkUrl,
        releaseNotes: body,
      );
    } catch (_) {
      // Offline, DNS failure, or GitHub rate limit: fail silently in background.
      return null;
    }
  }
}
