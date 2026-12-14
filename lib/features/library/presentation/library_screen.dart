import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../app/theme/app_tokens.dart';
import '../../../app/theme/liquid_glass_chrome.dart';
import '../../../data/database/app_database.dart';
import '../../../data/serializers/ass_serializer.dart';
import '../../../data/serializers/srt_serializer.dart';
import '../../../data/serializers/txt_serializer.dart';
import '../../../data/serializers/vtt_serializer.dart';
import '../../../domain/entities/processing_job.dart';
import '../../../domain/entities/project.dart';
import '../../../domain/entities/subtitle_cue.dart';
import '../../../native/storage/media_library_service.dart';
import '../../providers.dart';

enum LibraryFilter { all, videos, audio, subtitles, folders, projects }

enum LibrarySortBy { date, name, size }

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  final MediaLibraryService _libService = MediaLibraryService();
  final TextEditingController _searchCtrl = TextEditingController();
  final Map<String, String?> _thumbCache = {};

  LibraryFilter _filter = LibraryFilter.all;
  LibrarySortBy _sortBy = LibrarySortBy.date;
  bool _isGrid = false;
  bool _isLoading = true;
  bool _permissionDenied = false;
  String? _errorMessage;
  String _searchQuery = '';

  List<MediaLibraryItem> _mediaStoreItems = [];
  List<MediaLibraryItem> _recentDocs = [];
  List<Map<String, dynamic>> _grantedFolders = [];

  // Folder drill-down stack: [{uri, name}]
  final List<({String uri, String name})> _folderStack = [];
  List<MediaLibraryItem> _currentFolderItems = [];

  // Multi-select
  bool _multiSelect = false;
  final Set<String> _selectedUris = {};

  @override
  void initState() {
    super.initState();
    _loadLibrary();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadLibrary() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final hasPerm = await _libService.ensureMediaPermissions();
      final mediaItems = hasPerm ? await _libService.queryMediaStore() : <MediaLibraryItem>[];
      final folders = await AppDatabase().getGrantedFolders();
      final recentsRaw = await AppDatabase().getRecentMediaItems();
      final recents = recentsRaw
          .map((r) => MediaLibraryItem(
                uri: r['uri'] as String,
                name: r['name'] as String,
                type: MediaLibraryType.fromString(r['media_type'] as String?),
                mimeType: r['mime_type'] as String?,
                sizeBytes: (r['size_bytes'] as num?)?.toInt() ?? 0,
                durationMs: (r['duration_ms'] as num?)?.toInt(),
                width: (r['width'] as num?)?.toInt(),
                height: (r['height'] as num?)?.toInt(),
                folderName: r['folder_name'] as String?,
                modifiedAt: DateTime.tryParse(r['last_accessed_at'] as String? ?? '') ?? DateTime.now(),
              ))
          .toList();

      if (!mounted) return;
      setState(() {
        _permissionDenied = !hasPerm;
        _mediaStoreItems = mediaItems;
        _grantedFolders = folders;
        _recentDocs = recents;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString();
        _isLoading = false;
      });
    }
  }

  Future<void> _openFolder(String treeUri, String displayName, {bool push = true}) async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final items = await _libService.listFolderContents(treeUri);
      if (!mounted) return;
      setState(() {
        if (push) {
          _folderStack.add((uri: treeUri, name: displayName));
        }
        _currentFolderItems = items;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString().contains('revoked') || e.toString().contains('PERMISSION')
            ? 'Folder access was revoked or the folder was deleted. You can re-grant access or remove it.'
            : 'Could not read folder: $e';
        _isLoading = false;
      });
    }
  }

  Future<void> _addFolder() async {
    final picked = await _libService.pickAndPersistFolder();
    if (picked != null) {
      await _loadLibrary();
      if (mounted) {
        setState(() => _filter = LibraryFilter.folders);
        await _openFolder(picked.uri, picked.displayName);
      }
    }
  }

  Future<void> _importDocuments() async {
    final items = await _libService.pickDocuments(allowMultiple: true);
    if (items.isEmpty) return;
    await _loadLibrary();
    if (!mounted) return;

    if (items.length == 1) {
      final item = items.first;
      if (item.type == MediaLibraryType.subtitle) {
        await _openSubtitleInEditor(item);
      } else {
        await _queueItemsForTranscription([item]);
      }
    } else {
      final mediaItems = items.where((i) => i.type == MediaLibraryType.video || i.type == MediaLibraryType.audio).toList();
      if (mediaItems.isNotEmpty) {
        await _queueItemsForTranscription(mediaItems);
      }
    }
  }

  Future<void> _openSubtitleInEditor(MediaLibraryItem item) async {
    try {
      final readable = await _libService.checkUriReadable(item.uri);
      if (!readable) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Subtitle file is no longer accessible or permission was revoked.')),
          );
        }
        return;
      }

      var content = await _libService.readTextContent(item.uri);
      if (content.isNotEmpty && content.codeUnitAt(0) == 0xFEFF) {
        content = content.substring(1);
      }
      final projectId = const Uuid().v4();
      final ext = p.extension(item.name).toLowerCase();
      List<SubtitleCue> cues;
      if (ext == '.vtt') {
        cues = VttSerializer.parse(content, projectId: projectId);
      } else if (ext == '.ass' || ext == '.ssa') {
        cues = AssSerializer.parse(content, projectId: projectId);
      } else if (ext == '.txt') {
        cues = TxtSerializer.parse(content, projectId: projectId);
      } else {
        cues = SrtSerializer.parse(content, projectId: projectId);
      }

      final now = DateTime.now();
      final project = Project(
        id: projectId,
        name: p.basenameWithoutExtension(item.name),
        createdAt: now,
        updatedAt: now,
        subtitleFilePath: item.uri,
        sourceLanguage: 'en',
        cueCount: cues.length,
        status: ProjectStatus.ready,
      );
      await ref.read(projectsProvider.notifier).addOrUpdateProject(project);
      await AppDatabase().replaceCuesForProject(projectId, cues);
      if (mounted) context.push('/editor/$projectId');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed to open subtitle: $e')));
      }
    }
  }

  Future<void> _queueItemsForTranscription(List<MediaLibraryItem> items) async {
    final settings = ref.read(settingsProvider);
    final models = await ref.read(whisperModelsProvider.future);
    final hasInstalled = models.any((m) => m.isInstalled);

    if (!hasInstalled && settings.defaultExecutionMode.name == 'local') {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Download a Whisper speech model first before transcribing locally.'),
            action: SnackBarAction(label: 'Models', onPressed: () => context.push('/models')),
          ),
        );
      }
      return;
    }

    final db = AppDatabase();
    final now = DateTime.now();
    final jobs = <ProcessingJob>[];

    for (int i = 0; i < items.length; i++) {
      final item = items[i];
      if (!await _libService.checkUriReadable(item.uri)) continue;

      await db.recordRecentMediaItem({
        'uri': item.uri,
        'name': item.name,
        'mediaType': item.type.name,
        'mimeType': item.mimeType,
        'sizeBytes': item.sizeBytes,
        'durationMs': item.durationMs,
        'width': item.width,
        'height': item.height,
        'folderName': item.folderName,
      });

      final projectId = const Uuid().v4();
      final project = Project(
        id: projectId,
        name: p.basenameWithoutExtension(item.name),
        createdAt: now,
        updatedAt: now,
        mediaPath: item.uri,
        sourceLanguage: 'auto',
        durationMs: item.durationMs,
        selectedModel: settings.selectedModelId,
        status: ProjectStatus.created,
        executionMode: settings.defaultExecutionMode,
        outputMode: settings.defaultOutputMode,
      );
      await ref.read(projectsProvider.notifier).addOrUpdateProject(project);

      jobs.add(ProcessingJob(
        id: const Uuid().v4(),
        projectId: projectId,
        title: project.name,
        stage: JobStage.queued,
        progress: 0.0,
        currentStep: 'Queued from Media Library',
        createdAt: now.add(Duration(milliseconds: i)),
        inputPath: item.uri,
        selectedModel: settings.selectedModelId,
        priority: 100 + i * 10,
        executionMode: settings.defaultExecutionMode,
        performanceProfile: settings.performanceProfile,
      ));
    }

    if (jobs.isNotEmpty) {
      await ref.read(jobsProvider.notifier).addBatchJobs(jobs);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Added ${jobs.length} file(s) to Processing Queue.')),
        );
      }
    }
    setState(() {
      _multiSelect = false;
      _selectedUris.clear();
    });
  }

  List<MediaLibraryItem> _filteredItems(List<Project> projects) {
    if (_filter == LibraryFilter.folders && _folderStack.isNotEmpty) {
      return _applySearchAndSort(_currentFolderItems);
    }

    final map = <String, MediaLibraryItem>{};
    for (final m in _mediaStoreItems) {
      map[m.uri] = m;
    }
    for (final r in _recentDocs) {
      map.putIfAbsent(r.uri, () => r);
    }
    for (final proj in projects) {
      if (proj.subtitleFilePath != null && proj.subtitleFilePath!.isNotEmpty) {
        map.putIfAbsent(
          proj.subtitleFilePath!,
          () => MediaLibraryItem(
            uri: proj.subtitleFilePath!,
            name: '${proj.name}${p.extension(proj.subtitleFilePath!).isEmpty ? '.srt' : p.extension(proj.subtitleFilePath!)}',
            type: MediaLibraryType.subtitle,
            modifiedAt: proj.updatedAt,
            associatedProjectId: proj.id,
          ),
        );
      }
    }

    var items = map.values.toList();
    switch (_filter) {
      case LibraryFilter.videos:
        items = items.where((i) => i.type == MediaLibraryType.video).toList();
        break;
      case LibraryFilter.audio:
        items = items.where((i) => i.type == MediaLibraryType.audio).toList();
        break;
      case LibraryFilter.subtitles:
        items = items.where((i) => i.type == MediaLibraryType.subtitle).toList();
        break;
      case LibraryFilter.all:
      case LibraryFilter.folders:
      case LibraryFilter.projects:
        break;
    }
    return _applySearchAndSort(items);
  }

  List<MediaLibraryItem> _applySearchAndSort(List<MediaLibraryItem> list) {
    var filtered = list;
    if (_searchQuery.isNotEmpty) {
      final q = _searchQuery.toLowerCase();
      filtered = list.where((i) => i.name.toLowerCase().contains(q) || (i.folderName?.toLowerCase().contains(q) ?? false)).toList();
    }
    filtered.sort((a, b) {
      if (a.type == MediaLibraryType.folder && b.type != MediaLibraryType.folder) return -1;
      if (a.type != MediaLibraryType.folder && b.type == MediaLibraryType.folder) return 1;
      switch (_sortBy) {
        case LibrarySortBy.name:
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        case LibrarySortBy.size:
          return b.sizeBytes.compareTo(a.sizeBytes);
        case LibrarySortBy.date:
          return b.modifiedAt.compareTo(a.modifiedAt);
      }
    });
    return filtered;
  }

  void _showDetails(MediaLibraryItem item) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(item.name, style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            _detailRow('Type', '${item.type.name.toUpperCase()} (${item.formatExtension})'),
            _detailRow('Size', item.formattedSize),
            if (item.formattedDuration.isNotEmpty) _detailRow('Duration', item.formattedDuration),
            if (item.resolutionLabel != null) _detailRow('Resolution', item.resolutionLabel!),
            if (item.folderName != null) _detailRow('Folder', item.folderName!),
            _detailRow('Modified', DateFormat('MMM d, yyyy · HH:mm').format(item.modifiedAt)),
            const SizedBox(height: 16),
            Row(
              children: [
                if (item.type == MediaLibraryType.subtitle)
                  Expanded(
                    child: FilledButton.icon(
                      icon: const Icon(Icons.edit_note_rounded),
                      label: const Text('Open in Editor'),
                      onPressed: () {
                        Navigator.pop(ctx);
                        if (item.associatedProjectId != null) {
                          context.push('/editor/${item.associatedProjectId}');
                        } else {
                          _openSubtitleInEditor(item);
                        }
                      },
                    ),
                  )
                else if (item.type == MediaLibraryType.video || item.type == MediaLibraryType.audio)
                  Expanded(
                    child: FilledButton.icon(
                      icon: const Icon(Icons.subtitles_rounded),
                      label: const Text('Transcribe Media'),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _queueItemsForTranscription([item]);
                      },
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _detailRow(String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(k, style: const TextStyle(color: Colors.grey)),
          Flexible(child: Text(v, textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w600))),
        ],
      ),
    );
  }

  Widget _buildThumbnail(MediaLibraryItem item) {
    if (item.type != MediaLibraryType.video) {
      IconData icon;
      switch (item.type) {
        case MediaLibraryType.audio:
          icon = Icons.audiotrack_rounded;
          break;
        case MediaLibraryType.subtitle:
          icon = Icons.subtitles_rounded;
          break;
        case MediaLibraryType.folder:
          icon = Icons.folder_rounded;
          break;
        default:
          icon = Icons.insert_drive_file_rounded;
      }
      return Container(
        width: 52,
        height: 44,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        ),
        child: Icon(icon, color: Theme.of(context).colorScheme.primary),
      );
    }

    if (!_thumbCache.containsKey(item.uri)) {
      _thumbCache[item.uri] = null;
      _libService.getVideoThumbnail(item.uri).then((path) {
        if (mounted && path != null) {
          setState(() => _thumbCache[item.uri] = path);
        }
      });
    }

    final thumbPath = _thumbCache[item.uri];
    if (thumbPath != null && File(thumbPath).existsSync()) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        child: Image.file(
          File(thumbPath),
          width: 64,
          height: 44,
          fit: BoxFit.cover,
        ),
      );
    }

    return Container(
      width: 64,
      height: 44,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
      ),
      child: const Icon(Icons.movie_outlined),
    );
  }

  @override
  Widget build(BuildContext context) {
    final projectsAsync = ref.watch(projectsProvider);
    final projects = projectsAsync.maybeWhen(data: (p) => p, orElse: () => const <Project>[]);
    final items = _filteredItems(projects);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: StudioAppBar(
        title: Text(_multiSelect ? '${_selectedUris.length} Selected' : 'Media Library'),
        actions: [
          if (_multiSelect) ...[
            IconButton(
              icon: const Icon(Icons.queue_play_next_rounded),
              tooltip: 'Queue Selected',
              onPressed: _selectedUris.isEmpty
                  ? null
                  : () {
                      final selected = items.where((i) => _selectedUris.contains(i.uri) && (i.type == MediaLibraryType.video || i.type == MediaLibraryType.audio)).toList();
                      _queueItemsForTranscription(selected);
                    },
            ),
            IconButton(
              icon: const Icon(Icons.close_rounded),
              onPressed: () => setState(() {
                _multiSelect = false;
                _selectedUris.clear();
              }),
            ),
          ] else ...[
            IconButton(
              icon: Icon(_isGrid ? Icons.view_list_rounded : Icons.grid_view_rounded),
              tooltip: 'Toggle Grid/List',
              onPressed: () => setState(() => _isGrid = !_isGrid),
            ),
            PopupMenuButton<LibrarySortBy>(
              icon: const Icon(Icons.sort_rounded),
              tooltip: 'Sort By',
              onSelected: (s) => setState(() => _sortBy = s),
              itemBuilder: (_) => const [
                PopupMenuItem(value: LibrarySortBy.date, child: Text('Sort by Date')),
                PopupMenuItem(value: LibrarySortBy.name, child: Text('Sort by Name')),
                PopupMenuItem(value: LibrarySortBy.size, child: Text('Sort by Size')),
              ],
            ),
            IconButton(
              icon: const Icon(Icons.checklist_rounded),
              tooltip: 'Multi-select',
              onPressed: () => setState(() => _multiSelect = true),
            ),
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              tooltip: 'Refresh',
              onPressed: _loadLibrary,
            ),
          ],
        ],
      ),
      body: Column(
        children: [
          // Search & Action Strip
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchCtrl,
                    decoration: InputDecoration(
                      hintText: 'Search videos, audio, subtitles...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      isDense: true,
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded, size: 18),
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() => _searchQuery = '');
                              },
                            )
                          : null,
                    ),
                    onChanged: (v) => setState(() => _searchQuery = v.trim()),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  icon: const Icon(Icons.create_new_folder_outlined),
                  tooltip: 'Grant Folder Access (SAF)',
                  onPressed: _addFolder,
                ),
                const SizedBox(width: 4),
                IconButton.filled(
                  icon: const Icon(Icons.file_open_outlined),
                  tooltip: 'Open Documents (SAF)',
                  onPressed: _importDocuments,
                ),
              ],
            ),
          ),

          // Filter Chips
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: LibraryFilter.values.map((f) {
                final label = switch (f) {
                  LibraryFilter.all => 'All Media',
                  LibraryFilter.videos => 'Videos',
                  LibraryFilter.audio => 'Audio',
                  LibraryFilter.subtitles => 'Subtitles',
                  LibraryFilter.folders => 'Folders',
                  LibraryFilter.projects => 'Projects',
                };
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(label),
                    selected: _filter == f,
                    onSelected: (_) {
                      setState(() {
                        _filter = f;
                        if (f != LibraryFilter.folders) _folderStack.clear();
                      });
                    },
                  ),
                );
              }).toList(),
            ),
          ),
          const Divider(height: 12),

          if (_permissionDenied && _filter != LibraryFilter.folders && _filter != LibraryFilter.projects)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Material(
                color: AppTokens.warning.withAlpha(24),
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                child: ListTile(
                  dense: true,
                  leading: const Icon(Icons.folder_off_outlined, color: AppTokens.warning),
                  title: const Text('MediaStore permission not granted', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  subtitle: const Text('Grant media permission or use SAF Open Documents / Folders.', style: TextStyle(fontSize: 11)),
                  trailing: TextButton(onPressed: _loadLibrary, child: const Text('Grant')),
                ),
              ),
            ),

          if (_filter == LibraryFilter.folders && _folderStack.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              alignment: Alignment.centerLeft,
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back_rounded, size: 20),
                    onPressed: () {
                      _folderStack.removeLast();
                      if (_folderStack.isEmpty) {
                        setState(() => _currentFolderItems = []);
                      } else {
                        final top = _folderStack.last;
                        _openFolder(top.uri, top.name, push: false);
                      }
                    },
                  ),
                  Expanded(
                    child: Text(
                      _folderStack.map((e) => e.name).join(' / '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge,
                    ),
                  ),
                ],
              ),
            ),

          Expanded(
            child: _buildContent(items, projects, theme),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(List<MediaLibraryItem> items, List<Project> projects, ThemeData theme) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_errorMessage != null) {
      return StudioEmptyState(
        icon: Icons.lock_outline_rounded,
        title: 'Access Unavailable',
        message: _errorMessage!,
        actionLabel: 'Retry',
        onAction: _loadLibrary,
      );
    }

    if (_filter == LibraryFilter.projects) {
      if (projects.isEmpty) {
        return StudioEmptyState(
          icon: Icons.movie_creation_outlined,
          title: 'No Imported Projects',
          message: 'Create a transcription or import a subtitle file to edit it here.',
          actionLabel: 'Import Document',
          onAction: _importDocuments,
        );
      }
      return ListView.separated(
        itemCount: projects.length,
        separatorBuilder: (_, _) => const Divider(indent: 16, endIndent: 16),
        itemBuilder: (ctx, i) {
          final proj = projects[i];
          return ListTile(
            leading: const Icon(Icons.subtitles_rounded),
            title: Text(proj.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text('${proj.cueCount} cues · ${proj.status.displayName} · ${proj.selectedModel}'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => context.push('/editor/${proj.id}'),
          );
        },
      );
    }

    if (_filter == LibraryFilter.folders && _folderStack.isEmpty) {
      if (_grantedFolders.isEmpty) {
        return StudioEmptyState(
          icon: Icons.folder_open_rounded,
          title: 'No Folders Added',
          message: 'Grant persistent SAF access to Movies, Downloads, or any custom folder.',
          actionLabel: 'Add Folder',
          onAction: _addFolder,
        );
      }
      return ListView.separated(
        itemCount: _grantedFolders.length,
        separatorBuilder: (_, _) => const Divider(indent: 16, endIndent: 16),
        itemBuilder: (ctx, i) {
          final f = _grantedFolders[i];
          final uri = f['uri'] as String;
          final name = f['display_name'] as String;
          return ListTile(
            leading: Icon(Icons.folder_rounded, color: theme.colorScheme.primary),
            title: Text(name),
            subtitle: Text(uri, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
            trailing: IconButton(
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () async {
                await AppDatabase().removeGrantedFolder(uri);
                await _loadLibrary();
              },
            ),
            onTap: () => _openFolder(uri, name),
          );
        },
      );
    }

    if (items.isEmpty) {
      return StudioEmptyState(
        icon: Icons.perm_media_outlined,
        title: 'No Accessible Files Found',
        message: 'Use the folder or document buttons above to browse via Storage Access Framework.',
        actionLabel: 'Browse Documents',
        onAction: _importDocuments,
      );
    }

    if (_isGrid) {
      return GridView.builder(
        padding: const EdgeInsets.all(16),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: 1.12,
        ),
        itemCount: items.length,
        itemBuilder: (ctx, i) {
          final item = items[i];
          final selected = _selectedUris.contains(item.uri);
          return InkWell(
            borderRadius: BorderRadius.circular(AppTokens.radiusMd),
            onTap: () => _handleItemTap(item),
            onLongPress: () {
              setState(() {
                _multiSelect = true;
                _selectedUris.add(item.uri);
              });
            },
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: selected ? theme.colorScheme.primaryContainer.withAlpha(90) : theme.colorScheme.surface,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                border: Border.all(
                  color: selected ? theme.colorScheme.primary : theme.colorScheme.outline,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Center(child: _buildThumbnail(item))),
                  const SizedBox(height: 8),
                  Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  Text(
                    '${item.formattedDuration.isNotEmpty ? '${item.formattedDuration} · ' : ''}${item.formattedSize}',
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          );
        },
      );
    }

    return ListView.separated(
      itemCount: items.length,
      separatorBuilder: (_, _) => const Divider(indent: 84, endIndent: 16),
      itemBuilder: (ctx, i) {
        final item = items[i];
        final selected = _selectedUris.contains(item.uri);
        final subParts = <String>[
          if (item.formattedDuration.isNotEmpty) item.formattedDuration,
          if (item.resolutionLabel != null) item.resolutionLabel!,
          item.formattedSize,
          if (item.folderName != null) item.folderName!,
        ];

        return ListTile(
          selected: selected,
          leading: _multiSelect
              ? Checkbox(
                  value: selected,
                  onChanged: (_) => _toggleSelection(item.uri),
                )
              : _buildThumbnail(item),
          title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(subParts.join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: IconButton(
            icon: const Icon(Icons.info_outline_rounded, size: 20),
            onPressed: () => _showDetails(item),
          ),
          onTap: () => _handleItemTap(item),
          onLongPress: () {
            setState(() {
              _multiSelect = true;
              _selectedUris.add(item.uri);
            });
          },
        );
      },
    );
  }

  void _toggleSelection(String uri) {
    setState(() {
      if (_selectedUris.contains(uri)) {
        _selectedUris.remove(uri);
      } else {
        _selectedUris.add(uri);
      }
    });
  }

  void _handleItemTap(MediaLibraryItem item) {
    if (_multiSelect) {
      _toggleSelection(item.uri);
      return;
    }
    if (item.type == MediaLibraryType.folder) {
      _openFolder(item.uri, item.name);
    } else if (item.type == MediaLibraryType.subtitle) {
      if (item.associatedProjectId != null) {
        context.push('/editor/${item.associatedProjectId}');
      } else {
        _openSubtitleInEditor(item);
      }
    } else {
      _showDetails(item);
    }
  }
}
