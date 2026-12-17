import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../app/theme/liquid_glass_chrome.dart';
import '../../../core/services/app_update_service.dart';
import '../../../core/utils/app_haptics.dart';
import '../../../core/utils/external_url_launcher.dart';
import '../../../domain/entities/performance_profile.dart';
import '../../../domain/entities/user_settings.dart';
import '../../../native/storage/android_storage_service.dart';
import '../../providers.dart';
import '../../shared/widgets/glossary_tm_sheet.dart';
import '../../shared/widgets/update_dialog.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: const StudioAppBar(
        title: Text('Settings'),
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
                    title: const Text('Gentle Noise Reduction'),
                    subtitle: const Text('Apply 80–85 Hz high-pass filter & soft floor attenuation during preprocessing'),
                    value: settings.noiseReduction,
                    onChanged: (val) => notifier.updateSettings(settings.copyWith(noiseReduction: val)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Word-Level Timestamps & Confidence'),
                    subtitle: const Text('Capture per-token timing & confidence scores in whisper.cpp output'),
                    value: settings.wordTimestamps,
                    onChanged: (val) => notifier.updateSettings(settings.copyWith(wordTimestamps: val)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Repetition & Hallucination Filter'),
                    subtitle: const Text('Suppress repetitive silent-loop phrases & apply entropy thresholds'),
                    value: settings.suppressHallucinations,
                    onChanged: (val) => notifier.updateSettings(settings.copyWith(suppressHallucinations: val)),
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
                  const Divider(height: 20),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Context-Aware Translation'),
                    subtitle: const Text('Carry unfinished previous line context across consecutive cues when helpful'),
                    value: settings.contextAwareTranslation,
                    onChanged: (val) => notifier.updateSettings(
                      settings.copyWith(contextAwareTranslation: val),
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Translation Memory Cache'),
                    subtitle: const Text('Reuse verified SQLite cached translations for repeated cues'),
                    value: settings.useTranslationMemory,
                    onChanged: (val) => notifier.updateSettings(
                      settings.copyWith(useTranslationMemory: val),
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Auto-Prevent Timeline Overlap'),
                    subtitle: const Text('Clamp dragged cue handles in the editor timeline against neighbor cues'),
                    value: settings.autoPreventTimelineOverlap,
                    onChanged: (val) => notifier.updateSettings(
                      settings.copyWith(autoPreventTimelineOverlap: val),
                    ),
                  ),
                  const Divider(height: 12),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.menu_book_rounded),
                    title: const Text('Terminology Glossary & Translation Cache'),
                    subtitle: const Text('Define custom domain terms & manage cached translations'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () {
                      AppHaptics.light();
                      showGlossaryAndTmSheet(context);
                    },
                  ),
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
                  const Divider(height: 20),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.blur_on_rounded),
                    title: const Text('Apple Liquid Glass'),
                    subtitle: const Text(
                      'Translucent floating chrome, refractive borders, and frosted dock across the whole app',
                    ),
                    value: settings.useLiquidGlass,
                    onChanged: notifier.setUseLiquidGlass,
                  ),
                  const Divider(height: 16),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.vibration_rounded),
                    title: const Text('Haptic Feedback'),
                    subtitle: const Text(
                      'Tactile vibration for tabs, toggles, player controls, and actions',
                    ),
                    value: settings.enableHaptics,
                    onChanged: notifier.setEnableHaptics,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 6. UPDATES & ABOUT
          _buildHeader(theme, 'ABOUT & UPDATES'),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Column(
                children: [
                  const _UpdateControlsSection(),
                  const Divider(height: 12),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.info_outline_rounded),
                    title: const Text('About AI Subtitle Mini'),
                    subtitle: const Text(
                      'v${AppUpdateService.currentVersion} • GitHub: @margacis2',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () {
                      AppHaptics.light();
                      _showAboutDialog(context);
                    },
                  ),
                ],
              ),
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
    final glassOn = LiquidGlassThemeConfig.isActive(context);
    showDialog<void>(
      context: context,
      builder: (ctx) {
        final content = Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.subtitles_rounded),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'AI Subtitle Mini',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Version ${AppUpdateService.currentVersion}',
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
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    TextButton(
                      onPressed: () {
                        AppHaptics.selection();
                        Clipboard.setData(const ClipboardData(text: repoUrl));
                        Navigator.of(ctx).pop();
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('GitHub URL copied to clipboard'),
                          ),
                        );
                      },
                      child: const Text('Copy URL'),
                    ),
                    FilledButton.icon(
                      onPressed: () async {
                        Navigator.of(ctx).pop();
                        await ExternalUrlLauncher.openUrl(context, repoUrl);
                      },
                      icon: const Icon(Icons.open_in_new_rounded, size: 18),
                      label: const Text('Open GitHub'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );

        if (glassOn) {
          return Dialog(
            backgroundColor: Colors.transparent,
            elevation: 0,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: GlassAwareDialogSurface(child: content),
            ),
          );
        }
        return Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: content,
          ),
        );
      },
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

class _UpdateControlsSection extends StatefulWidget {
  const _UpdateControlsSection();

  @override
  State<_UpdateControlsSection> createState() => _UpdateControlsSectionState();
}

class _UpdateControlsSectionState extends State<_UpdateControlsSection> {
  bool _dontShowAgain = false;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _loadPref();
  }

  Future<void> _loadPref() async {
    final val = await AppUpdateService.isDontShowAgain();
    if (mounted) setState(() => _dontShowAgain = val);
  }

  Future<void> _checkNow() async {
    if (_checking) return;
    AppHaptics.light();
    setState(() => _checking = true);
    final info = await AppUpdateService.checkForUpdate(force: true);
    if (!mounted) return;
    setState(() => _checking = false);

    if (info != null) {
      await showSarcasticUpdateDialog(context, info);
      await _loadPref();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Plot twist: you are already on the latest release (v${AppUpdateService.currentVersion}).',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.notifications_active_outlined),
          title: const Text('Daily GitHub Update Popups'),
          subtitle: const Text(
            'Check GitHub once per day when online and warn you sarcastically',
          ),
          value: !_dontShowAgain,
          onChanged: (enabled) async {
            AppHaptics.selection();
            await AppUpdateService.setDontShowAgain(!enabled);
            if (mounted) setState(() => _dontShowAgain = !enabled);
          },
        ),
        const Divider(height: 12),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: _checking
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                )
              : const Icon(Icons.system_update_alt_rounded),
          title: const Text('Check for Updates Now'),
          subtitle: const Text('Checks latest release on GitHub'),
          trailing: const Icon(Icons.refresh_rounded),
          onTap: _checking ? null : _checkNow,
        ),
      ],
    );
  }
}
