import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/shell/main_shell.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../app/theme/liquid_glass_chrome.dart';
import '../../../core/services/app_update_service.dart';
import '../../../core/utils/app_haptics.dart';
import '../../../domain/entities/processing_job.dart';
import '../../../domain/entities/project.dart';
import '../../providers.dart';

/// Root entry widget hosting the 5-tab Studio Shell (Home, Library, Create,
/// Processing, Settings).
class HomeScreen extends StatelessWidget {
  final int initialTab;

  const HomeScreen({super.key, this.initialTab = 0});

  @override
  Widget build(BuildContext context) {
    return MainShell(
      initialIndex: initialTab,
      homeBuilder: (switchTab) => _HomeOverviewTab(onSwitchTab: switchTab),
    );
  }
}

class _HomeOverviewTab extends ConsumerWidget {
  final void Function(int tabIndex) onSwitchTab;

  const _HomeOverviewTab({required this.onSwitchTab});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final projectsAsync = ref.watch(projectsProvider);
    final jobsAsync = ref.watch(jobsProvider);
    final modelsAsync = ref.watch(whisperModelsProvider);
    final packsAsync = ref.watch(languagePacksProvider);
    final activeServerAsync = ref.watch(activeServerConfigProvider);
    final diagAsync = ref.watch(diagnosticsProvider);

    final dividerColor = isDark ? AppTokens.darkDivider : AppTokens.lightDivider;
    final elevatedBg =
        isDark ? AppTokens.darkSurfaceElevated : AppTokens.lightSurfaceElevated;

    return Scaffold(
      appBar: StudioAppBar(
        titleSpacing: AppTokens.space16,
        title: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: AppTokens.brandPrimary,
                borderRadius: BorderRadius.circular(AppTokens.radiusSm),
              ),
              child: const Icon(
                Icons.subtitles_rounded,
                size: 18,
                color: Colors.white,
              ),
            ),
            const SizedBox(width: AppTokens.space12),
            const Text('AI Sub Mini'),
            const SizedBox(width: AppTokens.space8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: AppTokens.brandPrimary.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Text(
                AppUpdateService.currentVersion,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppTokens.brandPrimaryLight,
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.memory_rounded),
            tooltip: 'AI Models',
            onPressed: () => context.push('/models'),
          ),
          IconButton(
            icon: const Icon(Icons.translate_rounded),
            tooltip: 'Language Packs',
            onPressed: () => context.push('/language-packs'),
          ),
          IconButton(
            icon: const Icon(Icons.cloud_outlined),
            tooltip: 'Cloud & Server AI',
            onPressed: () => context.push('/cloud-server'),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(projectsProvider);
          ref.invalidate(jobsProvider);
          ref.invalidate(whisperModelsProvider);
          ref.invalidate(activeServerConfigProvider);
          ref.invalidate(diagnosticsProvider);
        },
        child: CustomScrollView(
          slivers: [
            // 1. Primary Studio Actions
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppTokens.space16,
                  AppTokens.space12,
                  AppTokens.space16,
                  AppTokens.space8,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: FilledButton.icon(
                            onPressed: () {
                              AppHaptics.light();
                              onSwitchTab(2);
                            },
                            icon: const Icon(Icons.mic_rounded, size: 18),
                            label: const Text('New Transcription'),
                          ),
                        ),
                        const SizedBox(width: AppTokens.space8),
                        Expanded(
                          flex: 2,
                          child: FilledButton.tonalIcon(
                            onPressed: () => onSwitchTab(1),
                            icon: const Icon(Icons.video_library_outlined, size: 18),
                            label: const Text('Import'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppTokens.space8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => onSwitchTab(3),
                            icon: const Icon(Icons.queue_play_next_rounded, size: 18),
                            label: const Text('Batch Queue'),
                          ),
                        ),
                        const SizedBox(width: AppTokens.space8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => context.push('/cloud-server'),
                            icon: const Icon(Icons.dns_outlined, size: 18),
                            label: Text(
                              activeServerAsync.maybeWhen(
                                data: (s) => s != null ? s.name : 'Cloud / Server',
                                orElse: () => 'Cloud / Server',
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            // 2. Continue Editing (Latest Project)
            SliverToBoxAdapter(
              child: projectsAsync.when(
                data: (projects) {
                  if (projects.isEmpty) return const SizedBox.shrink();
                  final latest = projects.first;
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppTokens.space16,
                      AppTokens.space16,
                      AppTokens.space16,
                      AppTokens.space4,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SectionHeader(title: 'Continue Editing'),
                        InkWell(
                          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                          onTap: () => context.push('/editor/${latest.id}'),
                          child: Container(
                            padding: const EdgeInsets.all(AppTokens.space16),
                            decoration: BoxDecoration(
                              color: elevatedBg,
                              borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                              border: Border.all(
                                color: AppTokens.brandPrimary.withValues(alpha: 0.32),
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: AppTokens.brandPrimary.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                                  ),
                                  child: const Icon(
                                    Icons.play_arrow_rounded,
                                    color: AppTokens.brandPrimaryLight,
                                    size: 26,
                                  ),
                                ),
                                const SizedBox(width: AppTokens.space12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        latest.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.titleMedium,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${latest.cueCount} cues • ${latest.sourceLanguage.toUpperCase()}'
                                        '${latest.targetLanguage != null ? ' → ${latest.targetLanguage!.toUpperCase()}' : ''}',
                                        style: theme.textTheme.bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(Icons.chevron_right_rounded),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
                loading: () => const SizedBox.shrink(),
                error: (_, _) => const SizedBox.shrink(),
              ),
            ),

            // 3. Recent Processing Activity (only when jobs exist)
            SliverToBoxAdapter(
              child: jobsAsync.maybeWhen(
                data: (jobs) {
                  if (jobs.isEmpty) return const SizedBox.shrink();
                  final recentJobs = jobs.take(3).toList();
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppTokens.space16,
                      AppTokens.space16,
                      AppTokens.space16,
                      0,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SectionHeader(
                          title: 'Recent Activity',
                          trailing: TextButton(
                            onPressed: () => onSwitchTab(3),
                            child: const Text('View Queue'),
                          ),
                        ),
                        ...recentJobs.map((job) => _JobActivityRow(
                              job: job,
                              dividerColor: dividerColor,
                              onTap: () => onSwitchTab(3),
                            )),
                      ],
                    ),
                  );
                },
                orElse: () => const SizedBox.shrink(),
              ),
            ),

            // 4. Recent Projects
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppTokens.space16,
                  AppTokens.space20,
                  AppTokens.space16,
                  AppTokens.space4,
                ),
                child: SectionHeader(
                  title: 'Recent Projects',
                  trailing: TextButton(
                    onPressed: () => onSwitchTab(1),
                    child: const Text('Library'),
                  ),
                ),
              ),
            ),
            projectsAsync.when(
              loading: () => const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(AppTokens.space24),
                  child: Center(child: CircularProgressIndicator()),
                ),
              ),
              error: (err, _) => SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(AppTokens.space16),
                  child: Text('Unable to load projects: $err'),
                ),
              ),
              data: (projects) {
                if (projects.isEmpty) {
                  return SliverToBoxAdapter(
                    child: StudioEmptyState(
                      icon: Icons.subtitles_outlined,
                      title: 'No subtitle projects yet',
                      message:
                          'Import a video or audio file from your Library or start a new transcription.',
                      actionLabel: 'Start Transcription',
                      onAction: () => onSwitchTab(2),
                    ),
                  );
                }
                final shown = projects.take(6).toList();
                return SliverList.separated(
                  itemCount: shown.length,
                  separatorBuilder: (_, _) => Divider(
                    height: 1,
                    indent: AppTokens.space16,
                    endIndent: AppTokens.space16,
                    color: dividerColor,
                  ),
                  itemBuilder: (context, index) {
                    final project = shown[index];
                    return _ProjectListRow(
                      project: project,
                      onTap: () => context.push('/editor/${project.id}'),
                      onDelete: () =>
                          ref.read(projectsProvider.notifier).deleteProject(project.id),
                    );
                  },
                );
              },
            ),

            // 5. Installed AI Models & Storage Strip
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppTokens.space16,
                  AppTokens.space24,
                  AppTokens.space16,
                  AppTokens.space32,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SectionHeader(title: 'Engine & Storage'),
                    Material(
                      color: elevatedBg,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                        side: BorderSide(color: dividerColor),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          ListTile(
                            leading: const Icon(Icons.memory_rounded),
                            title: const Text('Whisper Speech Models'),
                            subtitle: Text(
                              modelsAsync.maybeWhen(
                                data: (models) {
                                  final installed =
                                      models.where((m) => m.isInstalled).length;
                                  return '$installed of ${models.length} models installed';
                                },
                                orElse: () => 'Checking local models...',
                              ),
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () => context.push('/models'),
                          ),
                          Divider(height: 1, color: dividerColor),
                          ListTile(
                            leading: const Icon(Icons.translate_rounded),
                            title: const Text('Translation Packs'),
                            subtitle: Text(
                              packsAsync.maybeWhen(
                                data: (packs) {
                                  final installed =
                                      packs.where((p) => p.isInstalled).length;
                                  return '$installed offline language packs ready';
                                },
                                orElse: () => 'Checking translation packs...',
                              ),
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () => context.push('/language-packs'),
                          ),
                          Divider(height: 1, color: dividerColor),
                          ListTile(
                            leading: const Icon(Icons.cloud_queue_rounded),
                            title: const Text('Cloud & Browser Transcription'),
                            subtitle: const Text('Google Colab, Kaggle Notebooks, EarScribe & Whisper Web'),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () => context.push('/colab'),
                          ),
                          Divider(height: 1, color: dividerColor),
                          ListTile(
                            leading: const Icon(Icons.sd_storage_outlined),
                            title: const Text('Storage & Diagnostics'),
                            subtitle: Text(
                              diagAsync.maybeWhen(
                                data: (d) =>
                                    '${(d.internalFreeBytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB free • ${(d.totalRamBytes / (1024 * 1024)).round()} MB RAM • ${d.cpuArchitecture}',
                                orElse: () => 'Inspect device capabilities',
                              ),
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () => context.push('/diagnostics'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _JobActivityRow extends StatelessWidget {
  final ProcessingJob job;
  final Color dividerColor;
  final VoidCallback onTap;

  const _JobActivityRow({
    required this.job,
    required this.dividerColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pct = (job.progress.clamp(0.0, 1.0) * 100).round();
    final isRunning = job.stage != JobStage.completed &&
        job.stage != JobStage.failed &&
        job.stage != JobStage.cancelled;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppTokens.space8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  job.stage == JobStage.completed
                      ? Icons.check_circle_outline_rounded
                      : job.stage == JobStage.failed
                          ? Icons.error_outline_rounded
                          : Icons.sync_rounded,
                  size: 18,
                  color: job.stage == JobStage.completed
                      ? AppTokens.success
                      : job.stage == JobStage.failed
                          ? AppTokens.danger
                          : AppTokens.brandAccent,
                ),
                const SizedBox(width: AppTokens.space8),
                Expanded(
                  child: Text(
                    job.projectName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: AppTokens.space8),
                Text(
                  job.stage == JobStage.completed ? 'Done' : '$pct%',
                  style: theme.textTheme.labelMedium,
                ),
              ],
            ),
            if (isRunning) ...[
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: job.progress > 0 ? job.progress.clamp(0.0, 1.0) : null,
                minHeight: 3,
              ),
            ],
            const SizedBox(height: 4),
            Text(
              job.statusMessage ?? job.stage.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            Divider(height: 1, color: dividerColor),
          ],
        ),
      ),
    );
  }
}

class _ProjectListRow extends StatelessWidget {
  final Project project;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const _ProjectListRow({
    required this.project,
    required this.onTap,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dateStr = DateFormat('MMM d, HH:mm').format(project.updatedAt);

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppTokens.space16,
        vertical: AppTokens.space4,
      ),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: AppTokens.brandPrimary.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        ),
        child: const Icon(
          Icons.subtitles_outlined,
          color: AppTokens.brandPrimaryLight,
          size: 20,
        ),
      ),
      title: Text(
        project.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        '${project.cueCount} cues • ${project.sourceLanguage.toUpperCase()}'
        '${project.targetLanguage != null ? ' → ${project.targetLanguage!.toUpperCase()}' : ''}'
        ' • $dateStr',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall,
      ),
      trailing: PopupMenuButton<String>(
        onSelected: (v) {
          if (v == 'open') onTap();
          if (v == 'delete') onDelete();
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'open', child: Text('Open Editor')),
          PopupMenuItem(value: 'delete', child: Text('Delete Project')),
        ],
      ),
      onTap: onTap,
    );
  }
}
