import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/liquid_glass_chrome.dart';
import '../../../domain/entities/translation_pack_info.dart';
import '../../../domain/services/translation_pack_manager.dart';
import '../../providers.dart';

class LanguagePacksScreen extends ConsumerStatefulWidget {
  const LanguagePacksScreen({super.key});

  @override
  ConsumerState<LanguagePacksScreen> createState() => _LanguagePacksScreenState();
}

class _LanguagePacksScreenState extends ConsumerState<LanguagePacksScreen> {
  final TranslationPackManager _manager = TranslationPackManager();
  StreamSubscription<Map<String, PackDownloadTask>>? _sub;
  Map<String, PackDownloadTask> _tasks = {};

  @override
  void initState() {
    super.initState();
    _tasks = _manager.currentTasks;
    _sub = _manager.tasksStream.listen((map) {
      if (mounted) setState(() => _tasks = map);
    });
    _manager.scanInterruptedDownloads();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _startOrResume(TranslationPackInfo pack) {
    _manager.startOrResumePack(
      pack,
      onCompleted: () {
        ref.invalidate(languagePacksProvider);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('${pack.displayName} installed & verified.')),
          );
        }
      },
    );
  }

  Future<void> _deletePack(TranslationPackInfo pack) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Uninstall Language Pack?'),
        content: Text(
          'This will delete ${pack.displayName} from local storage (${pack.formattedSize}).',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Uninstall'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await _manager.uninstallPack(pack.id);
      ref.invalidate(languagePacksProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final packsAsync = ref.watch(languagePacksProvider);

    return Scaffold(
      appBar: const StudioAppBar(
        title: Text('Offline Neural Language Packs'),
      ),
      body: packsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(child: Text('Error: $err')),
        data: (packs) {
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: packs.length,
            separatorBuilder: (_, _) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final pack = packs[index];
              final task = _tasks[pack.id];
              final isDownloading = task != null &&
                  (task.state == PackDownloadState.downloading ||
                      task.state == PackDownloadState.verifying);
              final isPaused = task != null && task.state == PackDownloadState.paused;
              final isFailed = task != null && task.state == PackDownloadState.failed;

              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            pack.isInstalled ? Icons.check_circle : Icons.translate_rounded,
                            color: pack.isInstalled ? Colors.green : theme.colorScheme.primary,
                            size: 28,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  pack.displayName,
                                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${pack.formattedSize} • ${pack.modelType}',
                                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                                ),
                              ],
                            ),
                          ),
                          if (pack.isInstalled)
                            IconButton(
                              icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                              tooltip: 'Uninstall Pack',
                              onPressed: () => _deletePack(pack),
                            )
                          else if (!isDownloading && !isPaused && !isFailed)
                            FilledButton.tonalIcon(
                              icon: const Icon(Icons.download_rounded, size: 18),
                              label: const Text('Install'),
                              onPressed: () => _startOrResume(pack),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        pack.description,
                        style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Provider: ${pack.provider}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant.withAlpha(150),
                        ),
                      ),
                      if (isDownloading) ...[
                        const SizedBox(height: 12),
                        LinearProgressIndicator(value: task.progress > 0 ? task.progress : null),
                        const SizedBox(height: 8),
                        Text(
                          'Progress: ${(task.progress * 100).round()}% · '
                          'Downloaded: ${task.formattedDownloaded} / ${task.formattedTotal}',
                          style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            if (task.formattedSpeed != null) 'Speed: ${task.formattedSpeed}',
                            if (task.formattedAverageSpeed != null) task.formattedAverageSpeed!,
                            if (task.formattedEta != null) task.formattedEta!,
                            if (task.totalParts > 1) 'Parts: ${task.completedParts}/${task.totalParts}',
                          ].join(' · '),
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            OutlinedButton.icon(
                              icon: const Icon(Icons.pause_rounded, size: 16),
                              label: const Text('Pause'),
                              onPressed: () => _manager.pausePack(pack.id),
                            ),
                            const SizedBox(width: 8),
                            TextButton(
                              onPressed: () => _manager.cancelPack(pack.id),
                              child: const Text('Cancel', style: TextStyle(color: Colors.redAccent)),
                            ),
                          ],
                        ),
                      ] else if (isPaused) ...[
                        const SizedBox(height: 12),
                        LinearProgressIndicator(value: task.progress),
                        const SizedBox(height: 6),
                        Text(task.statusMessage, style: theme.textTheme.bodySmall),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            FilledButton.icon(
                              icon: const Icon(Icons.play_arrow_rounded, size: 16),
                              label: const Text('Resume'),
                              onPressed: () => _startOrResume(pack),
                            ),
                            const SizedBox(width: 8),
                            TextButton(
                              onPressed: () => _manager.cancelPack(pack.id),
                              child: const Text('Cancel', style: TextStyle(color: Colors.redAccent)),
                            ),
                          ],
                        ),
                      ] else if (isFailed) ...[
                        const SizedBox(height: 10),
                        Text(
                          task.errorMessage ?? task.statusMessage,
                          style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            FilledButton.icon(
                              icon: const Icon(Icons.refresh_rounded, size: 16),
                              label: const Text('Retry'),
                              onPressed: () => _startOrResume(pack),
                            ),
                            const SizedBox(width: 8),
                            TextButton(
                              onPressed: () => _manager.cancelPack(pack.id),
                              child: const Text('Discard'),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
