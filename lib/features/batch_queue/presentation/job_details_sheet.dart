import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../domain/entities/processing_job.dart';

class JobDetailsSheet extends StatelessWidget {
  final ProcessingJob job;
  final VoidCallback onRetry;
  final VoidCallback? onPause;
  final VoidCallback? onResume;
  final VoidCallback onCancel;
  final VoidCallback onDelete;

  const JobDetailsSheet({
    super.key,
    required this.job,
    required this.onRetry,
    this.onPause,
    this.onResume,
    required this.onCancel,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dateFormat = DateFormat('MMM d, yyyy • HH:mm:ss');

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
        left: 24,
        right: 24,
        top: 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Job Details', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
              IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
            ],
          ),
          const SizedBox(height: 12),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(job.title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            subtitle: Text('${job.executionMode.displayName} · Profile: ${job.performanceProfile.displayName} · Priority: ${job.priority}'),
          ),
          const Divider(),
          _infoRow('Current Stage', job.stage.displayName),
          _infoRow('Progress', '${(job.progress * 100).toInt()}%'),
          _infoRow('Model', job.selectedModel.toUpperCase()),
          if (job.formattedElapsed != null) _infoRow('Elapsed Time', job.formattedElapsed!),
          if (job.formattedEta != null) _infoRow('Estimated Remaining', job.formattedEta!),
          if (job.formattedAudioDuration != null) _infoRow('Audio Duration', job.formattedAudioDuration!),
          if (job.rtf != null) _infoRow('Real-Time Factor', '${job.rtf!.toStringAsFixed(2)}x'),
          if (job.currentChunk != null && job.totalChunks != null && job.totalChunks! > 1)
            _infoRow('Audio Segment', 'Chunk ${job.currentChunk} of ${job.totalChunks}'),
          if (job.currentStep != null) _infoRow('Current Step', job.currentStep!),
          _infoRow('Created', dateFormat.format(job.createdAt)),
          if (job.completedAt != null) _infoRow('Completed', dateFormat.format(job.completedAt!)),
          _infoRow('Retry Count', '${job.retryCount}'),
          if (job.errorDetails != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.red.withAlpha(25),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.red.withAlpha(80)),
              ),
              child: Text(
                'Error: ${job.errorDetails}',
                style: const TextStyle(color: Colors.redAccent, fontSize: 13),
              ),
            ),
          ],
          const SizedBox(height: 20),
          Row(
            children: [
              if (job.stage == JobStage.failed || job.stage == JobStage.cancelled) ...[
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Retry'),
                    onPressed: () {
                      Navigator.pop(context);
                      onRetry();
                    },
                  ),
                ),
                const SizedBox(width: 8),
              ],
              if ((job.stage == JobStage.paused || job.stage == JobStage.recoverable) && onResume != null) ...[
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('Resume'),
                    onPressed: () {
                      Navigator.pop(context);
                      onResume!();
                    },
                  ),
                ),
                const SizedBox(width: 8),
              ],
              if (job.stage.isActive && onPause != null) ...[
                Expanded(
                  child: FilledButton.tonalIcon(
                    icon: const Icon(Icons.pause_rounded),
                    label: const Text('Pause'),
                    onPressed: () {
                      Navigator.pop(context);
                      onPause!();
                    },
                  ),
                ),
                const SizedBox(width: 8),
              ],
              if (job.stage.isActive || job.stage == JobStage.paused) ...[
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.cancel_outlined),
                    label: const Text('Cancel'),
                    onPressed: () {
                      Navigator.pop(context);
                      onCancel();
                    },
                  ),
                ),
                const SizedBox(width: 8),
              ],
              IconButton.outlined(
                icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                tooltip: 'Delete Job Record',
                onPressed: () {
                  Navigator.pop(context);
                  onDelete();
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: Colors.grey)),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
