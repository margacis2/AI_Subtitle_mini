import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../app/theme/app_tokens.dart';
import '../../../data/database/app_database.dart';
import '../../../data/serializers/ass_serializer.dart';
import '../../../data/serializers/srt_serializer.dart';
import '../../../data/serializers/txt_serializer.dart';
import '../../../data/serializers/vtt_serializer.dart';
import '../../../domain/entities/performance_profile.dart';
import '../../../domain/entities/project.dart';
import '../../../domain/entities/subtitle_cue.dart';
import '../../../domain/services/cloud_transcription_providers.dart';
import '../../providers.dart';

class ColabTranscriptionScreen extends ConsumerWidget {
  const ColabTranscriptionScreen({super.key});

  static const MethodChannel _hwChannel =
      MethodChannel('com.aisubtitle.ai_sub_mini/hardware');

  Future<void> _openExternalUrl(BuildContext context, String url) async {
    try {
      if (Platform.isAndroid) {
        await _hwChannel.invokeMethod('openExternalUrl', {'url': url});
      } else if (Platform.isWindows) {
        await Process.run('cmd', ['/c', 'start', '', url]);
      } else if (Platform.isLinux) {
        await Process.run('xdg-open', [url]);
      } else if (Platform.isMacOS) {
        await Process.run('open', [url]);
      }
    } catch (e) {
      if (context.mounted) {
        await Clipboard.setData(ClipboardData(text: url));
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not launch browser ($e). URL copied to clipboard.')),
          );
        }
      }
    }
  }

  Future<void> _copyUrl(BuildContext context, String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('URL copied to clipboard')),
      );
    }
  }

  Future<void> _importSubtitle(BuildContext context, WidgetRef ref) async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['srt', 'vtt', 'ass', 'ssa', 'txt'],
      );
      if (files.isEmpty || files.first.path == null) return;

      final filePath = files.first.path!;
      final file = File(filePath);
      var content = await file.readAsString();
      if (content.isNotEmpty && content.codeUnitAt(0) == 0xFEFF) {
        content = content.substring(1);
      }

      final projectId = const Uuid().v4();
      final ext = p.extension(filePath).toLowerCase();
      final List<SubtitleCue> parsed;
      if (ext == '.vtt') {
        parsed = VttSerializer.parse(content, projectId: projectId);
      } else if (ext == '.ass' || ext == '.ssa') {
        parsed = AssSerializer.parse(content, projectId: projectId);
      } else if (ext == '.txt') {
        parsed = TxtSerializer.parse(content, projectId: projectId);
      } else {
        parsed = SrtSerializer.parse(content, projectId: projectId);
      }

      if (parsed.isEmpty) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No valid subtitle cues found in the selected file.')),
          );
        }
        return;
      }

      final now = DateTime.now();
      final name = p.basenameWithoutExtension(filePath);
      final project = Project(
        id: projectId,
        name: name,
        createdAt: now,
        updatedAt: now,
        subtitleFilePath: filePath,
        sourceLanguage: 'auto',
        cueCount: parsed.length,
        selectedModel: 'cloud-import',
        status: ProjectStatus.ready,
        executionMode: ExecutionMode.cloudApi,
        outputMode: SubtitleOutputMode.translatedOnly,
      );

      await ref.read(projectsProvider.notifier).addOrUpdateProject(project);
      await AppDatabase().replaceCuesForProject(projectId, parsed);

      if (context.mounted) {
        context.push('/editor/$projectId');
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Subtitle import failed: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Cloud & Browser Transcription'),
        actions: [
          FilledButton.tonalIcon(
            onPressed: () => _importSubtitle(context, ref),
            icon: const Icon(Icons.file_open_outlined, size: 18),
            label: const Text('Import SRT/VTT'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: DesktopResponsiveBody(
        child: ListView(
          padding: const EdgeInsets.all(AppTokens.space16),
          children: [
            Card(
              color: theme.colorScheme.primaryContainer.withValues(alpha: 0.4),
              child: Padding(
                padding: const EdgeInsets.all(AppTokens.space16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.cloud_queue_rounded, color: theme.colorScheme.primary),
                        const SizedBox(width: AppTokens.space8),
                        Expanded(
                          child: Text(
                            'External Cloud Notebooks & Browser Tools',
                            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppTokens.space8),
                    Text(
                      'When your device cannot efficiently run larger Whisper models locally, launch a notebook or browser-based Whisper tool externally, download the generated .srt or .vtt file, and import it back here for editing and translation.',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () => _importSubtitle(context, ref),
                        icon: const Icon(Icons.subtitles_outlined),
                        label: const Text('Import Downloaded SRT / VTT Subtitle'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppTokens.space20),
            const SectionHeader(title: 'Available Transcription Providers'),
            ...CloudTranscriptionProvider.registry.map((provider) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(AppTokens.space16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              provider.type == CloudProviderType.notebookCloud
                                  ? Icons.terminal_rounded
                                  : Icons.public_rounded,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    provider.name,
                                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                                  ),
                                  Text(
                                    provider.processingMethod,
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
                          children: provider.labels
                              .map((lbl) => Chip(
                                    label: Text(lbl, style: const TextStyle(fontSize: 11)),
                                    visualDensity: VisualDensity.compact,
                                  ))
                              .toList(),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Formats: ${provider.supportedOutputFormats} · Inputs: ${provider.supportedInputTypes}',
                          style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 4),
                        Text('Limits: ${provider.freeTierLimitations}', style: theme.textTheme.bodySmall),
                        const SizedBox(height: 4),
                        Text('Privacy: ${provider.privacyDescription}', style: theme.textTheme.bodySmall),
                        const SizedBox(height: 8),
                        Text(provider.instructions, style: theme.textTheme.bodySmall),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: () => _openExternalUrl(context, provider.officialUrl),
                                icon: const Icon(Icons.open_in_browser_rounded, size: 18),
                                label: Text(
                                  provider.type == CloudProviderType.notebookCloud
                                      ? 'Open in Browser'
                                      : 'Open Website',
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton.outlined(
                              tooltip: 'Copy URL',
                              onPressed: () => _copyUrl(context, provider.officialUrl),
                              icon: const Icon(Icons.copy_rounded, size: 18),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}
