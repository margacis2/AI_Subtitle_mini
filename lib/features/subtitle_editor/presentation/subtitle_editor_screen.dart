import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';
import 'widgets/studio_video_player.dart';

import '../../../app/theme/liquid_glass_chrome.dart';
import '../../../core/utilities/timestamp_utils.dart';
import '../../../data/database/app_database.dart';
import '../../../domain/entities/performance_profile.dart';
import '../../../domain/entities/processing_job.dart';
import '../../../domain/entities/project.dart';
import '../../../domain/entities/subtitle_cue.dart';
import '../../../domain/entities/subtitle_style.dart';
import '../../../domain/services/background_translation_service.dart';
import '../../../domain/services/free_online_translation_service.dart';
import '../../../domain/services/job_scheduler.dart';
import '../../../domain/services/language_catalogue_service.dart';
import '../../../domain/services/subtitle_export_service.dart';
import '../../../domain/services/translation_pack_manager.dart';
import '../../../native/translation/onnx_translation_engine.dart';
import '../../providers.dart';
import '../../shared/widgets/language_picker_sheet.dart';

class SubtitleEditorScreen extends ConsumerStatefulWidget {
  final String projectId;
  final List<SubtitleCue>? initialCues;
  final Project? initialProject;

  const SubtitleEditorScreen({
    super.key,
    required this.projectId,
    this.initialCues,
    this.initialProject,
  });

  @override
  ConsumerState<SubtitleEditorScreen> createState() => _SubtitleEditorScreenState();
}

class _SubtitleEditorScreenState extends ConsumerState<SubtitleEditorScreen> {
  final AppDatabase _db = AppDatabase();
  Project? _project;
  List<SubtitleCue> _cues = [];
  bool _isLoading = true;

  VideoPlayerController? _videoController;
  bool _isVideoInitializing = false;
  String? _videoErrorMessage;
  SubtitleStyle _style = const SubtitleStyle();
  final ValueNotifier<int> _playheadMs = ValueNotifier<int>(0);
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _cueScrollController = ScrollController();

  bool _autoScrollEnabled = true;
  bool _isFullscreen = false;
  int? _lastActiveCueIndex;
  int? _highlightedCueIndex;

  StreamSubscription<ProjectCuesEvent>? _cuesSub;
  StreamSubscription<ProcessingJob>? _jobSub;

  final List<List<SubtitleCue>> _undoStack = [];
  final List<List<SubtitleCue>> _redoStack = [];

  void _recordHistory() {
    _undoStack.add(_cues.map((c) => c.copyWith()).toList());
    if (_undoStack.length > 50) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    _redoStack.add(_cues.map((c) => c.copyWith()).toList());
    final previous = _undoStack.removeLast();
    setState(() {
      _cues = previous;
    });
    _saveCues(record: false);
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    _undoStack.add(_cues.map((c) => c.copyWith()).toList());
    final next = _redoStack.removeLast();
    setState(() {
      _cues = next;
    });
    _saveCues(record: false);
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialCues != null) {
      _cues = List.from(widget.initialCues!);
      _project = widget.initialProject;
      _isLoading = false;
      if (_project?.mediaPath != null && _project!.mediaPath!.isNotEmpty) {
        _initVideoPlayer(_project!.mediaPath!);
      }
    } else {
      _loadProjectAndCues();
    }

    _cuesSub = JobScheduler().cuesStream.listen((event) {
      if (event.projectId == widget.projectId && mounted) {
        setState(() {
          _cues = List.from(event.cues);
          _isLoading = false;
        });
      }
    });

    _jobSub = JobScheduler().jobStream.listen((job) {
      if (job.projectId == widget.projectId && mounted) {
        if (job.stage == JobStage.completed || job.stage == JobStage.formatting) {
          _loadProjectAndCues();
        }
      }
    });
  }

  Future<void> _loadProjectAndCues() async {
    setState(() => _isLoading = true);
    final p = await _db.getProject(widget.projectId);
    final list = await _db.getCuesForProject(widget.projectId);

    if (mounted) {
      setState(() {
        _project = p;
        _cues = list;
        _isLoading = false;
      });
    }

    if (p?.mediaPath != null && p!.mediaPath!.isNotEmpty) {
      _initVideoPlayer(p.mediaPath!);
    }
  }

  Future<void> _initVideoPlayer(String path) async {
    final old = _videoController;
    _videoController = null;
    old?.removeListener(_onVideoTick);
    await old?.dispose();

    final isContentUri = path.startsWith('content://');
    if (!isContentUri && !File(path).existsSync()) {
      if (mounted) {
        setState(() {
          _isVideoInitializing = false;
          _videoErrorMessage = 'Media file not found at path';
        });
      }
      return;
    }

    if (mounted) {
      setState(() {
        _isVideoInitializing = true;
        _videoErrorMessage = null;
      });
    }

    final controller = isContentUri
        ? VideoPlayerController.contentUri(Uri.parse(path))
        : VideoPlayerController.file(File(path));

    try {
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      controller.addListener(_onVideoTick);
      setState(() {
        _videoController = controller;
        _isVideoInitializing = false;
        _videoErrorMessage = null;
      });
    } catch (e) {
      await controller.dispose();
      if (mounted) {
        setState(() {
          _isVideoInitializing = false;
          _videoErrorMessage = 'Playback error: $e';
        });
      }
    }
  }

  void _toggleFullscreen() {
    final next = !_isFullscreen;
    setState(() => _isFullscreen = next);
    if (next) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  void _onVideoTick() {
    if (_videoController != null && mounted) {
      final pos = _videoController!.value.position.inMilliseconds;
      if ((pos - _playheadMs.value).abs() > 80) {
        _playheadMs.value = pos;
        final active = _activeCueAt(pos);
        final activeIdx = active?.cueIndex;
        if (activeIdx != _highlightedCueIndex) {
          _highlightedCueIndex = activeIdx;
        }
        _syncScrollWithVideo(pos);
      }
    }
  }

  void _syncScrollWithVideo(int posMs) {
    if (!_autoScrollEnabled || !_cueScrollController.hasClients) return;

    final filtered = _filteredCues;
    final activeIndex = filtered.indexWhere((c) => posMs >= c.startMs && posMs <= c.endMs);
    if (activeIndex != -1 && activeIndex != _lastActiveCueIndex) {
      _lastActiveCueIndex = activeIndex;
      // Estimate item height for smooth centering: ~88px
      final targetOffset = (activeIndex * 88.0 - 100.0).clamp(
        0.0,
        _cueScrollController.position.maxScrollExtent,
      );
      _cueScrollController.animateTo(
        targetOffset,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  }

  List<SubtitleCue> get _filteredCues {
    if (_searchQuery.isEmpty) return _cues;
    return _cues.where((c) => c.text.toLowerCase().contains(_searchQuery.toLowerCase())).toList();
  }

  SubtitleCue? _activeCueAt(int posMs) {
    for (final c in _cues) {
      if (posMs >= c.startMs && posMs <= c.endMs) {
        return c;
      }
    }
    return null;
  }

  Future<void> _saveCues({bool record = false}) async {
    if (record) _recordHistory();
    await _db.replaceCuesForProject(widget.projectId, _cues);
    ref.read(projectsProvider.notifier).loadProjects();
  }

  void _addNewCue() {
    _recordHistory();
    final lastEnd = _cues.isNotEmpty ? _cues.last.endMs + 200 : 0;
    final newCue = SubtitleCue(
      projectId: widget.projectId,
      cueIndex: _cues.length + 1,
      startMs: lastEnd,
      endMs: lastEnd + 3000,
      text: 'New subtitle cue text',
    );
    setState(() {
      _cues.add(newCue);
    });
    _saveCues();

    // Scroll to new cue
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_cueScrollController.hasClients) {
        _cueScrollController.animateTo(
          _cueScrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _splitCue(int index) {
    if (index < 0 || index >= _cues.length) return;
    _recordHistory();
    final cue = _cues[index];
    final midMs = cue.startMs + (cue.endMs - cue.startMs) ~/ 2;

    final words = cue.text.split(' ');
    String part1 = cue.text;
    String part2 = '...';
    if (words.length > 1) {
      final mid = (words.length / 2).ceil();
      part1 = words.sublist(0, mid).join(' ');
      part2 = words.sublist(mid).join(' ');
    }

    final cue1 = cue.copyWith(endMs: midMs, text: part1);
    final cue2 = SubtitleCue(
      projectId: cue.projectId,
      cueIndex: cue.cueIndex + 1,
      startMs: midMs,
      endMs: cue.endMs,
      text: part2,
    );

    setState(() {
      _cues[index] = cue1;
      _cues.insert(index + 1, cue2);
      for (int i = 0; i < _cues.length; i++) {
        _cues[i] = _cues[i].copyWith(cueIndex: i + 1);
      }
    });
    _saveCues();
  }

  void _mergeWithNextCue(int index) {
    if (index < 0 || index >= _cues.length - 1) return;
    _recordHistory();
    final current = _cues[index];
    final next = _cues[index + 1];

    final merged = current.copyWith(
      endMs: next.endMs,
      text: '${current.text} ${next.text}'.trim(),
    );

    setState(() {
      _cues[index] = merged;
      _cues.removeAt(index + 1);
      for (int i = 0; i < _cues.length; i++) {
        _cues[i] = _cues[i].copyWith(cueIndex: i + 1);
      }
    });
    _saveCues();
  }

  void _editCueDialog(SubtitleCue cue, int index) {
    final textCtrl = TextEditingController(text: cue.text);
    final startCtrl = TextEditingController(text: TimestampUtils.formatSrt(cue.startMs));
    final endCtrl = TextEditingController(text: TimestampUtils.formatSrt(cue.endMs));

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit Cue #${cue.cueIndex}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: textCtrl,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'Subtitle Text', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: startCtrl,
                      decoration: const InputDecoration(labelText: 'Start Time (HH:mm:ss,SSS)', border: OutlineInputBorder()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: endCtrl,
                      decoration: const InputDecoration(labelText: 'End Time (HH:mm:ss,SSS)', border: OutlineInputBorder()),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _recordHistory();
              setState(() {
                _cues.removeAt(index);
                for (int i = 0; i < _cues.length; i++) {
                  _cues[i] = _cues[i].copyWith(cueIndex: i + 1);
                }
              });
              _saveCues();
            },
            child: const Text('Delete Cue', style: TextStyle(color: Colors.redAccent)),
          ),
          FilledButton(
            onPressed: () {
              final newStart = TimestampUtils.parseSrt(startCtrl.text);
              final newEnd = TimestampUtils.parseSrt(endCtrl.text);
              _recordHistory();
              setState(() {
                _cues[index] = cue.copyWith(
                  text: textCtrl.text.trim(),
                  startMs: newStart,
                  endMs: newEnd,
                );
              });
              _saveCues();
              Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _shiftTimesDialog() {
    final shiftCtrl = TextEditingController(text: '500');
    bool shiftForward = true;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Shift Timestamps'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Adjust timing of all cues simultaneously:'),
              const SizedBox(height: 12),
              TextField(
                controller: shiftCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Milliseconds (ms)', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  ChoiceChip(
                    label: const Text('+ Forward (+ms)'),
                    selected: shiftForward,
                    onSelected: (val) => setDialogState(() => shiftForward = true),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('- Backward (-ms)'),
                    selected: !shiftForward,
                    onSelected: (val) => setDialogState(() => shiftForward = false),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                final ms = int.tryParse(shiftCtrl.text) ?? 0;
                final delta = shiftForward ? ms : -ms;
                _recordHistory();
                setState(() {
                  _cues = _cues.map((c) {
                    return c.copyWith(
                      startMs: (c.startMs + delta).clamp(0, 86400000),
                      endMs: (c.endMs + delta).clamp(0, 86400000),
                    );
                  }).toList();
                });
                _saveCues();
                Navigator.pop(ctx);
              },
              child: const Text('Apply Shift'),
            ),
          ],
        ),
      ),
    );
  }

  void _openStyleSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setSheetState) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
            left: 20,
            right: 20,
            top: 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Subtitle Styling Controls', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                ],
              ),
              const SizedBox(height: 12),
              Text('Font Size: ${_style.fontSize.toInt()} pt'),
              Slider(
                value: _style.fontSize,
                min: 12,
                max: 36,
                divisions: 24,
                onChanged: (val) {
                  setSheetState(() => _style = _style.copyWith(fontSize: val));
                  setState(() {});
                },
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  FilterChip(
                    label: const Text('Bold'),
                    selected: _style.isBold,
                    onSelected: (val) {
                      setSheetState(() => _style = _style.copyWith(isBold: val));
                      setState(() {});
                    },
                  ),
                  const SizedBox(width: 8),
                  FilterChip(
                    label: const Text('Italic'),
                    selected: _style.isItalic,
                    onSelected: (val) {
                      setSheetState(() => _style = _style.copyWith(isItalic: val));
                      setState(() {});
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text('Alignment:'),
              Wrap(
                spacing: 8,
                children: SubtitleAlignment.values.map((align) {
                  return ChoiceChip(
                    label: Text(align.displayName),
                    selected: _style.alignment == align,
                    onSelected: (sel) {
                      if (sel) {
                        setSheetState(() => _style = _style.copyWith(alignment: align));
                        setState(() {});
                      }
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _exportSubtitles(
    String format, {
    SubtitleOutputMode? outputMode,
    String? customFileName,
  }) async {
    try {
      final settings = ref.read(settingsProvider);
      final result = await SubtitleExportService.exportToFile(
        projectName: _project?.name ?? 'Subtitles',
        cues: _cues,
        format: format,
        style: _style,
        outputMode: outputMode ?? settings.defaultOutputMode,
        customFileName: customFileName,
        saveToPublicDownloads: settings.exportToPublicDownloads,
        customTreeUri: settings.customExportDirectoryUri,
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Exported ${result.cueCount} cues (${result.format}, ${result.byteLength} B) to:\n${result.pathOrUri}'),
            duration: const Duration(seconds: 5),
            action: SnackBarAction(label: 'OK', onPressed: () {}),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export failed: $e')),
        );
      }
    }
  }

  void _openExportDialog() {
    final settings = ref.read(settingsProvider);
    String fmt = settings.defaultExportFormat;
    SubtitleOutputMode outMode = settings.defaultOutputMode;
    final nameCtrl = TextEditingController(text: _project?.name ?? 'subtitles');

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Export Subtitles'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Filename (without extension)'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: fmt,
                  decoration: const InputDecoration(labelText: 'Format'),
                  items: const [
                    DropdownMenuItem(value: 'srt', child: Text('SubRip (.srt)')),
                    DropdownMenuItem(value: 'vtt', child: Text('WebVTT (.vtt)')),
                    DropdownMenuItem(value: 'ass', child: Text('Advanced SSA (.ass)')),
                    DropdownMenuItem(value: 'txt', child: Text('Plain Transcript (.txt)')),
                  ],
                  onChanged: (v) {
                    if (v != null) setDlg(() => fmt = v);
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<SubtitleOutputMode>(
                  initialValue: outMode,
                  decoration: const InputDecoration(labelText: 'Language Content'),
                  items: SubtitleOutputMode.values
                      .map((m) => DropdownMenuItem(value: m, child: Text(m.displayName)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDlg(() => outMode = v);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton.icon(
              icon: const Icon(Icons.download_rounded, size: 18),
              label: const Text('Export'),
              onPressed: () {
                Navigator.pop(ctx);
                _exportSubtitles(fmt, outputMode: outMode, customFileName: nameCtrl.text.trim());
              },
            ),
          ],
        ),
      ),
    );
  }

  void _openSearchReplaceDialog() {
    final findCtrl = TextEditingController(text: _searchQuery);
    final replaceCtrl = TextEditingController();
    bool caseSensitive = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Search & Replace'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: findCtrl,
                decoration: const InputDecoration(labelText: 'Find text'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: replaceCtrl,
                decoration: const InputDecoration(labelText: 'Replace with'),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Case sensitive'),
                value: caseSensitive,
                onChanged: (v) => setDlg(() => caseSensitive = v ?? false),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                final query = findCtrl.text;
                if (query.isEmpty) return;
                final pattern = RegExp(RegExp.escape(query), caseSensitive: caseSensitive);
                int replacedCount = 0;
                _recordHistory();
                setState(() {
                  _cues = _cues.map((c) {
                    if (pattern.hasMatch(c.text)) {
                      replacedCount++;
                      return c.copyWith(text: c.text.replaceAll(pattern, replaceCtrl.text));
                    }
                    return c;
                  }).toList();
                });
                _saveCues();
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Updated $replacedCount subtitle cue(s).')),
                );
              },
              child: const Text('Replace All'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    if (_isFullscreen) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    _cuesSub?.cancel();
    _jobSub?.cancel();
    _videoController?.removeListener(_onVideoTick);
    _videoController?.dispose();
    _playheadMs.dispose();
    _searchController.dispose();
    _cueScrollController.dispose();
    super.dispose();
  }

  void _openTranslateSheet() async {
    final packs = await TranslationPackManager().getPacksWithStatus();
    final installedPacks = packs.where((p) => p.isInstalled && p.localPath != null).toList();

    if (!mounted) return;

    bool useOnlineFree = installedPacks.isEmpty;
    String selectedPackId = installedPacks.isNotEmpty ? installedPacks.first.id : '';
    String onlineTargetCode = _project?.targetLanguage?.isNotEmpty == true
        ? _project!.targetLanguage!
        : 'ta';
    String offlineSourceCode = (_project?.sourceLanguage != null &&
            OnnxTranslationEngine.nllbLangCodes.containsKey(_project!.sourceLanguage))
        ? _project!.sourceLanguage
        : 'en';
    String offlineTargetCode = (_project?.targetLanguage != null &&
            OnnxTranslationEngine.nllbLangCodes.containsKey(_project!.targetLanguage))
        ? _project!.targetLanguage!
        : 'ta';
    bool isTranslating = false;
    bool cancelled = false;
    double progress = 0.0;
    String status = '';
    BackgroundTranslationHandle? handle;

    showModalBottomSheet(
      context: context,
      isDismissible: !isTranslating,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setSheetState) {
          final langSvc = LanguageCatalogueService();
          final nllbSupportedEntries = langSvc
              .getTranslationLanguages()
              .where((l) => OnnxTranslationEngine.nllbLangCodes.containsKey(l.code))
              .toList();
          final targetEntry = langSvc.findByCode(onlineTargetCode) ??
              const LanguageEntry(code: 'ta', name: 'Tamil', nativeName: 'தமிழ்');
          final offlineSrcEntry = langSvc.findByCode(offlineSourceCode) ??
              const LanguageEntry(code: 'en', name: 'English', nativeName: 'English');
          final offlineTgtEntry = langSvc.findByCode(offlineTargetCode) ??
              const LanguageEntry(code: 'ta', name: 'Tamil', nativeName: 'தமிழ்');
          final pack = installedPacks.isNotEmpty
              ? installedPacks.firstWhere((p) => p.id == selectedPackId, orElse: () => installedPacks.first)
              : null;
          final isMultilingualPack = pack != null &&
              (pack.sourceLang == 'multi' || pack.id == 'nllb-200-600m');
          final effectiveOfflineSrc = isMultilingualPack ? offlineSourceCode : (pack?.sourceLang ?? 'en');
          final effectiveOfflineTgt = isMultilingualPack ? offlineTargetCode : (pack?.targetLang ?? 'en');
          final canStartOffline = pack != null &&
              (!isMultilingualPack || (effectiveOfflineSrc != effectiveOfflineTgt));

          return SingleChildScrollView(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
              left: 20,
              right: 20,
              top: 20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Translate Subtitles',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: isTranslating ? null : () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SegmentedButton<bool>(
                  segments: [
                    const ButtonSegment(
                      value: true,
                      icon: Icon(Icons.public_rounded, size: 16),
                      label: Text('Free Online'),
                    ),
                    ButtonSegment(
                      value: false,
                      enabled: installedPacks.isNotEmpty,
                      icon: const Icon(Icons.offline_bolt_outlined, size: 16),
                      label: Text(installedPacks.isEmpty ? 'Offline (0)' : 'Offline Pack'),
                    ),
                  ],
                  selected: {useOnlineFree},
                  onSelectionChanged: isTranslating
                      ? null
                      : (s) => setSheetState(() => useOnlineFree = s.first),
                ),
                const SizedBox(height: 14),
                if (useOnlineFree) ...[
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: Theme.of(context).dividerColor),
                    ),
                    leading: const Icon(Icons.translate_rounded),
                    title: const Text('Target Language'),
                    subtitle: Text('${targetEntry.name} (${targetEntry.nativeName})'),
                    trailing: const Icon(Icons.expand_more_rounded),
                    onTap: isTranslating
                        ? null
                        : () async {
                            final picked = await showLanguagePickerSheet(
                              context: context,
                              title: 'Select Target Language',
                              languages: langSvc.getTranslationLanguages(),
                              selectedCode: onlineTargetCode,
                            );
                            if (picked != null && picked.code.isNotEmpty) {
                              setSheetState(() => onlineTargetCode = picked.code);
                            }
                          },
                  ),
                ] else if (pack != null) ...[
                  DropdownButtonFormField<String>(
                    initialValue: selectedPackId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Installed Offline Pack',
                      border: OutlineInputBorder(),
                      contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    ),
                    items: installedPacks
                        .map((p) => DropdownMenuItem(value: p.id, child: Text(p.displayName, overflow: TextOverflow.ellipsis)))
                        .toList(),
                    onChanged: isTranslating
                        ? null
                        : (val) {
                            if (val != null) setSheetState(() => selectedPackId = val);
                          },
                  ),
                  const SizedBox(height: 12),
                  if (isMultilingualPack) ...[
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: Theme.of(context).dividerColor),
                      ),
                      leading: const Icon(Icons.record_voice_over_outlined),
                      title: const Text('Source Language'),
                      subtitle: Text('${offlineSrcEntry.name} (${offlineSrcEntry.nativeName}) · ${offlineSrcEntry.code.toUpperCase()}'),
                      trailing: const Icon(Icons.expand_more_rounded),
                      onTap: isTranslating
                          ? null
                          : () async {
                              final picked = await showLanguagePickerSheet(
                                context: context,
                                title: 'NLLB-200 Source Language (${nllbSupportedEntries.length})',
                                languages: nllbSupportedEntries,
                                selectedCode: offlineSourceCode,
                              );
                              if (picked != null && picked.code.isNotEmpty) {
                                setSheetState(() => offlineSourceCode = picked.code);
                              }
                            },
                    ),
                    const SizedBox(height: 10),
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: Theme.of(context).dividerColor),
                      ),
                      leading: const Icon(Icons.translate_rounded),
                      title: const Text('Target Language'),
                      subtitle: Text('${offlineTgtEntry.name} (${offlineTgtEntry.nativeName}) · ${offlineTgtEntry.code.toUpperCase()}'),
                      trailing: const Icon(Icons.expand_more_rounded),
                      onTap: isTranslating
                          ? null
                          : () async {
                              final picked = await showLanguagePickerSheet(
                                context: context,
                                title: 'NLLB-200 Target Language (${nllbSupportedEntries.length})',
                                languages: nllbSupportedEntries,
                                selectedCode: offlineTargetCode,
                              );
                              if (picked != null && picked.code.isNotEmpty) {
                                setSheetState(() => offlineTargetCode = picked.code);
                              }
                            },
                    ),
                    if (effectiveOfflineSrc == effectiveOfflineTgt)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          'Source and target language must be different.',
                          style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.error),
                        ),
                      ),
                  ] else ...[
                    Text(
                      'Language pair: ${pack.sourceLang.toUpperCase()} → ${pack.targetLang.toUpperCase()}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ],
                const SizedBox(height: 16),
                if (isTranslating) ...[
                  LinearProgressIndicator(value: progress > 0 ? progress : null),
                  const SizedBox(height: 8),
                  Text(status, style: const TextStyle(fontSize: 12, color: Colors.grey)),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () {
                      cancelled = true;
                      handle?.cancel();
                      setSheetState(() => isTranslating = false);
                    },
                    icon: const Icon(Icons.cancel_outlined, color: Colors.redAccent),
                    label: const Text('Cancel Translation', style: TextStyle(color: Colors.redAccent)),
                  ),
                ] else ...[
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      icon: const Icon(Icons.translate_rounded),
                      label: Text(
                        useOnlineFree
                            ? 'Translate ${_cues.length} Cues Online (${onlineTargetCode.toUpperCase()})'
                            : 'Translate ${_cues.length} Cues (${effectiveOfflineSrc.toUpperCase()} → ${effectiveOfflineTgt.toUpperCase()})',
                      ),
                      onPressed: (_cues.isEmpty || (!useOnlineFree && !canStartOffline))
                          ? null
                          : () async {
                              if (useOnlineFree) {
                                final onlineSvc = FreeOnlineTranslationService();
                                final accepted = await onlineSvc.hasAcceptedPrivacyNotice();
                                if (!accepted && ctx.mounted) {
                                  final ok = await showDialog<bool>(
                                        context: ctx,
                                        builder: (dCtx) => AlertDialog(
                                          title: const Text('Online Translation Privacy Notice'),
                                          content: const Text(
                                            'Free online translation sends ONLY your subtitle text lines to the selected public translation service.\n\n'
                                            'Your video and audio files are NEVER uploaded.',
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () => Navigator.pop(dCtx, false),
                                              child: const Text('Cancel'),
                                            ),
                                            FilledButton(
                                              onPressed: () => Navigator.pop(dCtx, true),
                                              child: const Text('Continue'),
                                            ),
                                          ],
                                        ),
                                      ) ??
                                      false;
                                  if (!ok) return;
                                  await onlineSvc.markPrivacyNoticeAccepted();
                                }
                              }
                              cancelled = false;
                              setSheetState(() {
                                isTranslating = true;
                                progress = 0.0;
                                status = useOnlineFree
                                    ? 'Connecting to free online translator...'
                                    : 'Starting background neural translation...';
                              });

                              if (useOnlineFree) {
                                try {
                                  final srcLang = _project?.sourceLanguage ?? 'auto';
                                  final translated = await FreeOnlineTranslationService().translateCues(
                                    cues: _cues,
                                    sourceLang: srcLang,
                                    targetLang: onlineTargetCode,
                                    preserveAnnotations: true,
                                    outputMode: _project?.outputMode ?? SubtitleOutputMode.translatedOnly,
                                    isCancelled: () => cancelled,
                                    onProgress: (p, s) {
                                      if (ctx.mounted) {
                                        setSheetState(() {
                                          progress = p;
                                          status = s;
                                        });
                                      }
                                    },
                                  );
                                  if (mounted && !cancelled) {
                                    setState(() => _cues = translated);
                                    _saveCues(record: true);
                                    if (ctx.mounted) Navigator.pop(ctx);
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Translated ${translated.length} cues to ${onlineTargetCode.toUpperCase()}!',
                                        ),
                                        backgroundColor: const Color(0xFF10B981),
                                      ),
                                    );
                                  }
                                } catch (e) {
                                  if (ctx.mounted) {
                                    setSheetState(() {
                                      isTranslating = false;
                                      status = 'Error: $e';
                                    });
                                  }
                                }
                              } else if (pack != null) {
                                final h = BackgroundTranslationService.translateCues(
                                  cues: _cues,
                                  sourceLang: effectiveOfflineSrc,
                                  targetLang: effectiveOfflineTgt,
                                  packLocalPath: pack.localPath!,
                                );
                                handle = h;

                                h.stream.listen((event) {
                                  if (event is TranslationProgressEvent) {
                                    setSheetState(() {
                                      progress = event.totalCues > 0 ? event.completedCues / event.totalCues : 0.0;
                                      status = 'Translated ${event.completedCues}/${event.totalCues} cues...';
                                    });
                                  } else if (event is TranslationFinishedEvent) {
                                    if (mounted) {
                                      setState(() {
                                        _cues = event.cues;
                                      });
                                      _saveCues(record: true);
                                      Navigator.pop(ctx);
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            'Successfully translated ${event.successCount} cues to ${effectiveOfflineTgt.toUpperCase()}!',
                                          ),
                                          backgroundColor: const Color(0xFF10B981),
                                        ),
                                      );
                                    }
                                  } else if (event is TranslationErrorEvent) {
                                    setSheetState(() {
                                      isTranslating = false;
                                      status = 'Error: ${event.error}';
                                    });
                                  }
                                });
                              }
                            },
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (_isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final filteredCues = _filteredCues;

    return Scaffold(
      appBar: _isFullscreen
          ? null
          : StudioAppBar(
              title: Text(_project?.name ?? 'Subtitle Editor', maxLines: 1, overflow: TextOverflow.ellipsis),
              actions: [
                IconButton(
                  icon: const Icon(Icons.undo_rounded),
                  tooltip: 'Undo',
                  onPressed: _undoStack.isNotEmpty ? _undo : null,
                ),
                IconButton(
                  icon: const Icon(Icons.redo_rounded),
                  tooltip: 'Redo',
                  onPressed: _redoStack.isNotEmpty ? _redo : null,
                ),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.tune_rounded),
                  tooltip: 'Subtitle Tools',
                  onSelected: (val) {
                    if (val == 'translate') _openTranslateSheet();
                    if (val == 'search_replace') _openSearchReplaceDialog();
                    if (val == 'style') _openStyleSheet();
                    if (val == 'shift') _shiftTimesDialog();
                  },
                  itemBuilder: (context) => const [
                    PopupMenuItem(value: 'translate', child: Text('Translate All Cues')),
                    PopupMenuItem(value: 'search_replace', child: Text('Search & Replace')),
                    PopupMenuItem(value: 'style', child: Text('Subtitle Styling')),
                    PopupMenuItem(value: 'shift', child: Text('Shift Timings (+/- ms)')),
                  ],
                ),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.download_rounded),
                  tooltip: 'Export Subtitles',
                  onSelected: (val) {
                    if (val == 'custom') {
                      _openExportDialog();
                    } else {
                      _exportSubtitles(val);
                    }
                  },
                  itemBuilder: (context) => const [
                    PopupMenuItem(value: 'custom', child: Text('Export Options (Dual / Filename)...')),
                    PopupMenuDivider(),
                    PopupMenuItem(value: 'srt', child: Text('Export SubRip (.srt)')),
                    PopupMenuItem(value: 'vtt', child: Text('Export WebVTT (.vtt)')),
                    PopupMenuItem(value: 'ass', child: Text('Export Advanced SSA (.ass)')),
                    PopupMenuItem(value: 'txt', child: Text('Export Transcript (.txt)')),
                  ],
                ),
              ],
            ),
      body: SafeArea(
        top: !_isFullscreen,
        bottom: true,
        left: true,
        right: true,
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (_isFullscreen) {
              return _buildFullscreenPlayer(theme);
            }

            // Decide layout based on available width vs height
            final isLandscape = constraints.maxWidth > constraints.maxHeight && constraints.maxWidth >= 550;

            if (isLandscape) {
              // LANDSCAPE: Responsive Side-by-Side Coexistence
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Left Side: Video Player (52% width)
                  Expanded(
                    flex: 11,
                    child: Container(
                      color: Colors.black,
                      child: Center(
                        child: _buildVideoPreview(constraints, isLandscape: true),
                      ),
                    ),
                  ),
                  const VerticalDivider(width: 1, thickness: 1),
                  // Right Side: Scrollable Subtitle Panel (48% width)
                  Expanded(
                    flex: 10,
                    child: _buildSubtitlePanel(theme, filteredCues, isLandscape: true),
                  ),
                ],
              );
            } else {
              // PORTRAIT: Vertically Arranged Layout with Height Bounds
              return Column(
                children: [
                  // Top: Video Player with bounded height (max 38% of available height)
                  Container(
                    color: Colors.black,
                    constraints: BoxConstraints(
                      maxHeight: (constraints.maxHeight * 0.38).clamp(160.0, 320.0),
                    ),
                    width: double.infinity,
                    child: Center(
                      child: _buildVideoPreview(constraints, isLandscape: false),
                    ),
                  ),
                  const Divider(height: 1, thickness: 1),
                  // Bottom: Subtitle Panel taking ALL remaining height
                  Expanded(
                    child: _buildSubtitlePanel(theme, filteredCues, isLandscape: false),
                  ),
                ],
              );
            }
          },
        ),
      ),
    );
  }

  // --- VIDEO PLAYER PREVIEW WIDGET ---
  Widget _buildVideoPreview(BoxConstraints constraints, {required bool isLandscape}) {
    final mediaPath = _project?.mediaPath;
    return StudioVideoPlayer(
      controller: _videoController,
      hasMedia: mediaPath != null && mediaPath.isNotEmpty,
      isInitializing: _isVideoInitializing,
      errorMessage: _videoErrorMessage,
      onRetry: (mediaPath != null && mediaPath.isNotEmpty)
          ? () => _initVideoPlayer(mediaPath)
          : null,
      playheadMs: _playheadMs,
      activeCueAt: _activeCueAt,
      style: _style,
      isFullscreen: _isFullscreen,
      isLandscape: isLandscape,
      onToggleFullscreen: _toggleFullscreen,
    );
  }

  // --- FULLSCREEN VIDEO PLAYER ---
  Widget _buildFullscreenPlayer(ThemeData theme) {
    return Container(
      color: Colors.black,
      width: double.infinity,
      height: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: _buildVideoPreview(
              const BoxConstraints(),
              isLandscape: true,
            ),
          ),
          Positioned(
            top: 16,
            left: 16,
            child: CircleAvatar(
              backgroundColor: Colors.black54,
              child: IconButton(
                icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                onPressed: _toggleFullscreen,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // --- SUBTITLE PANEL (HEADER & SCROLLABLE LIST) ---
  Widget _buildSubtitlePanel(ThemeData theme, List<SubtitleCue> filteredCues, {required bool isLandscape}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Subtitle Panel Header Controls
        Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            border: Border(bottom: BorderSide(color: theme.dividerColor.withAlpha(80))),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      decoration: InputDecoration(
                        hintText: 'Search cues...',
                        prefixIcon: const Icon(Icons.search_rounded, size: 18),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        suffixIcon: _searchQuery.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear_rounded, size: 16),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _searchQuery = '');
                                },
                              )
                            : null,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onChanged: (val) => setState(() => _searchQuery = val.trim()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    onPressed: _addNewCue,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add'),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      '${filteredCues.length} Cues (${_cues.length} total)',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      setState(() => _autoScrollEnabled = !_autoScrollEnabled);
                      if (_autoScrollEnabled) _syncScrollWithVideo(_playheadMs.value);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _autoScrollEnabled ? Icons.sync_rounded : Icons.sync_disabled_rounded,
                            size: 14,
                            color: _autoScrollEnabled ? theme.colorScheme.primary : theme.colorScheme.outline,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _autoScrollEnabled ? 'Follow Playhead' : 'Manual Scroll',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: _autoScrollEnabled ? theme.colorScheme.primary : theme.colorScheme.outline,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        // Scrollable Cues List
        Expanded(
          child: filteredCues.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.subtitles_off_rounded, size: 40, color: theme.colorScheme.outline),
                        const SizedBox(height: 10),
                        Text(
                          _cues.isEmpty ? 'No subtitles in project' : 'No cues match your search',
                          style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                )
              : NotificationListener<ScrollNotification>(
                  onNotification: (notification) {
                    if (notification is UserScrollNotification) {
                      // Don't auto-scroll while user is actively interacting with list
                      _autoScrollEnabled = false;
                    }
                    return false;
                  },
                  child: Scrollbar(
                    controller: _cueScrollController,
                    interactive: true,
                    child: ListView.separated(
                      controller: _cueScrollController,
                      physics: const AlwaysScrollableScrollPhysics(),
                      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 32),
                      itemCount: filteredCues.length,
                      separatorBuilder: (context, index) => const SizedBox(height: 6),
                      itemBuilder: (context, index) {
                        final cue = filteredCues[index];
                        return ValueListenableBuilder<int>(
                          key: ValueKey('${cue.cueIndex}_${cue.startMs}'),
                          valueListenable: _playheadMs,
                          builder: (context, posMs, _) {
                            final isCurrent = posMs >= cue.startMs && posMs <= cue.endMs;
                            return _buildCueTile(theme, cue, index, isCurrent);
                          },
                        );
                      },
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  // --- SUBTITLE CUE ITEM TILE ---
  Widget _buildCueTile(ThemeData theme, SubtitleCue cue, int index, bool isCurrent) {
    return Card(
      elevation: isCurrent ? 2 : 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: isCurrent ? theme.colorScheme.primary : theme.colorScheme.outlineVariant.withAlpha(80),
          width: isCurrent ? 1.5 : 1,
        ),
      ),
      color: isCurrent ? theme.colorScheme.primaryContainer.withAlpha(90) : theme.colorScheme.surface,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          if (_videoController != null && _videoController!.value.isInitialized) {
            _videoController!.seekTo(Duration(milliseconds: cue.startMs));
          }
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: isCurrent ? theme.colorScheme.primary : theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      '#${cue.cueIndex}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: isCurrent ? theme.colorScheme.onPrimary : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${TimestampUtils.formatSrt(cue.startMs)} → ${TimestampUtils.formatSrt(cue.endMs)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w600,
                        color: isCurrent ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    tooltip: 'Edit cue',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _editCueDialog(cue, index),
                  ),
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_vert_rounded, size: 18),
                    tooltip: 'Cue Actions',
                    onSelected: (val) {
                      if (val == 'split') _splitCue(index);
                      if (val == 'merge') _mergeWithNextCue(index);
                      if (val == 'delete') {
                        _recordHistory();
                        setState(() {
                          _cues.removeAt(index);
                          for (int i = 0; i < _cues.length; i++) {
                            _cues[i] = _cues[i].copyWith(cueIndex: i + 1);
                          }
                        });
                        _saveCues();
                      }
                    },
                    itemBuilder: (ctx) => [
                      const PopupMenuItem(
                        value: 'split',
                        child: Row(
                          children: [
                            Icon(Icons.call_split_rounded, size: 18),
                            SizedBox(width: 8),
                            Text('Split Cue'),
                          ],
                        ),
                      ),
                      if (index < _cues.length - 1)
                        const PopupMenuItem(
                          value: 'merge',
                          child: Row(
                            children: [
                              Icon(Icons.merge_type_rounded, size: 18),
                              SizedBox(width: 8),
                              Text('Merge with Next'),
                            ],
                          ),
                        ),
                      const PopupMenuItem(
                        value: 'delete',
                        child: Row(
                          children: [
                            Icon(Icons.delete_outline_rounded, size: 18, color: Colors.redAccent),
                            SizedBox(width: 8),
                            Text('Delete Cue', style: TextStyle(color: Colors.redAccent)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                cue.text,
                softWrap: true,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500,
                  fontSize: 13.5,
                ),
              ),
              if (cue.originalText != null && cue.originalText != cue.text) ...[
                const SizedBox(height: 4),
                Text(
                  cue.originalText!,
                  softWrap: true,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontStyle: FontStyle.italic,
                    color: theme.colorScheme.onSurfaceVariant.withAlpha(180),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
