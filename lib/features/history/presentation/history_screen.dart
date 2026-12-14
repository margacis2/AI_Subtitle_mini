import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../app/theme/liquid_glass_chrome.dart';
import '../../../domain/entities/processing_job.dart';
import '../../providers.dart';

class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final jobsAsync = ref.watch(jobsProvider);
    final benchmarksAsync = ref.watch(benchmarksProvider);
    final theme = Theme.of(context);

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: const StudioAppBar(
          title: Text('Processing History & Benchmarks'),
          bottom: TabBar(
            tabs: [
              Tab(text: 'Job History'),
              Tab(text: 'Measured Benchmarks'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            // Tab 1: Job History
            jobsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('Error: $e')),
              data: (jobs) {
                final finished = jobs
                    .where((j) =>
                        j.stage == JobStage.completed ||
                        j.stage == JobStage.failed ||
                        j.stage == JobStage.cancelled)
                    .toList();
                if (finished.isEmpty) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: Text('No completed or failed processing jobs yet.'),
                    ),
                  );
                }

                return ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: finished.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (ctx, i) {
                    final job = finished[i];
                    final isOk = job.stage == JobStage.completed;
                    final color = isOk ? Colors.green : (job.stage == JobStage.failed ? Colors.redAccent : Colors.grey);

                    return Card(
                      child: ListTile(
                        leading: Icon(
                          isOk ? Icons.check_circle_rounded : Icons.error_outline_rounded,
                          color: color,
                        ),
                        title: Text(job.title, style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${job.stage.displayName} · ${job.executionMode.displayName} · Model: ${job.selectedModel}',
                              style: theme.textTheme.bodySmall,
                            ),
                            if (job.rtf != null || job.formattedElapsed != null)
                              Text(
                                'Elapsed: ${job.formattedElapsed ?? '--'} · Audio: ${job.formattedAudioDuration ?? '--'}${job.rtf != null ? ' · RTF: ${job.rtf!.toStringAsFixed(2)}x' : ''}',
                                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary),
                              ),
                            Text(
                              DateFormat('MMM d, HH:mm').format(job.completedAt ?? job.createdAt),
                              style: theme.textTheme.labelSmall,
                            ),
                          ],
                        ),
                        trailing: isOk
                            ? IconButton(
                                icon: const Icon(Icons.open_in_new_rounded),
                                onPressed: () => context.push('/editor/${job.projectId}'),
                              )
                            : IconButton(
                                icon: const Icon(Icons.refresh_rounded),
                                onPressed: () => ref.read(jobsProvider.notifier).retryJob(job.id),
                              ),
                      ),
                    );
                  },
                );
              },
            ),

            // Tab 2: Real Device Benchmarks
            benchmarksAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('Error: $e')),
              data: (records) {
                if (records.isEmpty) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: Text(
                        'No recorded benchmarks yet.\nRun a transcription job to measure actual load time, processing time, and Real-Time Factor (RTF).',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }

                return ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: records.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (ctx, i) {
                    final b = records[i];
                    final audioSec = (b.audioDurationMs / 1000.0).toStringAsFixed(1);
                    final procSec = (b.processTimeMs / 1000.0).toStringAsFixed(1);
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  '${b.modelId.toUpperCase()} · ${b.backend}',
                                  style: const TextStyle(fontWeight: FontWeight.bold),
                                ),
                                Chip(
                                  label: Text('RTF ${b.rtf.toStringAsFixed(2)}x'),
                                  visualDensity: VisualDensity.compact,
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Audio: ${audioSec}s · Load: ${b.loadTimeMs}ms · Process: ${procSec}s · Threads: ${b.threads}',
                              style: theme.textTheme.bodySmall,
                            ),
                            Text(
                              'ABI: ${b.deviceAbi} · Free RAM before run: ${b.availableRamMbBefore} MB · ${DateFormat('MMM d, HH:mm').format(b.createdAt)}',
                              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
