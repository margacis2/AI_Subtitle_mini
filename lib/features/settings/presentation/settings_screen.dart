import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../domain/entities/performance_profile.dart';
import '../../../domain/entities/user_settings.dart';
import '../../../native/storage/android_storage_service.dart';
import '../../providers.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // 1. PERFORMANCE & AI PROFILE
          _buildHeader(theme, 'PERFORMANCE PROFILE & PIPELINE'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButtonFormField<PerformanceProfile>(
                    initialValue: settings.performanceProfile,
                    decoration: const InputDecoration(
                      labelText: 'Processing Profile',
                      border: OutlineInputBorder(),
                    ),
                    items: PerformanceProfile.values
                        .map((p) => DropdownMenuItem(value: p, child: Text(p.displayName)))
                        .toList(),
                    onChanged: (val) {
                      if (val != null) notifier.setPerformanceProfile(val);
                    },
                  ),
                  const SizedBox(height: 6),
                  Text(
                    settings.performanceProfile.description,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Voice Activity Detection (VAD)'),
                    subtitle: const Text('Skip pure-silence segments and snap chunks at pauses'),
                    value: settings.enableVad,
                    onChanged: (val) => notifier.updateSettings(settings.copyWith(enableVad: val)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Normalize Quiet Audio'),
                    subtitle: const Text('Apply gentle gain normalization on quiet speech windows'),
                    value: settings.normalizeAudio,
                    onChanged: (val) => notifier.updateSettings(settings.copyWith(normalizeAudio: val)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Sequential Batch Queue (Safe Default)'),
                    subtitle: const Text('Process one large model job at a time to prevent OOM'),
                    value: settings.sequentialBatchOnly,
                    onChanged: (val) => notifier.updateSettings(settings.copyWith(sequentialBatchOnly: val)),
                  ),
                  const Divider(height: 20),
                  Text('Max CPU Threads: ${settings.threadCount} Cores', style: const TextStyle(fontWeight: FontWeight.bold)),
                  Slider(
                    value: settings.threadCount.toDouble(),
                    min: 1,
                    max: 8,
                    divisions: 7,
                    label: '${settings.threadCount}',
                    onChanged: (val) => notifier.setThreadCount(val.toInt()),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 2. CLOUD / SERVER & DIAGNOSTICS SHORTCUTS
          _buildHeader(theme, 'AI BACKEND & SYSTEM'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.cloud_sync_outlined),
                  title: const Text('Cloud & Remote Server Settings'),
                  subtitle: Text('Current default: ${settings.defaultExecutionMode.displayName}'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.push('/cloud-server'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.memory_rounded),
                  title: const Text('Hardware & Resource Monitor'),
                  subtitle: const Text('RAM, Thermal status, Storage, NNAPI/NEON, Error logs'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.push('/diagnostics'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.history_rounded),
                  title: const Text('Processing History & Benchmarks'),
                  subtitle: const Text('Measured model load times & Real-Time Factor (RTF)'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.push('/history'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 3. TRANSLATION & MASKING POLICY
          _buildHeader(theme, 'SUBTITLE & MASKING POLICY'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButtonFormField<SubtitleOutputMode>(
                    initialValue: settings.defaultOutputMode,
                    decoration: const InputDecoration(
                      labelText: 'Default Translation Output Mode',
                      border: OutlineInputBorder(),
                    ),
                    items: SubtitleOutputMode.values
                        .map((m) => DropdownMenuItem(value: m, child: Text(m.displayName)))
                        .toList(),
                    onChanged: (val) {
                      if (val != null) notifier.setOutputMode(val);
                    },
                  ),
                  const SizedBox(height: 14),
                  const Text('Dialogue Masking Style:', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  ...CensorMaskType.values.map((type) {
                    return RadioListTile<CensorMaskType>(
                      contentPadding: EdgeInsets.zero,
                      value: type,
                      groupValue: settings.censorMaskType,
                      title: Text(type.displayName, style: const TextStyle(fontSize: 14)),
                      onChanged: (val) {
                        if (val != null) notifier.setCensorMaskType(val);
                      },
                    );
                  }),
                  if (settings.censorMaskType == CensorMaskType.placeholder) ...[
                    const SizedBox(height: 8),
                    TextFormField(
                      initialValue: settings.censorPlaceholder,
                      decoration: const InputDecoration(
                        labelText: 'Custom Placeholder Text',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (val) => notifier.updateSettings(settings.copyWith(censorPlaceholder: val)),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 4. EXPORT & STORAGE
          _buildHeader(theme, 'EXPORT & STORAGE PREFERENCES'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: settings.defaultExportFormat,
                    decoration: const InputDecoration(
                      labelText: 'Default Export Format',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'srt', child: Text('SubRip Subtitle (.srt)')),
                      DropdownMenuItem(value: 'vtt', child: Text('WebVTT (.vtt)')),
                      DropdownMenuItem(value: 'ass', child: Text('Advanced SubStation Alpha (.ass)')),
                      DropdownMenuItem(value: 'txt', child: Text('Plain Transcript (.txt)')),
                    ],
                    onChanged: (val) {
                      if (val != null) notifier.setExportFormat(val);
                    },
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Save to Public Downloads'),
                    subtitle: const Text('Export files to Downloads/AI Subtitles/ for easy sharing'),
                    value: settings.exportToPublicDownloads,
                    onChanged: (val) => notifier.updateSettings(settings.copyWith(exportToPublicDownloads: val)),
                  ),
                  const Divider(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Export Destination', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                            const SizedBox(height: 4),
                            Text(
                              settings.customExportDirectoryName != null
                                  ? 'Custom Folder: ${settings.customExportDirectoryName}'
                                  : 'Internal Storage/Download/AI Subtitles/',
                              style: TextStyle(
                                fontSize: 12,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Wrap(
                        spacing: 8,
                        children: [
                          FilledButton.tonalIcon(
                            icon: const Icon(Icons.folder_open_rounded, size: 16),
                            label: const Text('Change'),
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            ),
                            onPressed: () async {
                              final picked = await AndroidStorageService.pickDirectory();
                              if (picked != null && picked['uri'] != null) {
                                notifier.updateSettings(settings.copyWith(
                                  customExportDirectoryUri: picked['uri'],
                                  customExportDirectoryName: picked['displayName'] ?? 'Custom Folder',
                                ));
                              }
                            },
                          ),
                          if (settings.customExportDirectoryUri != null)
                            TextButton(
                              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                              onPressed: () => notifier.updateSettings(settings.copyWith(clearCustomDirectory: true)),
                              child: const Text('Reset'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 5. APPEARANCE & LANGUAGE
          _buildHeader(theme, 'APPEARANCE & LANGUAGE'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.language_rounded),
                    title: const Text('App Language'),
                    subtitle: Text('Current: ${settings.appLocaleCode.toUpperCase()}'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push('/app-language'),
                  ),
                  const Divider(height: 20),
                  DropdownButtonFormField<AppBrightnessPreference>(
                    initialValue: settings.brightnessPreference,
                    decoration: const InputDecoration(
                      labelText: 'Theme Brightness',
                      border: OutlineInputBorder(),
                    ),
                    items: AppBrightnessPreference.values
                        .map((b) => DropdownMenuItem(value: b, child: Text(b.displayName)))
                        .toList(),
                    onChanged: (val) {
                      if (val != null) notifier.setBrightnessPreference(val);
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 6. ABOUT
          _buildHeader(theme, 'ABOUT'),
          Card(
            child: ListTile(
              leading: const Icon(Icons.info_outline_rounded),
              title: const Text('About AI Subtitle Mini'),
              subtitle: const Text('v2.0.2 • GitHub: @margacis2'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => _showAboutDialog(context),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  void _showAboutDialog(BuildContext context) {
    final theme = Theme.of(context);
    const repoUrl = 'https://github.com/margacis2/AI_Subtitle_mini';
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.subtitles_rounded),
            SizedBox(width: 10),
            Expanded(child: Text('AI Subtitle Mini')),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Version 2.0.2',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'AI Subtitle Mini is an open-source Android subtitle studio powered by on-device Whisper AI (whisper.cpp), offline NLLB-200 & online subtitle translation, a synchronized Media3 video editor, and optional Colab/Kaggle/remote GPU workflows.',
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'GitHub ID: margacis2',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      repoUrl,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Note: This app still has too many bugs — if you are interested, please help fix them and contribute on GitHub!',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(const ClipboardData(text: repoUrl));
              Navigator.of(ctx).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('GitHub URL copied to clipboard')),
              );
            },
            child: const Text('Copy URL'),
          ),
          FilledButton.icon(
            onPressed: () async {
              Navigator.of(ctx).pop();
              try {
                if (Platform.isAndroid) {
                  await const MethodChannel('com.aisubtitle/hardware')
                      .invokeMethod('openExternalUrl', {'url': repoUrl});
                } else if (Platform.isWindows) {
                  await Process.run('cmd', ['/c', 'start', '', repoUrl]);
                } else if (Platform.isLinux) {
                  await Process.run('xdg-open', [repoUrl]);
                } else if (Platform.isMacOS) {
                  await Process.run('open', [repoUrl]);
                }
              } catch (_) {
                await Clipboard.setData(const ClipboardData(text: repoUrl));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('GitHub URL copied to clipboard'),
                    ),
                  );
                }
              }
            },
            icon: const Icon(Icons.open_in_new_rounded, size: 18),
            label: const Text('Open GitHub'),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(ThemeData theme, String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: theme.textTheme.labelMedium?.copyWith(
          fontWeight: FontWeight.bold,
          letterSpacing: 0.8,
          color: theme.colorScheme.primary,
        ),
      ),
    );
  }
}
