import 'package:flutter/material.dart';
import '../../../app/theme/liquid_glass_chrome.dart';
import '../../../core/services/app_update_service.dart';
import '../../../core/utils/external_url_launcher.dart';

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: const StudioAppBar(
        title: Text('About & Privacy'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Center(
            child: Column(
              children: [
                Container(
                  width: 90,
                  height: 90,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withAlpha(30),
                    shape: BoxShape.circle,
                  ),
                  padding: const EdgeInsets.all(16),
                  child: Image.asset(
                    'assets/images/app_logo.png',
                    errorBuilder: (context, error, stackTrace) => Icon(
                      Icons.subtitles_rounded,
                      size: 48,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'AI Subtitle Mini',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text(
                  'Version ${AppUpdateService.currentVersion} (Hybrid C++ · Rust · Kotlin · Flutter)',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 4),
                Text(
                  'GitHub: @margacis2',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Card(
            color: Colors.green.withAlpha(20),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: Colors.green.withAlpha(60)),
            ),
            child: const Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.security_rounded, color: Colors.green),
                      SizedBox(width: 10),
                      Text(
                        'LOCAL PROCESSING GUARANTEE',
                        style: TextStyle(fontWeight: FontWeight.bold, color: Colors.green),
                      ),
                    ],
                  ),
                  SizedBox(height: 8),
                  Text(
                    'In Local AI mode, AI Subtitle Mini 2.0 processes all media, audio, and subtitle files strictly on your device hardware using C++ whisper.cpp, Rust orchestration, and ONNX Runtime Mobile. Remote Cloud API or User-Hosted Server modes only transmit audio when explicitly selected by you.',
                    style: TextStyle(fontSize: 13, height: 1.4),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.code_rounded),
                  title: const Text('Open Source Components'),
                  subtitle: const Text('whisper.cpp (MIT), FFmpegKit (LGPL/GPL), ONNX Runtime (MIT), Rust, Flutter, SQLite'),
                  trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 16),
                  onTap: () {
                    showLicensePage(
                      context: context,
                      applicationName: 'AI Subtitle Mini 2.0',
                      applicationVersion: '2.0.0',
                      applicationIcon: const Icon(Icons.subtitles_rounded),
                    );
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.bug_report_outlined),
                  title: const Text('GitHub Repository & Bug Fixes'),
                  subtitle: const Text(
                    'https://github.com/margacis2/AI_Subtitle_mini — This app still has too many bugs; if interested, please help fix them!',
                  ),
                  trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                  onTap: () => ExternalUrlLauncher.openUrl(
                    context,
                    'https://github.com/margacis2/AI_Subtitle_mini',
                  ),
                ),
                const Divider(height: 1),
                const ListTile(
                  leading: Icon(Icons.copyright_rounded),
                  title: Text('License'),
                  subtitle: Text('Released under the MIT License'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
