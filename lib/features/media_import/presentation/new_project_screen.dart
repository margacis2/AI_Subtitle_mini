import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../app/theme/app_tokens.dart';
import '../../../app/theme/liquid_glass_chrome.dart';
import '../../../data/database/app_database.dart';
import '../../../data/serializers/ass_serializer.dart';
import '../../../data/serializers/srt_serializer.dart';
import '../../../data/serializers/txt_serializer.dart';
import '../../../data/serializers/vtt_serializer.dart';
import '../../../domain/entities/performance_profile.dart';
import '../../../domain/entities/processing_job.dart';
import '../../../domain/entities/project.dart';
import '../../../domain/entities/subtitle_cue.dart';
import '../../../domain/services/language_catalogue_service.dart';
import '../../../native/media/media_inspector.dart';
import '../../providers.dart';
import '../../shared/widgets/language_picker_sheet.dart';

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
  final LanguageCatalogueService _langCatalogue = LanguageCatalogueService();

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
        ref.invalidate(whisperModelsProvider);
        final models = await ref.read(whisperModelsProvider.future);
        var chosen = models.where((m) => m.id == _selectedModel && m.isInstalled).firstOrNull;
        if (chosen == null) {
          final fallback = models.where((m) => m.isInstalled).firstOrNull;
          if (fallback != null) {
            chosen = fallback;
            _selectedModel = fallback.id;
          }
        }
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
        if (!mounted) return;
        final consented = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Remote Processing Consent'),
                content: Text(
                  'Your audio track (${_selectedMediaList.length} file(s)) will be uploaded to '
                  '"${activeServer.name}" (${activeServer.baseUrl}) for remote transcription.\n\n'
                  'Continue with remote upload?',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Upload & Process'),
                  ),
                ],
              ),
            ) ??
            false;
        if (!consented) return;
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
        if (mounted) context.push('/editor/$projectId');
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
        context.push('/batch-queue');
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

  Widget _buildStartButton() {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: FilledButton.icon(
        onPressed: _isLoading ? null : _createProjectsAndQueue,
        icon: _isLoading
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : const Icon(Icons.rocket_launch_rounded),
        label: Text(
          _selectedSubtitlePath != null
              ? 'Import into Subtitle Editor'
              : (_selectedMediaList.length > 1
                  ? 'Queue ${_selectedMediaList.length} Files'
                  : 'Start Transcription'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final pinStartButton =
        !keyboardOpen && MediaQuery.sizeOf(context).height >= 520;
    final modelsAsync = ref.watch(whisperModelsProvider);
    final installedModels = modelsAsync.maybeWhen(
      data: (list) => list.where((m) => m.isInstalled).toList(),
      orElse: () => const [],
    );

    return Scaffold(
      appBar: const StudioAppBar(title: Text('New Transcription')),
      body: Column(
        children: [
          Expanded(
            child: ListView(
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
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.warning_amber_rounded,
                        color: Colors.amber,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'No Whisper Models Installed',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Download Tiny Q5_1 or Base Q5_1 (~31–57 MB) in AI Models.',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () => context.push('/models'),
                        child: const Text('Get Models'),
                      ),
                    ],
                  ),
                ),
              )
            else ...[
              if (!installedModels.any((m) => m.id == _selectedModel))
                Builder(builder: (context) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && installedModels.isNotEmpty) {
                      setState(() => _selectedModel = installedModels.first.id);
                    }
                  });
                  return const SizedBox.shrink();
                }),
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
            ],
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
          const SectionHeader(title: '3. Speech & Translation Languages'),
          Builder(
            builder: (context) {
              final speechLangs = _langCatalogue.getSpeechLanguagesForModel(_selectedModel);
              final currentSource = _langCatalogue.findByCode(_sourceLanguage) ?? LanguageCatalogueService.autoDetect;
              final currentTarget = _targetLanguage != null ? _langCatalogue.findByCode(_targetLanguage!) : null;
              final hasServer = ref.watch(activeServerConfigProvider).maybeWhen(
                    data: (s) => s != null,
                    orElse: () => false,
                  );

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                      side: BorderSide(color: theme.dividerColor),
                    ),
                    leading: const Icon(Icons.record_voice_over_outlined),
                    title: const Text('Spoken Audio Language'),
                    subtitle: Text('${currentSource.name} (${currentSource.nativeName})'),
                    trailing: const Icon(Icons.expand_more_rounded),
                    onTap: () async {
                      final recents = await _langCatalogue.getRecentLanguages(isSource: true);
                      if (!context.mounted) return;
                      final picked = await showLanguagePickerSheet(
                        context: context,
                        title: 'Select Spoken Language (${speechLangs.length})',
                        languages: speechLangs,
                        selectedCode: _sourceLanguage,
                        recentCodes: recents,
                      );
                      if (picked != null && picked.code.isNotEmpty) {
                        await _langCatalogue.recordRecentLanguage(picked.code, isSource: true);
                        setState(() => _sourceLanguage = picked.code);
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                      side: BorderSide(color: theme.dividerColor),
                    ),
                    leading: const Icon(Icons.translate_rounded),
                    title: const Text('Target Translation Language'),
                    subtitle: Text(
                      currentTarget == null
                          ? 'None (Keep Original Language)'
                          : '${currentTarget.name} (${currentTarget.nativeName})',
                    ),
                    trailing: const Icon(Icons.expand_more_rounded),
                    onTap: () async {
                      final recents = await _langCatalogue.getRecentLanguages(isSource: false);
                      if (!context.mounted) return;
                      final picked = await showLanguagePickerSheet(
                        context: context,
                        title: 'Select Target Language',
                        languages: _langCatalogue.getTranslationLanguages(),
                        selectedCode: _targetLanguage,
                        recentCodes: recents,
                        allowNone: true,
                      );
                      if (picked != null) {
                        if (picked.code.isEmpty) {
                          setState(() => _targetLanguage = null);
                        } else {
                          await _langCatalogue.recordRecentLanguage(picked.code, isSource: false);
                          setState(() => _targetLanguage = picked.code);
                        }
                      }
                    },
                  ),
                  if (_targetLanguage != null) ...[
                    const SizedBox(height: 8),
                    FutureBuilder<TranslationPairResolution>(
                      future: _langCatalogue.resolveTranslationPair(
                        sourceCode: _sourceLanguage,
                        targetCode: _targetLanguage!,
                        hasRemoteServer: hasServer || _executionMode != ExecutionMode.local,
                      ),
                      builder: (context, snap) {
                        final res = snap.data;
                        if (res == null) return const SizedBox.shrink();
                        final ok = res.isImmediatelyRunnable;
                        return Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: (ok ? AppTokens.success : AppTokens.warning).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                ok ? Icons.check_circle_outline : Icons.info_outline,
                                size: 18,
                                color: ok ? AppTokens.success : AppTokens.warning,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(res.explanation, style: theme.textTheme.bodySmall),
                              ),
                              if (res.status == TranslationSupportStatus.localDownloadable)
                                TextButton(
                                  onPressed: () => context.push('/language-packs'),
                                  child: const Text('Get Pack'),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 10),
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
                ],
              );
            },
          ),

          if (!pinStartButton) ...[
            const SizedBox(height: 24),
            _buildStartButton(),
          ],
        ],
      ),
          ),
          if (pinStartButton)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: _buildStartButton(),
              ),
            ),
        ],
      ),
    );
  }
}
