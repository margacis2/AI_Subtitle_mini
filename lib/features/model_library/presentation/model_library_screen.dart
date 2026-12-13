import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/platform/device_info_service.dart';
import '../../../domain/entities/whisper_model_info.dart';
import '../../../native/whisper/whisper_model_manager.dart';
import '../../providers.dart';

class ModelLibraryScreen extends ConsumerStatefulWidget {
  const ModelLibraryScreen({super.key});

  @override
  ConsumerState<ModelLibraryScreen> createState() => _ModelLibraryScreenState();
}

class _ModelLibraryScreenState extends ConsumerState<ModelLibraryScreen> {
  final Map<String, double> _downloadProgress = {};
  final Map<String, String> _downloadStatus = {};
  final Map<String, CancelToken> _cancelTokens = {};

  void _cancelDownload(String modelId) {
    _cancelTokens[modelId]?.cancel('Cancelled by user');
    _cancelTokens.remove(modelId);
    setState(() {
      _downloadProgress.remove(modelId);
      _downloadStatus.remove(modelId);
    });
  }

  Future<void> _startDownload(WhisperModelInfo model) async {
    final cancelToken = CancelToken();
    _cancelTokens[model.id] = cancelToken;
    final customDir = ref.read(settingsProvider).customModelDirectory;

    setState(() {
      _downloadProgress[model.id] = 0.01;
      _downloadStatus[model.id] = 'Starting download...';
    });

    try {
      await WhisperModelManager().downloadModel(
        model: model,
        cancelToken: cancelToken,
        customDirectory: customDir,
        onProgress: (p, s) {
          if (!mounted) return;
          setState(() {
            _downloadProgress[model.id] = p;
            _downloadStatus[model.id] = s;
          });
        },
      );

      ref.invalidate(whisperModelsProvider);
      ref.invalidate(diagnosticsProvider);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${model.displayName} installed and SHA-256 verified.')),
        );
      }
    } catch (e) {
      if (mounted && !cancelToken.isCancelled) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Download failed: $e')),
        );
      }
    } finally {
      _cancelTokens.remove(model.id);
      if (mounted) {
        setState(() {
          _downloadProgress.remove(model.id);
          _downloadStatus.remove(model.id);
        });
      }
    }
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
    final diagAsync = ref.watch(diagnosticsProvider);
    final availRamMb = diagAsync.maybeWhen(data: (d) => d.availableRamMb, orElse: () => 0);
    final modelsBytes = diagAsync.maybeWhen(data: (d) => d.whisperModelsBytes, orElse: () => 0);

    return Scaffold(
      appBar: AppBar(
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
                final isDownloading = _downloadProgress.containsKey(model.id);
                final progress = _downloadProgress[model.id] ?? 0.0;
                final statusText = _downloadStatus[model.id] ?? '';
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
                            LinearProgressIndicator(value: progress),
                            const SizedBox(height: 6),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(child: Text(statusText, style: theme.textTheme.bodySmall)),
                                TextButton(
                                  onPressed: () => _cancelDownload(model.id),
                                  child: const Text('Pause / Cancel', style: TextStyle(color: Colors.redAccent)),
                                ),
                              ],
                            ),
                          ] else if (model.isInstalled) ...[
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text(
                                  'Installed & Verified',
                                  style: TextStyle(color: Colors.green, fontWeight: FontWeight.w600),
                                ),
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
                                onPressed: () => _startDownload(model),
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
