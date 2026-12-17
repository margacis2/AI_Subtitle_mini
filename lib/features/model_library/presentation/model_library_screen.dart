import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/liquid_glass_chrome.dart';
import '../../../core/platform/device_info_service.dart';
import '../../../domain/entities/whisper_model_info.dart';
import '../../../native/whisper/model_download_manager.dart';
import '../../../native/whisper/whisper_model_manager.dart';
import '../../providers.dart';

class ModelLibraryScreen extends ConsumerStatefulWidget {
  const ModelLibraryScreen({super.key});

  @override
  ConsumerState<ModelLibraryScreen> createState() => _ModelLibraryScreenState();
}

class _ModelLibraryScreenState extends ConsumerState<ModelLibraryScreen> {
  final ModelDownloadManager _dlManager = ModelDownloadManager();
  StreamSubscription<Map<String, ModelDownloadTask>>? _dlSub;
  Map<String, ModelDownloadTask> _tasks = {};

  @override
  void initState() {
    super.initState();
    _tasks = _dlManager.currentTasks;
    _dlSub = _dlManager.tasksStream.listen((map) {
      if (mounted) {
        setState(() => _tasks = map);
      }
    });
    final customDir = ref.read(settingsProvider).customModelDirectory;
    _dlManager.scanInterruptedDownloads(customDirectory: customDir);
  }

  @override
  void dispose() {
    _dlSub?.cancel();
    super.dispose();
  }

  void _startOrResume(WhisperModelInfo model) {
    final customDir = ref.read(settingsProvider).customModelDirectory;
    _dlManager.startOrResumeDownload(
      model,
      customDirectory: customDir,
      onCompleted: () async {
        ref.invalidate(whisperModelsProvider);
        ref.invalidate(diagnosticsProvider);
        final updatedModels = await ref.read(whisperModelsProvider.future);
        final currentSelected = ref.read(settingsProvider).selectedModelId;
        final currentInstalled = updatedModels.any(
          (m) => m.id == currentSelected && m.isInstalled,
        );
        if (!currentInstalled) {
          ref.read(settingsProvider.notifier).setModelId(model.id);
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('${model.displayName} installed and SHA-256 verified.')),
          );
        }
      },
    );
  }

  void _pauseDownload(String modelId) {
    _dlManager.pauseDownload(modelId);
  }

  Future<void> _cancelDownload(String modelId) async {
    final customDir = ref.read(settingsProvider).customModelDirectory;
    await _dlManager.cancelDownload(modelId, customDirectory: customDir);
  }

  Future<void> _deleteModel(WhisperModelInfo model) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Model?'),
        content: Text('This will delete ${model.displayName} from local storage (${model.formattedSize}).'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      final customDir = ref.read(settingsProvider).customModelDirectory;
      await WhisperModelManager().deleteModel(model.id, customDirectory: customDir);
      ref.invalidate(whisperModelsProvider);
      ref.invalidate(diagnosticsProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final modelsAsync = ref.watch(whisperModelsProvider);
    final selectedModelId = ref.watch(settingsProvider.select((s) => s.selectedModelId));
    final diagAsync = ref.watch(diagnosticsProvider);
    final availRamMb = diagAsync.maybeWhen(data: (d) => d.availableRamMb, orElse: () => 0);
    final modelsBytes = diagAsync.maybeWhen(data: (d) => d.whisperModelsBytes, orElse: () => 0);

    return Scaffold(
      appBar: StudioAppBar(
        title: const Text('AI Speech Models'),
        actions: [
          TextButton.icon(
            onPressed: () => context.push('/language-packs'),
            icon: const Icon(Icons.translate_rounded, size: 18),
            label: const Text('Translation Packs'),
          ),
        ],
      ),
      body: modelsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(child: Text('Error: $err')),
        data: (models) {
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Icon(Icons.storage_rounded, color: theme.colorScheme.primary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('On-Device Model Storage', style: TextStyle(fontWeight: FontWeight.bold)),
                            Text(
                              'Used: ${DeviceDiagnostics.formatBytes(modelsBytes)} · '
                              '${availRamMb > 0 ? 'Free RAM: $availRamMb MB' : 'Resumable & SHA-256 verified'}',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              ...models.map((model) {
                final task = _tasks[model.id];
                final isDownloading = task != null &&
                    (task.state == ModelDownloadState.downloading ||
                        task.state == ModelDownloadState.verifying);
                final isPaused = task != null && task.state == ModelDownloadState.paused;
                final isFailed = task != null && task.state == ModelDownloadState.failed;
                final ramOk = model.isRamCompatible(availRamMb);

                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: model.isInstalled
                                      ? Colors.green.withAlpha(30)
                                      : theme.colorScheme.primaryContainer,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(
                                  model.isInstalled ? Icons.check_circle_rounded : Icons.psychology_rounded,
                                  color: model.isInstalled ? Colors.green : theme.colorScheme.primary,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      model.displayName,
                                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                                    ),
                                    Text(
                                      '${model.formattedSize} · ${model.quantization} · ${model.ramRequirement}',
                                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              Chip(
                                label: Text(model.supportedLanguages, style: const TextStyle(fontSize: 11)),
                                visualDensity: VisualDensity.compact,
                              ),
                              if (availRamMb > 0)
                                Chip(
                                  label: Text(
                                    ramOk ? 'RAM Compatible' : 'Low Free RAM Warning',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: ramOk ? Colors.green : Colors.orangeAccent,
                                    ),
                                  ),
                                  visualDensity: VisualDensity.compact,
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(model.description, style: theme.textTheme.bodyMedium),
                          const SizedBox(height: 12),
                          if (isDownloading) ...[
                            LinearProgressIndicator(value: task.progress > 0 ? task.progress : null),
                            const SizedBox(height: 8),
                            Text(
                              'Progress: ${(task.progress * 100).round()}% · '
                              'Downloaded: ${task.formattedDownloaded} / ${task.formattedTotal}',
                              style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                            ),
                            if (task.formattedSpeed != null || task.formattedEta != null) ...[
                              const SizedBox(height: 2),
                              Text(
                                [
                                  if (task.formattedSpeed != null) 'Speed: ${task.formattedSpeed}',
                                  if (task.formattedEta != null) task.formattedEta!,
                                ].join(' · '),
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.pause_rounded, size: 16),
                                  label: const Text('Pause'),
                                  onPressed: () => _pauseDownload(model.id),
                                ),
                                const SizedBox(width: 8),
                                TextButton(
                                  onPressed: () => _cancelDownload(model.id),
                                  child: const Text('Cancel', style: TextStyle(color: Colors.redAccent)),
                                ),
                              ],
                            ),
                          ] else if (isPaused) ...[
                            LinearProgressIndicator(value: task.progress),
                            const SizedBox(height: 6),
                            Text(task.statusMessage, style: theme.textTheme.bodySmall),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                FilledButton.icon(
                                  icon: const Icon(Icons.play_arrow_rounded, size: 16),
                                  label: const Text('Resume'),
                                  onPressed: () => _startOrResume(model),
                                ),
                                const SizedBox(width: 8),
                                TextButton(
                                  onPressed: () => _cancelDownload(model.id),
                                  child: const Text('Cancel', style: TextStyle(color: Colors.redAccent)),
                                ),
                              ],
                            ),
                          ] else if (isFailed) ...[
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
                                  onPressed: () => _startOrResume(model),
                                ),
                                const SizedBox(width: 8),
                                TextButton(
                                  onPressed: () => _cancelDownload(model.id),
                                  child: const Text('Discard'),
                                ),
                              ],
                            ),
                          ] else if (model.isInstalled) ...[
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    selectedModelId == model.id
                                        ? 'Active Default Model'
                                        : 'Installed & Verified',
                                    style: TextStyle(
                                      color: selectedModelId == model.id
                                          ? theme.colorScheme.primary
                                          : Colors.green,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                if (selectedModelId != model.id) ...[
                                  TextButton(
                                    onPressed: () => ref
                                        .read(settingsProvider.notifier)
                                        .setModelId(model.id),
                                    child: const Text('Set Default'),
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 18),
                                  label: const Text('Delete', style: TextStyle(color: Colors.redAccent)),
                                  onPressed: () => _deleteModel(model),
                                ),
                              ],
                            ),
                          ] else ...[
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                icon: const Icon(Icons.download_rounded),
                                label: Text('Download (${model.formattedSize})'),
                                onPressed: () => _startOrResume(model),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ],
          );
        },
      ),
    );
  }
}
