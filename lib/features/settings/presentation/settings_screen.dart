import 'package:flutter/material.dart';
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
                  DropdownButtonFormField<AppThemeStyle>(
                    initialValue: settings.themeStyle,
                    decoration: const InputDecoration(
                      labelText: 'Visual Style',
                      border: OutlineInputBorder(),
                    ),
                    items: AppThemeStyle.values
                        .map((s) => DropdownMenuItem(value: s, child: Text(s.displayName)))
                        .toList(),
                    onChanged: (val) {
                      if (val != null) notifier.setThemeStyle(val);
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<ThemeMode>(
                    initialValue: settings.themeMode,
                    decoration: const InputDecoration(
                      labelText: 'Brightness Mode',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(value: ThemeMode.dark, child: Text('Dark Mode (Recommended)')),
                      DropdownMenuItem(value: ThemeMode.light, child: Text('Light Mode')),
                      DropdownMenuItem(value: ThemeMode.system, child: Text('Follow System Theme')),
                    ],
                    onChanged: (val) {
                      if (val != null) notifier.setThemeMode(val);
                    },
                  ),
                ],
              ),
            ),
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
