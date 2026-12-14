import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../app/theme/liquid_glass_chrome.dart';
import '../../../domain/entities/processing_job.dart';
import '../../providers.dart';
import 'job_details_sheet.dart';

class BatchQueueScreen extends ConsumerStatefulWidget {
  const BatchQueueScreen({super.key});

  @override
  ConsumerState<BatchQueueScreen> createState() => _BatchQueueScreenState();
}

class _BatchQueueScreenState extends ConsumerState<BatchQueueScreen> {
  final Set<String> _selectedIds = {};
  bool _selectionMode = false;

  @override
  Widget build(BuildContext context) {
    final jobsAsync = ref.watch(jobsProvider);
    final diagAsync = ref.watch(diagnosticsProvider);
    final theme = Theme.of(context);
    final thermalCode = diagAsync.maybeWhen(data: (d) => d.thermalStatusCode, orElse: () => -1);
    final thermalLabel = diagAsync.maybeWhen(data: (d) => d.thermalStatusLabel, orElse: () => '');

    return Scaffold(
      appBar: StudioAppBar(
        title: Text(_selectionMode ? '${_selectedIds.length} Selected' : 'Batch Processing Queue'),
        actions: [
          if (_selectionMode) ...[
            IconButton(
              icon: const Icon(Icons.select_all_rounded),
              tooltip: 'Select All',
              onPressed: () {
                final allJobs = jobsAsync.value ?? [];
                setState(() {
                  if (_selectedIds.length == allJobs.length) {
                    _selectedIds.clear();
                  } else {
                    _selectedIds
                      ..clear()
                      ..addAll(allJobs.map((j) => j.id));
                  }
                });
              },
            ),
            IconButton(
              icon: const Icon(Icons.close_rounded),
              tooltip: 'Exit Selection',
              onPressed: () => setState(() {
                _selectionMode = false;
                _selectedIds.clear();
              }),
            ),
          ] else ...[
            IconButton(
              icon: const Icon(Icons.checklist_rounded),
              tooltip: 'Select Jobs',
              onPressed: () => setState(() => _selectionMode = true),
            ),
            IconButton(
              icon: const Icon(Icons.play_circle_outline_rounded),
              tooltip: 'Process All Queued',
              onPressed: () => ref.read(jobsProvider.notifier).processAllQueued(),
            ),
            PopupMenuButton<String>(
              tooltip: 'Queue Actions',
              onSelected: (action) async {
                if (action == 'select_all') {
                  final allJobs = jobsAsync.value ?? [];
                  setState(() {
                    _selectionMode = true;
                    _selectedIds
                      ..clear()
                      ..addAll(allJobs.map((j) => j.id));
                  });
                } else if (action == 'clear_completed') {
                  await ref.read(jobsProvider.notifier).clearCompleted();
                } else if (action == 'remove_failed') {
                  await ref.read(jobsProvider.notifier).removeFailedJobs();
                } else if (action == 'refresh') {
                  await ref.read(jobsProvider.notifier).loadJobs();
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'select_all', child: Text('Select All')),
                PopupMenuItem(value: 'clear_completed', child: Text('Clear Completed')),
                PopupMenuItem(value: 'remove_failed', child: Text('Remove Failed')),
                PopupMenuItem(value: 'refresh', child: Text('Refresh Queue')),
              ],
            ),
          ],
        ],
      ),
      bottomNavigationBar: _selectionMode
          ? SafeArea(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  border: Border(top: BorderSide(color: theme.dividerColor)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Selected: ${_selectedIds.length} file(s)',
                      style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          OutlinedButton.icon(
                            icon: const Icon(Icons.play_arrow_rounded, size: 18),
                            label: const Text('Run Selected'),
                            onPressed: _selectedIds.isEmpty
                                ? null
                                : () {
                                    ref.read(jobsProvider.notifier).processSelectedQueued(_selectedIds);
                                    setState(() {
                                      _selectionMode = false;
                                      _selectedIds.clear();
                                    });
                                  },
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('Retry Selected'),
                            onPressed: _selectedIds.isEmpty
                                ? null
                                : () async {
                                    final ids = Set<String>.from(_selectedIds);
                                    await ref.read(jobsProvider.notifier).retrySelectedJobs(ids);
                                    if (mounted) {
                                      setState(() {
                                        _selectionMode = false;
                                        _selectedIds.clear();
                                      });
                                    }
                                  },
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            icon: const Icon(Icons.stop_circle_outlined, size: 18),
                            label: const Text('Cancel Selected'),
                            onPressed: _selectedIds.isEmpty
                                ? null
                                : () async {
                                    final ids = Set<String>.from(_selectedIds);
                                    await ref.read(jobsProvider.notifier).cancelSelectedJobs(ids);
                                    if (mounted) {
                                      setState(() {
                                        _selectionMode = false;
                                        _selectedIds.clear();
                                      });
                                    }
                                  },
                          ),
                          const SizedBox(width: 8),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
                            icon: const Icon(Icons.delete_outline_rounded, size: 18),
                            label: const Text('Delete Selected'),
                            onPressed: _selectedIds.isEmpty
                                ? null
                                : () async {
                                    final count = _selectedIds.length;
                                    final confirmed = await showDialog<bool>(
                                          context: context,
                                          builder: (ctx) => AlertDialog(
                                            title: const Text('Remove Queue Entries?'),
                                            content: Text(
                                              'Remove $count selected queue entry/entries?\n\n'
                                              'Your original source video/audio files and saved subtitle projects will NOT be deleted.',
                                            ),
                                            actions: [
                                              TextButton(
                                                onPressed: () => Navigator.pop(ctx, false),
                                                child: const Text('Cancel'),
                                              ),
                                              FilledButton(
                                                style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
                                                onPressed: () => Navigator.pop(ctx, true),
                                                child: const Text('Remove'),
                                              ),
                                            ],
                                          ),
                                        ) ??
                                        false;
                                    if (confirmed && mounted) {
                                      final ids = Set<String>.from(_selectedIds);
                                      await ref.read(jobsProvider.notifier).deleteSelectedJobs(ids);
                                      if (mounted) {
                                        setState(() {
                                          _selectionMode = false;
                                          _selectedIds.clear();
                                        });
                                      }
                                    }
                                  },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            )
          : null,
      floatingActionButton: _selectionMode
          ? null
          : FloatingActionButton.extended(
              onPressed: () => context.push('/new-project'),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add Media'),
            ),
      body: jobsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.error_outline_rounded, size: 48, color: Colors.redAccent),
                const SizedBox(height: 12),
                Text('Error loading queue: $err', textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton.tonal(
                  onPressed: () => ref.read(jobsProvider.notifier).loadJobs(),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
        data: (jobs) {
          if (jobs.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 80,
                      height: 80,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary.withAlpha(25),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.task_alt_rounded, size: 44, color: theme.colorScheme.primary),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Queue is Idle',
                      style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Add one or more videos/audio files to transcribe and translate in the background.',
                      style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 24),
                    FilledButton.icon(
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('New Transcription'),
                      onPressed: () => context.push('/new-project'),
                    ),
                  ],
                ),
              ),
            );
          }

          final activeJobs = jobs.where((j) => j.stage.isActive).toList();
          final avgProgress = activeJobs.isEmpty
              ? 0.0
              : activeJobs.fold<double>(0.0, (s, j) => s + j.progress) / activeJobs.length;

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
            children: [
              if (thermalCode >= 3)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.orange.withAlpha(25),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.orangeAccent),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.thermostat_rounded, color: Colors.orangeAccent),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Thermal Guard Active ($thermalLabel): CPU threads reduced automatically.',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              if (activeJobs.isNotEmpty) ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Overall Queue (${activeJobs.length} active/queued)',
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            Text('${(avgProgress * 100).round()}%', style: const TextStyle(fontWeight: FontWeight.bold)),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(value: avgProgress, minHeight: 6),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              ...jobs.asMap().entries.map((entry) {
                final index = entry.key;
                final job = entry.value;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _ModernJobCard(
                    job: job,
                    selectionMode: _selectionMode,
                    selected: _selectedIds.contains(job.id),
                    onToggleSelect: () {
                      setState(() {
                        if (_selectedIds.contains(job.id)) {
                          _selectedIds.remove(job.id);
                        } else {
                          _selectedIds.add(job.id);
                        }
                      });
                    },
                    onMoveUp: job.stage == JobStage.queued && index > 0
                        ? () => ref.read(jobsProvider.notifier).reorderPriority(job.id, (job.priority - 15).clamp(1, 999))
                        : null,
                    onMoveDown: job.stage == JobStage.queued && index < jobs.length - 1
                        ? () => ref.read(jobsProvider.notifier).reorderPriority(job.id, (job.priority + 15).clamp(1, 999))
                        : null,
                    onTap: () {
                      if (_selectionMode) {
                        setState(() {
                          if (_selectedIds.contains(job.id)) {
                            _selectedIds.remove(job.id);
                          } else {
                            _selectedIds.add(job.id);
                          }
                        });
                        return;
                      }
                      showModalBottomSheet(
                        context: context,
                        isScrollControlled: true,
                        backgroundColor: theme.cardTheme.color,
                        shape: const RoundedRectangleBorder(
                          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                        ),
                        builder: (ctx) => JobDetailsSheet(
                          job: job,
                          onRetry: () => ref.read(jobsProvider.notifier).retryJob(job.id),
                          onPause: () => ref.read(jobsProvider.notifier).pauseJob(job.id),
                          onResume: () => ref.read(jobsProvider.notifier).resumeJob(job.id),
                          onCancel: () => ref.read(jobsProvider.notifier).cancelJob(job.id),
                          onDelete: () => ref.read(jobsProvider.notifier).deleteJob(job.id),
                        ),
                      );
                    },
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

class _ModernJobCard extends ConsumerWidget {
  final ProcessingJob job;
  final bool selectionMode;
  final bool selected;
  final VoidCallback onToggleSelect;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final VoidCallback onTap;

  const _ModernJobCard({
    required this.job,
    required this.selectionMode,
    required this.selected,
    required this.onToggleSelect,
    this.onMoveUp,
    this.onMoveDown,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);

    Color statusColor;
    IconData statusIcon;
    String statusLabel;

    switch (job.stage) {
      case JobStage.queued:
        statusColor = const Color(0xFFF59E0B);
        statusIcon = Icons.hourglass_top_rounded;
        statusLabel = 'Queued';
        break;
      case JobStage.preparing:
        statusColor = const Color(0xFF06B6D4);
        statusIcon = Icons.tune_rounded;
        statusLabel = 'Preparing';
        break;
      case JobStage.extractingAudio:
        statusColor = const Color(0xFF06B6D4);
        statusIcon = Icons.graphic_eq_rounded;
        statusLabel = 'Extracting Audio';
        break;
      case JobStage.running:
      case JobStage.transcribing:
        statusColor = const Color(0xFF6366F1);
        statusIcon = Icons.record_voice_over_rounded;
        statusLabel = 'Transcribing';
        break;
      case JobStage.translating:
        statusColor = const Color(0xFF8B5CF6);
        statusIcon = Icons.translate_rounded;
        statusLabel = 'Translating';
        break;
      case JobStage.formatting:
        statusColor = const Color(0xFF3B82F6);
        statusIcon = Icons.auto_awesome_rounded;
        statusLabel = 'Formatting';
        break;
      case JobStage.paused:
        statusColor = Colors.orangeAccent;
        statusIcon = Icons.pause_circle_outline_rounded;
        statusLabel = 'Paused';
        break;
      case JobStage.recoverable:
        statusColor = const Color(0xFFF59E0B);
        statusIcon = Icons.replay_rounded;
        statusLabel = 'Interrupted (Recoverable)';
        break;
      case JobStage.completed:
        statusColor = const Color(0xFF10B981);
        statusIcon = Icons.check_circle_rounded;
        statusLabel = 'Completed';
        break;
      case JobStage.failed:
        statusColor = const Color(0xFFEF4444);
        statusIcon = Icons.error_rounded;
        statusLabel = 'Failed';
        break;
      case JobStage.cancelled:
        statusColor = Colors.grey;
        statusIcon = Icons.cancel_rounded;
        statusLabel = 'Cancelled';
        break;
    }

    final isProcessing = job.stage.isActive;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (selectionMode)
                    Checkbox(value: selected, onChanged: (_) => onToggleSelect())
                  else
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: statusColor.withAlpha(35),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(statusIcon, color: statusColor, size: 22),
                    ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          job.title,
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Text(
                              '$statusLabel · ${job.executionMode.displayName}',
                              style: TextStyle(color: statusColor, fontSize: 12, fontWeight: FontWeight.w600),
                            ),
                            if (isProcessing) ...[
                              const SizedBox(width: 8),
                              Text('${(job.progress * 100).toInt()}%', style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.bold)),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (job.stage == JobStage.completed)
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                      label: const Text('Open'),
                      onPressed: () => context.push('/editor/${job.projectId}'),
                    )
                  else if (job.stage == JobStage.paused || job.stage == JobStage.recoverable)
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(Icons.play_arrow_rounded, size: 16),
                      label: const Text('Resume'),
                      onPressed: () => ref.read(jobsProvider.notifier).resumeJob(job.id),
                    )
                  else if (job.stage == JobStage.failed)
                    IconButton(
                      icon: const Icon(Icons.refresh_rounded, color: Colors.amber),
                      onPressed: () => ref.read(jobsProvider.notifier).retryJob(job.id),
                    )
                  else if (job.stage == JobStage.queued)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (onMoveUp != null)
                          IconButton(icon: const Icon(Icons.arrow_upward_rounded, size: 18), onPressed: onMoveUp),
                        if (onMoveDown != null)
                          IconButton(icon: const Icon(Icons.arrow_downward_rounded, size: 18), onPressed: onMoveDown),
                      ],
                    )
                  else if (isProcessing)
                    IconButton(
                      icon: const Icon(Icons.pause_rounded),
                      tooltip: 'Pause',
                      onPressed: () => ref.read(jobsProvider.notifier).pauseJob(job.id),
                    ),
                ],
              ),
              if (job.currentStep != null) ...[
                const SizedBox(height: 10),
                Text(
                  job.currentStep!,
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
              if (isProcessing) ...[
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: job.progress > 0 ? job.progress : null,
                    minHeight: 6,
                    backgroundColor: theme.colorScheme.surfaceContainerHighest,
                    valueColor: AlwaysStoppedAnimation<Color>(statusColor),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    if (job.formattedElapsed != null)
                      Text('Elapsed: ${job.formattedElapsed}', style: theme.textTheme.labelSmall),
                    if (job.formattedEta != null)
                      Text('ETA: ~${job.formattedEta}', style: theme.textTheme.labelSmall?.copyWith(color: statusColor)),
                    if (job.currentChunk != null && job.totalChunks != null && job.totalChunks! > 1)
                      Text('Chunk ${job.currentChunk}/${job.totalChunks}', style: theme.textTheme.labelSmall),
                    if (job.rtf != null && job.rtf! > 0)
                      Text('RTF ${job.rtf!.toStringAsFixed(2)}x', style: theme.textTheme.labelSmall),
                  ],
                ),
              ],
              if (job.errorDetails != null) ...[
                const SizedBox(height: 8),
                Text(
                  job.errorDetails!,
                  style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
