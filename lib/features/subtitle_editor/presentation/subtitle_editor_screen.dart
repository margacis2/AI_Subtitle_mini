import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';
import 'widgets/studio_video_player.dart';
import 'widgets/subtitle_timeline.dart';

import '../../../app/theme/liquid_glass_chrome.dart';
import '../../../core/utilities/timestamp_utils.dart';
import '../../../core/utils/app_haptics.dart';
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
import '../../../domain/services/subtitle_qc_service.dart';
import '../../../domain/services/translation_cache_glossary.dart';
import '../../../domain/services/translation_pack_manager.dart';
import '../../../native/media/subtitle_burn_service.dart';
import '../../../native/translation/onnx_translation_engine.dart';
import '../../providers.dart';
import '../../shared/widgets/glossary_tm_sheet.dart';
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
  bool _showTimeline = true;
  bool _timelineToggledManually = false;
  bool _issuesOnlyFilter = false;
  bool _multiSelectMode = false;
  final Set<int> _selectedCueIndices = {};
  int _subtitleOffsetMs = 0;
  bool _dualLanguageOverlay = false;
  List<int> _lastFailedTranslationCues = [];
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

  int _realIndexOf(SubtitleCue cue) {
    final exact = _cues.indexWhere((c) => identical(c, cue));
    if (exact >= 0) return exact;
    return _cues.indexWhere(
      (c) => c.cueIndex == cue.cueIndex && c.startMs == cue.startMs,
    );
  }

  List<SubtitleCue> get _filteredCues {
    if (_searchQuery.isEmpty) return _cues;
    final q = _searchQuery.toLowerCase();
    return _cues
        .where(
          (c) =>
              c.text.toLowerCase().contains(q) ||
              (c.originalText?.toLowerCase().contains(q) ?? false),
        )
        .toList();
  }

  List<SubtitleCue> _filterCuesWithReport(SubtitleQcReport report) {
    final q = _searchQuery.toLowerCase();
    return _cues.where((c) {
      if (q.isNotEmpty) {
        final matchesText = c.text.toLowerCase().contains(q) ||
            (c.originalText?.toLowerCase().contains(q) ?? false);
        if (!matchesText) return false;
      }
      if (_issuesOnlyFilter) {
        final idx = _realIndexOf(c);
        return report.issuesByCueIndex.containsKey(idx);
      }
      return true;
    }).toList();
  }

  void _autoFixTimingAndOverlaps() {
    if (_cues.isEmpty) return;
    _recordHistory();
    final fixed = SubtitleQcService.fixOverlapsAndTiming(_cues);
    setState(() {
      _cues = fixed;
      _selectedCueIndices.clear();
    });
    _saveCues();
    AppHaptics.medium();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Timing validated and overlapping cue boundaries resolved.'),
      ),
    );
  }

  void _duplicateCue(int index) {
    if (index < 0 || index >= _cues.length) return;
    _recordHistory();
    final src = _cues[index];
    final dur = (src.endMs - src.startMs).clamp(500, 5000);
    final nextStart = src.endMs + 40;
    final copy = SubtitleCue(
      projectId: src.projectId,
      cueIndex: src.cueIndex + 1,
      startMs: nextStart,
      endMs: nextStart + dur,
      text: src.text,
      originalText: src.originalText,
      speaker: src.speaker,
      customStyle: src.customStyle,
    );
    setState(() {
      _cues.insert(index + 1, copy);
      for (int i = 0; i < _cues.length; i++) {
        _cues[i] = _cues[i].copyWith(cueIndex: i + 1);
      }
    });
    _saveCues();
    AppHaptics.light();
  }

  Future<void> _confirmBulkDelete() async {
    if (_selectedCueIndices.isEmpty) return;
    final count = _selectedCueIndices.length;
    final ok = await showDialog<bool>(
          context: context,
          builder: (dCtx) => AlertDialog(
            title: Text('Delete $count Selected Cues?'),
            content: const Text(
              'You can undo this deletion anytime with Undo (Ctrl+Z).',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dCtx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
                onPressed: () => Navigator.pop(dCtx, true),
                child: const Text('Delete'),
              ),
            ],
          ),
        ) ??
        false;
    if (!ok || !mounted) return;
    _recordHistory();
    setState(() {
      final toRemove = _selectedCueIndices.toList()..sort((a, b) => b.compareTo(a));
      for (final idx in toRemove) {
        if (idx >= 0 && idx < _cues.length) {
          _cues.removeAt(idx);
        }
      }
      for (int i = 0; i < _cues.length; i++) {
        _cues[i] = _cues[i].copyWith(cueIndex: i + 1);
      }
      _selectedCueIndices.clear();
      _multiSelectMode = false;
    });
    _saveCues();
  }

  void _bulkShiftSelectedDialog() {
    if (_selectedCueIndices.isEmpty) return;
    final ctrl = TextEditingController(text: '500');
    showDialog<void>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: Text('Shift ${_selectedCueIndices.length} Selected Cues'),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(signed: true),
          decoration: const InputDecoration(
            labelText: 'Offset in milliseconds (e.g. -500 or 1000)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final delta = int.tryParse(ctrl.text.trim()) ?? 0;
              if (delta != 0) {
                _recordHistory();
                setState(() {
                  for (final idx in _selectedCueIndices) {
                    if (idx >= 0 && idx < _cues.length) {
                      final c = _cues[idx];
                      final s = (c.startMs + delta).clamp(0, 86400000);
                      final e = (c.endMs + delta).clamp(s + 200, 86400000);
                      _cues[idx] = c.copyWith(startMs: s, endMs: e);
                    }
                  }
                });
                _saveCues();
              }
              Navigator.pop(dCtx);
            },
            child: const Text('Apply'),
          ),
        ],
      ),
    );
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
    final playhead = _playheadMs.value;
    final usePlayhead =
        playhead > cue.startMs + 250 && playhead < cue.endMs - 250;
    final splitMs =
        usePlayhead ? playhead : cue.startMs + (cue.endMs - cue.startMs) ~/ 2;

    final words = cue.text.split(' ');
    String part1 = cue.text;
    String part2 = '...';
    if (words.length > 1) {
      final mid = (words.length / 2).ceil();
      part1 = words.sublist(0, mid).join(' ');
      part2 = words.sublist(mid).join(' ');
    }

    final cue1 = cue.copyWith(endMs: splitMs, text: part1);
    final cue2 = SubtitleCue(
      projectId: cue.projectId,
      cueIndex: cue.cueIndex + 1,
      startMs: splitMs,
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
    final textSwatches = <Color>[
      Colors.white,
      const Color(0xFFFFEA00),
      const Color(0xFF38BDF8),
      const Color(0xFF4ADE80),
    ];
    final fontFamilies = ['Roboto', 'Sans-Serif', 'Serif', 'Monospace'];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setSheetState) {
          final bgAlpha = _style.backgroundColor.a;
          return SingleChildScrollView(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
              left: 20,
              right: 20,
              top: 18,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Subtitle Style & Sync',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: fontFamilies.contains(_style.fontFamily)
                      ? _style.fontFamily
                      : 'Roboto',
                  decoration: const InputDecoration(
                    labelText: 'Font Family',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: fontFamilies
                      .map((f) => DropdownMenuItem(value: f, child: Text(f)))
                      .toList(),
                  onChanged: (val) {
                    if (val != null) {
                      setSheetState(
                        () => _style = _style.copyWith(fontFamily: val),
                      );
                      setState(() {});
                    }
                  },
                ),
                const SizedBox(height: 12),
                Text('Font Size: ${_style.fontSize.toInt()} pt'),
                Slider(
                  value: _style.fontSize.clamp(12.0, 36.0),
                  min: 12,
                  max: 36,
                  divisions: 24,
                  onChanged: (val) {
                    setSheetState(() => _style = _style.copyWith(fontSize: val));
                    setState(() {});
                  },
                ),
                Text('Background Opacity: ${(bgAlpha * 100).round()}%'),
                Slider(
                  value: bgAlpha.clamp(0.0, 0.95),
                  min: 0.0,
                  max: 0.95,
                  divisions: 19,
                  onChanged: (val) {
                    setSheetState(
                      () => _style = _style.copyWith(
                        backgroundColor: Colors.black.withValues(alpha: val),
                      ),
                    );
                    setState(() {});
                  },
                ),
                Text('Outline / Shadow Width: ${_style.outlineWidth.toStringAsFixed(1)}'),
                Slider(
                  value: _style.outlineWidth.clamp(0.0, 4.0),
                  min: 0.0,
                  max: 4.0,
                  divisions: 8,
                  onChanged: (val) {
                    setSheetState(() => _style = _style.copyWith(outlineWidth: val));
                    setState(() {});
                  },
                ),
                const Text('Text Color:', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 10,
                  children: textSwatches.map((col) {
                    final selected = _style.textColor.toARGB32() == col.toARGB32();
                    return GestureDetector(
                      onTap: () {
                        setSheetState(() => _style = _style.copyWith(textColor: col));
                        setState(() {});
                      },
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: col,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: selected
                                ? Theme.of(context).colorScheme.primary
                                : Colors.grey,
                            width: selected ? 3 : 1,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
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
                const SizedBox(height: 10),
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
                const Divider(height: 22),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Subtitle Sync Delay: ${_subtitleOffsetMs >= 0 ? '+$_subtitleOffsetMs' : '$_subtitleOffsetMs'} ms',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    TextButton(
                      onPressed: _subtitleOffsetMs == 0
                          ? null
                          : () {
                              setSheetState(() => _subtitleOffsetMs = 0);
                              setState(() {});
                            },
                      child: const Text('Reset'),
                    ),
                  ],
                ),
                Slider(
                  value: _subtitleOffsetMs.toDouble().clamp(-3000, 3000),
                  min: -3000,
                  max: 3000,
                  divisions: 60,
                  label: '$_subtitleOffsetMs ms',
                  onChanged: (v) {
                    setSheetState(() => _subtitleOffsetMs = v.round());
                    setState(() {});
                  },
                ),
                if (_subtitleOffsetMs != 0)
                  Align(
                    alignment: Alignment.centerRight,
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.check_rounded, size: 16),
                      label: const Text('Bake Delay into Timestamps'),
                      onPressed: () {
                        final shift = _subtitleOffsetMs;
                        _recordHistory();
                        setState(() {
                          for (int i = 0; i < _cues.length; i++) {
                            final c = _cues[i];
                            final s = (c.startMs + shift).clamp(0, 86400000);
                            final e = (c.endMs + shift).clamp(s + 200, 86400000);
                            _cues[i] = c.copyWith(startMs: s, endMs: e);
                          }
                          _subtitleOffsetMs = 0;
                        });
                        setSheetState(() {});
                        _saveCues();
                      },
                    ),
                  ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Dual-Language Video Preview'),
                  subtitle: const Text(
                    'Show original dialogue alongside translation during playback',
                  ),
                  value: _dualLanguageOverlay,
                  onChanged: (val) {
                    setSheetState(() => _dualLanguageOverlay = val);
                    setState(() {});
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _exportSubtitles(
    String format, {
    SubtitleOutputMode? outputMode,
    String? customFileName,
    bool includeUtf8Bom = false,
  }) async {
    try {
      final settings = ref.read(settingsProvider);
      final result = await SubtitleExportService.exportToFile(
        projectName: _project?.name ?? 'Subtitles',
        cues: _cues,
        format: format,
        style: _style,
        outputMode: outputMode ?? settings.defaultOutputMode,
        includeUtf8Bom: includeUtf8Bom,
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
    bool includeBom = false;
    bool showPreview = false;
    final nameCtrl = TextEditingController(text: _project?.name ?? 'subtitles');
    final hasMedia = _project?.mediaPath != null &&
        _project!.mediaPath!.isNotEmpty &&
        File(_project!.mediaPath!).existsSync();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final preview = showPreview
              ? SubtitleExportService.generatePreview(
                  projectName: nameCtrl.text.trim(),
                  cues: _cues,
                  format: fmt,
                  style: _style,
                  outputMode: outMode,
                  includeUtf8Bom: includeBom,
                  customFileName: nameCtrl.text.trim(),
                )
              : null;

          return AlertDialog(
            title: const Text('Export Subtitles'),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Filename (without extension)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: fmt,
                      decoration: const InputDecoration(
                        labelText: 'Format',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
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
                      decoration: const InputDecoration(
                        labelText: 'Language Content',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: SubtitleOutputMode.values
                          .map((m) => DropdownMenuItem(value: m, child: Text(m.displayName)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setDlg(() => outMode = v);
                      },
                    ),
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: includeBom,
                      onChanged: (v) => setDlg(() => includeBom = v ?? false),
                      title: const Text('Include UTF-8 BOM (compatible with older Windows/TV players)'),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        TextButton.icon(
                          icon: Icon(showPreview ? Icons.visibility_off_outlined : Icons.preview_outlined, size: 18),
                          label: Text(showPreview ? 'Hide Preview' : 'Preview Output'),
                          onPressed: () => setDlg(() => showPreview = !showPreview),
                        ),
                        if (hasMedia)
                          TextButton.icon(
                            icon: const Icon(Icons.movie_filter_outlined, size: 18),
                            label: const Text('Burn into MP4'),
                            onPressed: () {
                              Navigator.pop(ctx);
                              _openBurnVideoDialog();
                            },
                          ),
                      ],
                    ),
                    if (preview != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        '${preview.fileName} · ${preview.cueCount} cues · ${preview.utf8ByteLength} bytes',
                        style: Theme.of(ctx).textTheme.labelSmall,
                      ),
                      const SizedBox(height: 4),
                      Container(
                        width: double.infinity,
                        constraints: const BoxConstraints(maxHeight: 140),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: SingleChildScrollView(
                          child: SelectableText(
                            preview.content.length > 1500
                                ? '${preview.content.substring(0, 1500)}\n...'
                                : preview.content,
                            style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton.icon(
                icon: const Icon(Icons.download_rounded, size: 18),
                label: const Text('Export'),
                onPressed: () {
                  Navigator.pop(ctx);
                  _exportSubtitles(
                    fmt,
                    outputMode: outMode,
                    customFileName: nameCtrl.text.trim(),
                    includeUtf8Bom: includeBom,
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }

  void _openBurnVideoDialog() {
    final mediaPath = _project?.mediaPath;
    if (mediaPath == null || mediaPath.isEmpty || _cues.isEmpty) return;

    BurnResolution res = BurnResolution.source;
    BurnVideoCodec codec = BurnVideoCodec.h264;
    BurnQualityPreset quality = BurnQualityPreset.balanced;
    String subFmt = 'ass';
    bool burning = false;
    bool cancelled = false;
    double progress = 0.0;
    String status = 'Ready to encode video with hardcoded subtitles.';
    final outNameCtrl = TextEditingController(
      text: '${_project?.name ?? 'video'}_subtitled',
    );

    showDialog<void>(
      context: context,
      barrierDismissible: !burning,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Burn Subtitles into Video'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: outNameCtrl,
                    enabled: !burning,
                    decoration: const InputDecoration(
                      labelText: 'Output MP4 filename',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<BurnResolution>(
                    initialValue: res,
                    decoration: const InputDecoration(
                      labelText: 'Output Resolution',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: BurnResolution.values
                        .map((r) => DropdownMenuItem(value: r, child: Text(r.label)))
                        .toList(),
                    onChanged: burning
                        ? null
                        : (v) {
                            if (v != null) setDlg(() => res = v);
                          },
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<BurnQualityPreset>(
                    initialValue: quality,
                    decoration: const InputDecoration(
                      labelText: 'Encoding Quality',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: BurnQualityPreset.values
                        .map((q) => DropdownMenuItem(value: q, child: Text(q.label)))
                        .toList(),
                    onChanged: burning
                        ? null
                        : (v) {
                            if (v != null) setDlg(() => quality = v);
                          },
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: subFmt,
                    decoration: const InputDecoration(
                      labelText: 'Subtitle Renderer Filter',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: const [
                      DropdownMenuItem(value: 'ass', child: Text('ASS (Styled fonts/colors)')),
                      DropdownMenuItem(value: 'srt', child: Text('SRT')),
                      DropdownMenuItem(value: 'vtt', child: Text('WebVTT')),
                    ],
                    onChanged: burning
                        ? null
                        : (v) {
                            if (v != null) setDlg(() => subFmt = v);
                          },
                  ),
                  if (burning) ...[
                    const SizedBox(height: 14),
                    LinearProgressIndicator(value: progress > 0 ? progress : null),
                    const SizedBox(height: 6),
                    Text(status, style: Theme.of(ctx).textTheme.bodySmall),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                if (burning) {
                  cancelled = true;
                } else {
                  Navigator.pop(ctx);
                }
              },
              child: Text(burning ? 'Cancel Encode' : 'Close'),
            ),
            if (!burning)
              FilledButton.icon(
                icon: const Icon(Icons.movie_creation_rounded, size: 18),
                label: const Text('Start Burn-In'),
                onPressed: () async {
                  setDlg(() {
                    burning = true;
                    cancelled = false;
                    progress = 0.02;
                    status = 'Starting FFmpeg encoder...';
                  });
                  try {
                    final outFile = await SubtitleBurnService.burnSubtitlesIntoVideo(
                      inputVideoPath: mediaPath,
                      cues: _cues,
                      outputFileName: outNameCtrl.text.trim(),
                      subtitleFormat: subFmt,
                      style: _style,
                      resolution: res,
                      codec: codec,
                      quality: quality,
                      knownDurationMs: _videoController?.value.duration.inMilliseconds,
                      isCancelled: () => cancelled,
                      onProgress: (pVal, msg) {
                        if (ctx.mounted) {
                          setDlg(() {
                            progress = pVal;
                            status = msg;
                          });
                        }
                      },
                    );
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Saved burned MP4 to:\n${outFile.path}'),
                          backgroundColor: const Color(0xFF10B981),
                          duration: const Duration(seconds: 6),
                        ),
                      );
                    }
                  } catch (e) {
                    if (ctx.mounted) {
                      setDlg(() {
                        burning = false;
                        status = 'Error: $e';
                      });
                    }
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Video burn-in failed: $e')),
                      );
                    }
                  }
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
                  if (!useOnlineFree) ...[
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.menu_book_rounded, size: 17),
                            label: const Text('Glossary & Cache'),
                            onPressed: () => showGlossaryAndTmSheet(
                              ctx,
                              initialSourceLang: effectiveOfflineSrc,
                              initialTargetLang: effectiveOfflineTgt,
                            ),
                          ),
                        ),
                        if (_lastFailedTranslationCues.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            icon: const Icon(Icons.refresh_rounded, size: 17, color: Colors.orangeAccent),
                            label: Text('Retry ${_lastFailedTranslationCues.length}'),
                            onPressed: !canStartOffline
                                ? null
                                : () async {
                                    final settings = ref.read(settingsProvider);
                                    final rules = await TranslationCacheGlossary.loadRulesForPair(
                                      _db,
                                      sourceLang: effectiveOfflineSrc,
                                      targetLang: effectiveOfflineTgt,
                                    );
                                    cancelled = false;
                                    setSheetState(() {
                                      isTranslating = true;
                                      progress = 0.0;
                                      status = 'Retrying ${_lastFailedTranslationCues.length} failed cues...';
                                    });
                                    final h = BackgroundTranslationService.translateCues(
                                      cues: _cues,
                                      sourceLang: effectiveOfflineSrc,
                                      targetLang: effectiveOfflineTgt,
                                      packLocalPath: pack.localPath!,
                                      outputMode: _project?.outputMode ?? SubtitleOutputMode.translatedOnly,
                                      retryCueIndexes: List<int>.from(_lastFailedTranslationCues),
                                      glossaryRules: rules,
                                      contextAware: settings.contextAwareTranslation,
                                    );
                                    handle = h;
                                    h.stream.listen((event) async {
                                      if (event is TranslationProgressEvent && ctx.mounted) {
                                        setSheetState(() {
                                          progress = event.totalCues > 0 ? event.completedCues / event.totalCues : 0.0;
                                          status = 'Retried ${event.completedCues}/${event.totalCues} cues...';
                                        });
                                      } else if (event is TranslationFinishedEvent) {
                                        if (mounted) {
                                          setState(() {
                                            _cues = event.cues;
                                            _lastFailedTranslationCues = event.failedCueErrors.keys.toList();
                                          });
                                          _saveCues(record: true);
                                          if (ctx.mounted) Navigator.pop(ctx);
                                        }
                                      } else if (event is TranslationErrorEvent && ctx.mounted) {
                                        setSheetState(() {
                                          isTranslating = false;
                                          status = 'Error: ${event.error}';
                                        });
                                      }
                                    });
                                  },
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 8),
                  ],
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
                                    : 'Checking Translation Memory & starting neural engine...';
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
                                final settings = ref.read(settingsProvider);
                                final rules = await TranslationCacheGlossary.loadRulesForPair(
                                  _db,
                                  sourceLang: effectiveOfflineSrc,
                                  targetLang: effectiveOfflineTgt,
                                );
                                final glossarySig =
                                    TranslationCacheGlossary.buildGlossarySignature(rules);
                                final cachedIndexes = <int>{};
                                final seedCues = <SubtitleCue>[];
                                final outMode = _project?.outputMode ?? SubtitleOutputMode.translatedOnly;

                                if (settings.useTranslationMemory) {
                                  for (final c in _cues) {
                                    final rawSrc = (c.originalText ?? c.text).trim();
                                    if (rawSrc.isNotEmpty) {
                                      final key = TranslationCacheGlossary.buildCacheKey(
                                        sourceText: rawSrc,
                                        sourceLang: effectiveOfflineSrc,
                                        targetLang: effectiveOfflineTgt,
                                        modelId: pack.id,
                                        glossarySignature: glossarySig,
                                      );
                                      final cached = await _db.getTranslationMemory(cacheKey: key);
                                      if (cached != null && cached.isNotEmpty) {
                                        cachedIndexes.add(c.cueIndex);
                                        final disp = outMode == SubtitleOutputMode.bilingual
                                            ? '$rawSrc\n$cached'
                                            : cached;
                                        seedCues.add(c.copyWith(text: disp, originalText: rawSrc));
                                        continue;
                                      }
                                    }
                                    seedCues.add(c);
                                  }
                                } else {
                                  seedCues.addAll(_cues);
                                }

                                final h = BackgroundTranslationService.translateCues(
                                  cues: seedCues,
                                  sourceLang: effectiveOfflineSrc,
                                  targetLang: effectiveOfflineTgt,
                                  packLocalPath: pack.localPath!,
                                  outputMode: outMode,
                                  glossaryRules: rules,
                                  contextAware: settings.contextAwareTranslation,
                                  cachedCueIndexes: cachedIndexes,
                                );
                                handle = h;

                                h.stream.listen((event) async {
                                  if (event is TranslationProgressEvent && ctx.mounted) {
                                    setSheetState(() {
                                      progress = event.totalCues > 0 ? event.completedCues / event.totalCues : 0.0;
                                      status = 'Translated ${event.completedCues}/${event.totalCues} cues...';
                                    });
                                  } else if (event is TranslationFinishedEvent) {
                                    if (settings.useTranslationMemory) {
                                      for (final c in event.cues) {
                                        if (cachedIndexes.contains(c.cueIndex)) continue;
                                        if (event.failedCueErrors.containsKey(c.cueIndex)) continue;
                                        final src = (c.originalText ?? '').trim();
                                        final tgt = outMode == SubtitleOutputMode.bilingual &&
                                                c.text.contains('\n')
                                            ? c.text.split('\n').sublist(1).join('\n').trim()
                                            : c.text.trim();
                                        if (src.isNotEmpty && tgt.isNotEmpty) {
                                          final key = TranslationCacheGlossary.buildCacheKey(
                                            sourceText: src,
                                            sourceLang: effectiveOfflineSrc,
                                            targetLang: effectiveOfflineTgt,
                                            modelId: pack.id,
                                            glossarySignature: glossarySig,
                                          );
                                          await _db.putTranslationMemory(
                                            cacheKey: key,
                                            sourceLang: effectiveOfflineSrc,
                                            targetLang: effectiveOfflineTgt,
                                            sourceText: src,
                                            translatedText: tgt,
                                            modelId: pack.id,
                                          );
                                        }
                                      }
                                    }
                                    if (mounted) {
                                      setState(() {
                                        _cues = event.cues;
                                        _lastFailedTranslationCues =
                                            event.failedCueErrors.keys.toList();
                                      });
                                      _saveCues(record: true);
                                      if (ctx.mounted) Navigator.pop(ctx);
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            event.failedCount > 0
                                                ? 'Translated ${event.successCount} cues (${event.failedCount} failed, tap Translate to retry).'
                                                : 'Translated ${event.successCount} cues to ${effectiveOfflineTgt.toUpperCase()}'
                                                    '${event.cacheHitCount > 0 ? ' (${event.cacheHitCount} from cache)' : ''}!',
                                          ),
                                          backgroundColor: event.failedCount > 0
                                              ? Colors.orange[800]
                                              : const Color(0xFF10B981),
                                        ),
                                      );
                                    }
                                  } else if (event is TranslationErrorEvent && ctx.mounted) {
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

    final qcReport = SubtitleQcService.analyze(_cues);
    final filteredCues = _filterCuesWithReport(qcReport);
    final isEditableFocused =
        FocusManager.instance.primaryFocus?.context?.widget is EditableText;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true): () {
          if (_undoStack.isNotEmpty) _undo();
        },
        const SingleActivator(LogicalKeyboardKey.keyY, control: true): () {
          if (_redoStack.isNotEmpty) _redo();
        },
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true, shift: true): () {
          if (_redoStack.isNotEmpty) _redo();
        },
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): _openSearchReplaceDialog,
        if (!isEditableFocused)
          const SingleActivator(LogicalKeyboardKey.space): () {
            final ctrl = _videoController;
            if (ctrl != null && ctrl.value.isInitialized) {
              if (ctrl.value.isPlaying) {
                ctrl.pause();
              } else {
                ctrl.play();
              }
            }
          },
        const SingleActivator(LogicalKeyboardKey.arrowLeft, control: true): () {
          final ctrl = _videoController;
          if (ctrl != null && ctrl.value.isInitialized) {
            final target = (ctrl.value.position.inMilliseconds - 5000).clamp(0, 86400000);
            ctrl.seekTo(Duration(milliseconds: target));
          }
        },
        const SingleActivator(LogicalKeyboardKey.arrowRight, control: true): () {
          final ctrl = _videoController;
          if (ctrl != null && ctrl.value.isInitialized) {
            final dur = ctrl.value.duration.inMilliseconds;
            final target = (ctrl.value.position.inMilliseconds + 5000).clamp(0, dur > 0 ? dur : 86400000);
            ctrl.seekTo(Duration(milliseconds: target));
          }
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: _isFullscreen
              ? null
              : StudioAppBar(
                  title: Text(_project?.name ?? 'Subtitle Editor', maxLines: 1, overflow: TextOverflow.ellipsis),
                  actions: [
                    IconButton(
                      icon: const Icon(Icons.undo_rounded),
                      tooltip: 'Undo (Ctrl+Z)',
                      onPressed: _undoStack.isNotEmpty ? _undo : null,
                    ),
                    IconButton(
                      icon: const Icon(Icons.redo_rounded),
                      tooltip: 'Redo (Ctrl+Y)',
                      onPressed: _redoStack.isNotEmpty ? _redo : null,
                    ),
                    IconButton(
                      icon: Icon(_showTimeline ? Icons.view_timeline : Icons.view_timeline_outlined),
                      tooltip: _showTimeline ? 'Hide Timeline' : 'Show Timeline',
                      onPressed: () {
                        AppHaptics.selection();
                        setState(() {
                          _timelineToggledManually = true;
                          _showTimeline = !_showTimeline;
                        });
                      },
                    ),
                    IconButton(
                      icon: Icon(_multiSelectMode ? Icons.checklist_rtl_rounded : Icons.checklist_rounded),
                      tooltip: _multiSelectMode ? 'Exit Multi-Select' : 'Multi-Select Cues',
                      onPressed: () {
                        AppHaptics.selection();
                        setState(() {
                          _multiSelectMode = !_multiSelectMode;
                          if (!_multiSelectMode) _selectedCueIndices.clear();
                        });
                      },
                    ),
                    PopupMenuButton<String>(
                      icon: const Icon(Icons.tune_rounded),
                      tooltip: 'Subtitle Tools',
                      onSelected: (val) {
                        if (val == 'translate') _openTranslateSheet();
                        if (val == 'glossary') {
                          showGlossaryAndTmSheet(
                            context,
                            initialSourceLang: _project?.sourceLanguage ?? '*',
                            initialTargetLang: _project?.targetLanguage ?? '*',
                          );
                        }
                        if (val == 'search_replace') _openSearchReplaceDialog();
                        if (val == 'style') _openStyleSheet();
                        if (val == 'shift') _shiftTimesDialog();
                        if (val == 'fix_timing') _autoFixTimingAndOverlaps();
                        if (val == 'burn') _openBurnVideoDialog();
                      },
                      itemBuilder: (context) => [
                        const PopupMenuItem(value: 'translate', child: Text('Translate All Cues')),
                        const PopupMenuItem(value: 'glossary', child: Text('Glossary & Translation Cache')),
                        const PopupMenuItem(value: 'search_replace', child: Text('Find & Replace (Ctrl+F)')),
                        const PopupMenuItem(value: 'style', child: Text('Subtitle Style & Sync Delay')),
                        const PopupMenuItem(value: 'shift', child: Text('Shift All Timings (+/- ms)')),
                        const PopupMenuItem(value: 'fix_timing', child: Text('Auto-Fix Overlaps & Timing')),
                        if (_project?.mediaPath != null && _project!.mediaPath!.isNotEmpty)
                          const PopupMenuItem(value: 'burn', child: Text('Burn Subtitles into MP4...')),
                      ],
                    ),
                    PopupMenuButton<String>(
                      icon: const Icon(Icons.download_rounded),
                      tooltip: 'Export Subtitles',
                      onSelected: (val) {
                        if (val == 'custom') {
                          _openExportDialog();
                        } else if (val == 'burn') {
                          _openBurnVideoDialog();
                        } else {
                          _exportSubtitles(val);
                        }
                      },
                      itemBuilder: (context) => [
                        const PopupMenuItem(value: 'custom', child: Text('Export Options & Preview...')),
                        if (_project?.mediaPath != null && _project!.mediaPath!.isNotEmpty)
                          const PopupMenuItem(value: 'burn', child: Text('Burn into MP4 Video...')),
                        const PopupMenuDivider(),
                        const PopupMenuItem(value: 'srt', child: Text('Export SubRip (.srt)')),
                        const PopupMenuItem(value: 'vtt', child: Text('Export WebVTT (.vtt)')),
                        const PopupMenuItem(value: 'ass', child: Text('Export Advanced SSA (.ass)')),
                        const PopupMenuItem(value: 'txt', child: Text('Export Transcript (.txt)')),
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
                    child: _buildSubtitlePanel(theme, filteredCues, qcReport, isLandscape: true),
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
                    child: _buildSubtitlePanel(theme, filteredCues, qcReport, isLandscape: false),
                  ),
                ],
              );
            }
          },
        ),
      ),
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
      subtitleOffsetMs: _subtitleOffsetMs,
      dualLanguagePreview: _dualLanguageOverlay,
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

  // --- SUBTITLE PANEL (TIMELINE, QC TOOLBAR & SCROLLABLE LIST) ---
  Widget _buildSubtitlePanel(
    ThemeData theme,
    List<SubtitleCue> filteredCues,
    SubtitleQcReport qcReport, {
    required bool isLandscape,
  }) {
    final settings = ref.watch(settingsProvider);
    final videoDurMs = _videoController?.value.duration.inMilliseconds ?? 0;
    final screenH = MediaQuery.sizeOf(context).height;
    final showTimelineHere = _showTimeline &&
        _cues.isNotEmpty &&
        (_timelineToggledManually || screenH >= 520 || isLandscape);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showTimelineHere)
          SubtitleTimeline(
            cues: _cues,
            playheadMs: _playheadMs,
            totalDurationMs: videoDurMs,
            preventOverlap: settings.autoPreventTimelineOverlap,
            onSeekMs: (ms) {
              _playheadMs.value = ms;
              final ctrl = _videoController;
              if (ctrl != null && ctrl.value.isInitialized) {
                ctrl.seekTo(Duration(milliseconds: ms));
              }
            },
            onCueTimingPreview: (idx, sMs, eMs) {
              if (idx >= 0 && idx < _cues.length) {
                setState(() {
                  _cues[idx] = _cues[idx].copyWith(startMs: sMs, endMs: eMs);
                });
              }
            },
            onCueTimingCommit: (idx, sMs, eMs) {
              if (idx >= 0 && idx < _cues.length) {
                _recordHistory();
                setState(() {
                  _cues[idx] = _cues[idx].copyWith(startMs: sMs, endMs: eMs);
                });
                _saveCues();
              }
            },
            onSelectCue: (idx) {
              if (idx >= 0 && idx < _cues.length) {
                setState(() => _highlightedCueIndex = idx);
              }
            },
          ),

        // Subtitle Panel Header Controls
        Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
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
                  if (qcReport.hasIssues)
                    TextButton(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      onPressed: () {
                        AppHaptics.selection();
                        setState(() => _issuesOnlyFilter = !_issuesOnlyFilter);
                      },
                      child: Text(
                        _issuesOnlyFilter ? 'Show All' : 'Issues (${qcReport.issuesByCueIndex.length})',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Colors.orangeAccent,
                        ),
                      ),
                    ),
                  if (qcReport.overlapCount > 0 || qcReport.emptyCount > 0)
                    TextButton(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      onPressed: _autoFixTimingAndOverlaps,
                      child: const Text(
                        'Auto-Fix',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                    ),
                  const SizedBox(width: 4),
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
                            _autoScrollEnabled ? 'Follow' : 'Manual',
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
              if (_multiSelectMode) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text(
                      'Selected: ${_selectedCueIndices.length}',
                      style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const Spacer(),
                    TextButton(
                      style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                      onPressed: () {
                        setState(() {
                          if (_selectedCueIndices.length == _cues.length) {
                            _selectedCueIndices.clear();
                          } else {
                            _selectedCueIndices
                              ..clear()
                              ..addAll(List.generate(_cues.length, (i) => i));
                          }
                        });
                      },
                      child: Text(
                        _selectedCueIndices.length == _cues.length ? 'Clear' : 'Select All',
                      ),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                      onPressed: _selectedCueIndices.isEmpty ? null : _bulkShiftSelectedDialog,
                      child: const Text('Shift'),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                      onPressed: _selectedCueIndices.isEmpty ? null : _confirmBulkDelete,
                      child: const Text('Delete', style: TextStyle(color: Colors.redAccent)),
                    ),
                  ],
                ),
              ],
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
                          _cues.isEmpty
                              ? 'No subtitles in project'
                              : 'No cues match current filter/search',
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
                        final realIndex = _realIndexOf(cue);
                        if (realIndex < 0) return const SizedBox.shrink();
                        return ValueListenableBuilder<int>(
                          key: ValueKey('${cue.cueIndex}_${cue.startMs}_$realIndex'),
                          valueListenable: _playheadMs,
                          builder: (context, posMs, _) {
                            final isCurrent = posMs >= cue.startMs && posMs <= cue.endMs;
                            return _buildCueTile(
                              theme,
                              cue,
                              realIndex,
                              isCurrent,
                              qcReport,
                            );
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

  String _compactCueTs(int ms) {
    final full = TimestampUtils.formatSrt(ms);
    return ms < 3600000 && full.startsWith('00:') ? full.substring(3) : full;
  }

  // --- SUBTITLE CUE ITEM TILE ---
  Widget _buildCueTile(
    ThemeData theme,
    SubtitleCue cue,
    int index,
    bool isCurrent,
    SubtitleQcReport qcReport,
  ) {
    final cps = qcReport.cpsByCueIndex[index] ?? SubtitleQcService.computeCps(cue);
    final cueIssues = qcReport.issuesByCueIndex[index] ?? const <CueQcIssue>[];
    final isSelected = _selectedCueIndices.contains(index);
    final hasIssue = cueIssues.isNotEmpty;

    return Card(
      elevation: isCurrent ? 2 : 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: isSelected
              ? theme.colorScheme.secondary
              : (isCurrent
                  ? theme.colorScheme.primary
                  : (hasIssue
                      ? Colors.orangeAccent.withValues(alpha: 0.7)
                      : theme.colorScheme.outlineVariant.withAlpha(80))),
          width: (isCurrent || isSelected) ? 1.5 : 1,
        ),
      ),
      color: isSelected
          ? theme.colorScheme.secondaryContainer.withValues(alpha: 0.35)
          : (isCurrent ? theme.colorScheme.primaryContainer.withAlpha(90) : theme.colorScheme.surface),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          if (_multiSelectMode) {
            AppHaptics.selection();
            setState(() {
              if (isSelected) {
                _selectedCueIndices.remove(index);
              } else {
                _selectedCueIndices.add(index);
              }
            });
            return;
          }
          if (_videoController != null && _videoController!.value.isInitialized) {
            _videoController!.seekTo(Duration(milliseconds: cue.startMs));
          }
        },
        onLongPress: () {
          AppHaptics.medium();
          setState(() {
            _multiSelectMode = true;
            _selectedCueIndices.add(index);
          });
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (_multiSelectMode) ...[
                    Checkbox(
                      value: isSelected,
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      onChanged: (v) {
                        setState(() {
                          if (v == true) {
                            _selectedCueIndices.add(index);
                          } else {
                            _selectedCueIndices.remove(index);
                          }
                        });
                      },
                    ),
                    const SizedBox(width: 4),
                  ],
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
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${_compactCueTs(cue.startMs)} → ${_compactCueTs(cue.endMs)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: isCurrent ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: cps > SubtitleQcService.warnCpsThreshold
                          ? Colors.orange.withValues(alpha: 0.16)
                          : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      '${cps.toStringAsFixed(0)} c/s',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: cps > SubtitleQcService.warnCpsThreshold
                            ? Colors.orangeAccent
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    tooltip: 'Edit cue',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    onPressed: () => _editCueDialog(cue, index),
                  ),
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_vert_rounded, size: 18),
                    tooltip: 'Cue Actions',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    onSelected: (val) {
                      if (val == 'split') _splitCue(index);
                      if (val == 'duplicate') _duplicateCue(index);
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
                      const PopupMenuItem(
                        value: 'duplicate',
                        child: Row(
                          children: [
                            Icon(Icons.content_copy_rounded, size: 18),
                            SizedBox(width: 8),
                            Text('Duplicate Cue'),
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
              if (hasIssue) ...[
                const SizedBox(height: 2),
                Text(
                  cueIssues.map((e) => e.detail).join(' · '),
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: Colors.orangeAccent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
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
