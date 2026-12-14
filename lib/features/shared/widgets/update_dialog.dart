import 'package:flutter/material.dart';

import '../../../app/theme/liquid_glass_chrome.dart';
import '../../../core/services/app_update_service.dart';
import '../../../core/utils/app_haptics.dart';
import '../../../core/utils/external_url_launcher.dart';

/// Displays the sarcastic daily GitHub update popup with Update Now,
/// Update Later, and a persistent "Don't show again" checkbox.
Future<void> showSarcasticUpdateDialog(
  BuildContext context,
  AppUpdateInfo info,
) async {
  AppHaptics.medium();
  bool dontShowAgain = await AppUpdateService.isDontShowAgain();
  if (!context.mounted) return;

  final quips = <String>[
    "Surprise! Against all odds, someone actually pushed ${info.latestTag} to GitHub — while you're still clutching v${info.currentVersion} like it's a collector's item.",
    "Breaking news: ${info.latestTag} just dropped. Your current v${info.currentVersion} has survived bravely, but maybe let those poor fixed bugs rest in peace.",
    "Oh look, ${info.latestTag} is live on GitHub. You can update now like a functioning human, or smash 'Update Later' and keep hoarding vintage bugs on v${info.currentVersion}.",
  ];
  final bodyQuip = quips[info.latestVersion.hashCode.abs() % quips.length];

  await showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      final glassOn = LiquidGlassThemeConfig.isActive(ctx);
      return StatefulBuilder(
        builder: (ctx, setDialogState) {
          final content = Padding(
            padding: const EdgeInsets.fromLTRB(24, 22, 24, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.system_update_rounded,
                      color: theme.colorScheme.primary,
                      size: 26,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Oh look, ${info.latestTag} exists.',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  bodyQuip,
                  style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
                ),
                if (info.releaseNotes.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(maxHeight: 150),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest
                          .withValues(alpha: glassOn ? 0.55 : 1.0),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: SingleChildScrollView(
                      child: Text(
                        info.releaseNotes,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  dense: true,
                  value: dontShowAgain,
                  title: const Text(
                    "Don't show again (I enjoy vintage bugs)",
                    style: TextStyle(fontSize: 13),
                  ),
                  onChanged: (v) {
                    AppHaptics.selection();
                    setDialogState(() => dontShowAgain = v ?? false);
                  },
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      TextButton(
                        onPressed: () async {
                          AppHaptics.light();
                          await AppUpdateService.setDontShowAgain(dontShowAgain);
                          if (ctx.mounted) Navigator.of(ctx).pop();
                        },
                        child: const Text('Update Later'),
                      ),
                      FilledButton.icon(
                        onPressed: () async {
                          AppHaptics.medium();
                          await AppUpdateService.setDontShowAgain(dontShowAgain);
                          if (ctx.mounted) Navigator.of(ctx).pop();
                          if (context.mounted) {
                            await ExternalUrlLauncher.openUrl(
                              context,
                              info.preferredLaunchUrl,
                            );
                          }
                        },
                        icon: const Icon(Icons.download_rounded, size: 18),
                        label: const Text('Update Now'),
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
              insetPadding:
                  const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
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
    },
  );
}
