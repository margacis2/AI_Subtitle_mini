import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../data/database/app_database.dart';
import '../../../data/serializers/ass_serializer.dart';
import '../../../data/serializers/srt_serializer.dart';
import '../../../data/serializers/txt_serializer.dart';
import '../../../data/serializers/vtt_serializer.dart';
import '../../../domain/entities/performance_profile.dart';
import '../../../domain/entities/processing_job.dart';
import '../../../domain/entities/project.dart';
import '../../../domain/entities/subtitle_cue.dart';
import '../../../native/media/media_inspector.dart';
import '../../providers.dart';

class NewProjectScreen extends ConsumerStatefulWidget {
  const NewProjectScreen({super.key});

  @override
  ConsumerState<NewProjectScreen> createState() => _NewProjectScreenState();
}

class _NewProjectScreenState extends ConsumerState<NewProjectScreen> {
  final TextEditingController _nameController = TextEditingController();
  final List<MediaMetadata> _selectedMediaList = [];
  String? _selectedSubtitlePath;

  String _sourceLanguage = 'auto';
  String? _targetLanguage;
  late String _selectedModel;
  late ExecutionMode _executionMode;
  late PerformanceProfile _profile;
  late SubtitleOutputMode _outputMode;
  bool _isLoading = false;
  bool _initializedDefaults = false;

  final List<Map<String, String>> _languages = [
    {'code': 'auto', 'name': 'Auto-detect Language'},
    {'code': 'en', 'name': 'English'},
    {'code': 'es', 'name': 'Spanish'},
    {'code': 'fr', 'name': 'French'},
    {'code': 'de', 'name': 'German'},
    {'code': 'ja', 'name': 'Japanese'},
    {'code': 'ko', 'name': 'Korean'},
    {'code': 'hi', 'name': 'Hindi'},
    {'code': 'ta', 'name': 'Tamil'},
    {'code': 'zh', 'name': 'Chinese'},
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initializedDefaults) {
      final settings = ref.read(settingsProvider);
      _selectedModel = settings.selectedModelId;
      _executionMode = settings.defaultExecutionMode;
      _profile = settings.performanceProfile;
      _outputMode = settings.defaultOutputMode;
      _initializedDefaults = true;
    }
  }

  Future<void> _pickMediaFiles() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['mp4', 'mkv', 'mov', 'avi', 'webm', 'mp3', 'wav', 'm4a', 'aac', 'flac', 'ogg'],
      );

      if (files.isEmpty) return;

      final List<MediaMetadata> inspected = [];
      for (final f in files) {
        if (f.path == null) continue;
        final meta = await MediaInspector().inspectMedia(f.path!);
        inspected.add(meta);
      }
      if (inspected.isEmpty) return;

      setState(() {
        _selectedMediaList
          ..clear()
          ..addAll(inspected);
        _selectedSubtitlePath = null;
        if (_nameController.text.isEmpty && inspected.length == 1) {
          _nameController.text = p.basenameWithoutExtension(inspected.first.filePath);
        }
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open file picker: $e')),
        );
      }
    }
  }

  Future<void> _pickSubtitleFile() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['srt', 'vtt', 'ass', 'ssa', 'txt'],
      );

      if (files.isNotEmpty && files.first.path != null) {
        final path = files.first.path!;
        setState(() {
          _selectedSubtitlePath = path;
          _selectedMediaList.clear();
          if (_nameController.text.isEmpty) {
            _nameController.text = p.basenameWithoutExtension(path);
          }
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open subtitle file: $e')),
        );
      }
    }
  }

  Future<void> _createProjectsAndQueue() async {
    if (_selectedMediaList.isEmpty && _selectedSubtitlePath == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select one or more video, audio, or subtitle files')),
      );
      return;
    }

    if (_selectedMediaList.length == 1 && _nameController.text.trim().isEmpty) {
      _nameController.text = p.basenameWithoutExtension(_selectedMediaList.first.filePath);
    }

    // Validate local model or active remote server before queuing
    if (_selectedMediaList.isNotEmpty) {
      if (_executionMode == ExecutionMode.local) {
        final models = await ref.read(whisperModelsProvider.future);
        final chosen = models.where((m) => m.id == _selectedModel).firstOrNull;
        if (chosen == null || !chosen.isInstalled) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Whisper ${_selectedModel.toUpperCase()} is not installed. Download it in AI Models first.'),
                action: SnackBarAction(
                  label: 'Models',
                  onPressed: () => context.push('/models'),
                ),
              ),
            );
          }
          return;
        }
      } else {
        final activeServer = await AppDatabase().getActiveServerConfig();
        if (activeServer == null) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: const Text('No active Cloud/Remote Server configured.'),
                action: SnackBarAction(
                  label: 'Configure',
                  onPressed: () => context.push('/cloud-server'),
                ),
              ),
            );
          }
          return;
        }
      }
    }

    setState(() => _isLoading = true);

    try {
      final db = AppDatabase();
      final now = DateTime.now();

      // Case 1: Subtitle File Direct Import
      if (_selectedSubtitlePath != null) {
        final projectId = const Uuid().v4();
        final name = _nameController.text.trim().isNotEmpty
            ? _nameController.text.trim()
            : p.basenameWithoutExtension(_selectedSubtitlePath!);
        final file = File(_selectedSubtitlePath!);
        var content = await file.readAsString();
        if (content.isNotEmpty && content.codeUnitAt(0) == 0xFEFF) {
          content = content.substring(1);
        }
        final ext = p.extension(_selectedSubtitlePath!).toLowerCase();
        List<SubtitleCue> parsedCues;
        if (ext == '.vtt') {
          parsedCues = VttSerializer.parse(content, projectId: projectId);
        } else if (ext == '.ass' || ext == '.ssa') {
          parsedCues = AssSerializer.parse(content, projectId: projectId);
        } else if (ext == '.txt') {
          parsedCues = TxtSerializer.parse(content, projectId: projectId);
        } else {
          parsedCues = SrtSerializer.parse(content, projectId: projectId);
        }

        final project = Project(
          id: projectId,
          name: name,
          createdAt: now,
          updatedAt: now,
          subtitleFilePath: _selectedSubtitlePath,
          sourceLanguage: _sourceLanguage == 'auto' ? 'en' : _sourceLanguage,
          targetLanguage: _targetLanguage,
          cueCount: parsedCues.length,
          selectedModel: _selectedModel,
          status: ProjectStatus.ready,
          executionMode: _executionMode,
          outputMode: _outputMode,
        );
        await ref.read(projectsProvider.notifier).addOrUpdateProject(project);
        await db.replaceCuesForProject(projectId, parsedCues);
        if (mounted) context.go('/editor/$projectId');
        return;
      }

      // Case 2: Single or Multi-file Media Batch Queue
      final List<ProcessingJob> createdJobs = [];
      int skippedDuplicates = 0;

      for (int i = 0; i < _selectedMediaList.length; i++) {
        final meta = _selectedMediaList[i];
        if (await db.hasActiveJobForInput(meta.filePath)) {
          skippedDuplicates++;
          continue;
        }

        final projectId = const Uuid().v4();
        final title = _selectedMediaList.length == 1 && _nameController.text.trim().isNotEmpty
            ? _nameController.text.trim()
            : p.basenameWithoutExtension(meta.filePath);

        final project = Project(
          id: projectId,
          name: title,
          createdAt: now,
          updatedAt: now,
          mediaPath: meta.filePath,
          sourceLanguage: _sourceLanguage,
          targetLanguage: _targetLanguage,
          durationMs: meta.durationMs,
          selectedModel: _selectedModel,
          status: ProjectStatus.created,
          executionMode: _executionMode,
          outputMode: _outputMode,
        );
        await ref.read(projectsProvider.notifier).addOrUpdateProject(project);

        createdJobs.add(ProcessingJob(
          id: const Uuid().v4(),
          projectId: projectId,
          title: title,
          stage: JobStage.queued,
          progress: 0.0,
          currentStep: 'Queued for ${_executionMode.displayName} processing',
          createdAt: now.add(Duration(milliseconds: i)),
          inputPath: meta.filePath,
          selectedModel: _selectedModel,
          priority: 100 + i * 10,
          executionMode: _executionMode,
          performanceProfile: _profile,
        ));
      }

      if (createdJobs.isNotEmpty) {
        await ref.read(jobsProvider.notifier).addBatchJobs(createdJobs);
      }

      if (mounted) {
        if (skippedDuplicates > 0) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Queued ${createdJobs.length} job(s). Skipped $skippedDuplicates duplicate active file(s).')),
          );
        }
        context.go('/batch-queue');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to create transcription job: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final modelsAsync = ref.watch(whisperModelsProvider);
    final installedModels = modelsAsync.maybeWhen(
      data: (list) => list.where((m) => m.isInstalled).toList(),
      orElse: () => const [],
    );

    return Scaffold(
      appBar: AppBar(title: const Text('New Transcription')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // 1. Media Selection
          Text('1. SELECT MEDIA OR SUBTITLE FILE', style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: _pickMediaFiles,
                  icon: const Icon(Icons.video_library_rounded),
                  label: const Text('Pick Video / Audio (Batch)'),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: _pickSubtitleFile,
                icon: const Icon(Icons.subtitles_outlined),
                label: const Text('Import Sub'),
              ),
            ],
          ),
          if (_selectedMediaList.isNotEmpty) ...[
            const SizedBox(height: 10),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_selectedMediaList.length} media file(s) selected',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    ..._selectedMediaList.map((m) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(
                            children: [
                              Icon(m.hasVideo ? Icons.movie_outlined : Icons.audiotrack_outlined, size: 18),
                              const SizedBox(width: 8),
                              Expanded(child: Text(m.fileName, maxLines: 1, overflow: TextOverflow.ellipsis)),
                              Text('${m.formattedDuration} · ${m.formattedFileSize}', style: theme.textTheme.bodySmall),
                            ],
                          ),
                        )),
                  ],
                ),
              ),
            ),
          ] else if (_selectedSubtitlePath != null) ...[
            const SizedBox(height: 10),
            Card(
              child: ListTile(
                leading: const Icon(Icons.description_outlined),
                title: Text(p.basename(_selectedSubtitlePath!)),
                subtitle: const Text('Direct subtitle import to editor'),
              ),
            ),
          ],
          const SizedBox(height: 16),

          if (_selectedMediaList.length <= 1) ...[
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Project Name',
                hintText: 'Defaults to filename if left blank',
              ),
            ),
            const SizedBox(height: 16),
          ],

          // 2. Execution Mode & Profile
          Text('2. AI ENGINE & PERFORMANCE', style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          SegmentedButton<ExecutionMode>(
            segments: const [
              ButtonSegment(value: ExecutionMode.local, label: Text('Local AI')),
              ButtonSegment(value: ExecutionMode.cloudApi, label: Text('Cloud API')),
              ButtonSegment(value: ExecutionMode.userHostedServer, label: Text('User Server')),
            ],
            selected: {_executionMode},
            onSelectionChanged: (s) => setState(() => _executionMode = s.first),
          ),
          if (_executionMode != ExecutionMode.local)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Remote mode sends extracted audio to your configured endpoint in Cloud & Server Settings.',
                style: theme.textTheme.bodySmall?.copyWith(color: Colors.amber),
              ),
            ),
          const SizedBox(height: 12),

          if (_executionMode == ExecutionMode.local) ...[
            if (installedModels.isEmpty)
              Card(
                color: Colors.amber.withAlpha(20),
                child: ListTile(
                  leading: const Icon(Icons.warning_amber_rounded, color: Colors.amber),
                  title: const Text('No Whisper Models Installed'),
                  subtitle: const Text('Download Tiny Q5_1 or Base Q5_1 (~31–57 MB) in AI Models.'),
                  trailing: FilledButton(
                    onPressed: () => context.push('/models'),
                    child: const Text('Get Models'),
                  ),
                ),
              )
            else
              DropdownButtonFormField<String>(
                initialValue: installedModels.any((m) => m.id == _selectedModel)
                    ? _selectedModel
                    : installedModels.first.id,
                decoration: const InputDecoration(labelText: 'Installed Whisper Model'),
                items: installedModels
                    .map((m) => DropdownMenuItem<String>(
                          value: m.id,
                          child: Text('${m.displayName} (${m.formattedSize})'),
                        ))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _selectedModel = v);
                },
              ),
            const SizedBox(height: 12),
            DropdownButtonFormField<PerformanceProfile>(
              initialValue: _profile,
              decoration: const InputDecoration(labelText: 'Performance Profile'),
              items: PerformanceProfile.values
                  .map((p) => DropdownMenuItem(value: p, child: Text(p.displayName)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _profile = v);
              },
            ),
          ],

          const SizedBox(height: 16),

          // 3. Language & Translation
          Text('3. LANGUAGE & TRANSLATION', style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _sourceLanguage,
            decoration: const InputDecoration(labelText: 'Spoken Audio Language'),
            items: _languages.map((l) => DropdownMenuItem(value: l['code'], child: Text(l['name']!))).toList(),
            onChanged: (v) {
              if (v != null) setState(() => _sourceLanguage = v);
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String?>(
            initialValue: _targetLanguage,
            decoration: const InputDecoration(labelText: 'Optional Subtitle Translation'),
            items: [
              const DropdownMenuItem<String?>(value: null, child: Text('None (Original Language Only)')),
              ..._languages
                  .where((l) => l['code'] != 'auto')
                  .map((l) => DropdownMenuItem<String?>(value: l['code'], child: Text('Translate to ${l['name']}'))),
            ],
            onChanged: (v) => setState(() => _targetLanguage = v),
          ),
          if (_targetLanguage != null) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<SubtitleOutputMode>(
              initialValue: _outputMode,
              decoration: const InputDecoration(labelText: 'Translation Display Mode'),
              items: SubtitleOutputMode.values
                  .map((m) => DropdownMenuItem(value: m, child: Text(m.displayName)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _outputMode = v);
              },
            ),
          ],

          const SizedBox(height: 24),
          SizedBox(
            height: 52,
            child: FilledButton.icon(
              onPressed: _isLoading ? null : _createProjectsAndQueue,
              icon: _isLoading
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.rocket_launch_rounded),
              label: Text(
                _selectedSubtitlePath != null
                    ? 'Import into Subtitle Editor'
                    : (_selectedMediaList.length > 1
                        ? 'Queue ${_selectedMediaList.length} Files'
                        : 'Start Transcription'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
