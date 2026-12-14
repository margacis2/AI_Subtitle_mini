import 'dart:io';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';
import '../../data/database/app_database.dart';
import 'android_storage_service.dart';

enum MediaLibraryType {
  video,
  audio,
  subtitle,
  folder,
  document;

  static MediaLibraryType fromString(String? value) {
    switch (value) {
      case 'video':
        return MediaLibraryType.video;
      case 'audio':
        return MediaLibraryType.audio;
      case 'subtitle':
        return MediaLibraryType.subtitle;
      case 'folder':
        return MediaLibraryType.folder;
      default:
        return MediaLibraryType.document;
    }
  }
}

class MediaLibraryItem {
  final String uri;
  final String name;
  final MediaLibraryType type;
  final String? mimeType;
  final int sizeBytes;
  final int? durationMs;
  final int? width;
  final int? height;
  final String? folderName;
  final DateTime modifiedAt;
  final String? thumbnailPath;
  final String? associatedProjectId;

  const MediaLibraryItem({
    required this.uri,
    required this.name,
    required this.type,
    this.mimeType,
    this.sizeBytes = 0,
    this.durationMs,
    this.width,
    this.height,
    this.folderName,
    required this.modifiedAt,
    this.thumbnailPath,
    this.associatedProjectId,
  });

  bool get isContentUri => uri.startsWith('content://');

  String get formattedSize {
    if (sizeBytes <= 0) return '--';
    final mb = sizeBytes / (1024 * 1024);
    if (mb >= 1024) return '${(mb / 1024).toStringAsFixed(2)} GB';
    if (mb >= 1) return '${mb.toStringAsFixed(1)} MB';
    return '${(sizeBytes / 1024).toStringAsFixed(0)} KB';
  }

  String get formattedDuration {
    if (durationMs == null || durationMs! <= 0) return '';
    final totalSec = durationMs! ~/ 1000;
    final h = totalSec ~/ 3600;
    final m = ((totalSec % 3600) ~/ 60).toString().padLeft(2, '0');
    final s = (totalSec % 60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  String? get resolutionLabel {
    if (width != null && height != null && width! > 0 && height! > 0) {
      return '${width}x$height';
    }
    return null;
  }

  String get formatExtension {
    final ext = p.extension(name).replaceFirst('.', '').toUpperCase();
    return ext.isEmpty ? (mimeType ?? 'FILE') : ext;
  }

  MediaLibraryItem copyWith({
    String? thumbnailPath,
    String? associatedProjectId,
  }) {
    return MediaLibraryItem(
      uri: uri,
      name: name,
      type: type,
      mimeType: mimeType,
      sizeBytes: sizeBytes,
      durationMs: durationMs,
      width: width,
      height: height,
      folderName: folderName,
      modifiedAt: modifiedAt,
      thumbnailPath: thumbnailPath ?? this.thumbnailPath,
      associatedProjectId: associatedProjectId ?? this.associatedProjectId,
    );
  }

  factory MediaLibraryItem.fromPlatformMap(Map<dynamic, dynamic> map) {
    final modMs = (map['modifiedMs'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch;
    return MediaLibraryItem(
      uri: map['uri'] as String? ?? '',
      name: map['name'] as String? ?? 'Unknown',
      type: MediaLibraryType.fromString(map['mediaType'] as String?),
      mimeType: map['mimeType'] as String?,
      sizeBytes: (map['sizeBytes'] as num?)?.toInt() ?? 0,
      durationMs: (map['durationMs'] as num?)?.toInt(),
      width: (map['width'] as num?)?.toInt(),
      height: (map['height'] as num?)?.toInt(),
      folderName: map['folderName'] as String?,
      modifiedAt: DateTime.fromMillisecondsSinceEpoch(modMs),
    );
  }
}

class MediaLibraryService {
  static final MediaLibraryService _instance = MediaLibraryService._internal();
  factory MediaLibraryService() => _instance;
  MediaLibraryService._internal();

  static const MethodChannel _channel = MethodChannel('com.aisubtitle.ai_sub_mini/media_library');
  final AppDatabase _db = AppDatabase();

  Future<bool> ensureMediaPermissions() async {
    if (!Platform.isAndroid) return true;
    try {
      final statuses = await [
        Permission.videos,
        Permission.audio,
        Permission.storage,
      ].request();
      return (statuses[Permission.videos]?.isGranted ?? false) ||
          (statuses[Permission.audio]?.isGranted ?? false) ||
          (statuses[Permission.storage]?.isGranted ?? false);
    } catch (_) {
      return false;
    }
  }

  Future<List<MediaLibraryItem>> queryMediaStore({
    String filterType = 'all',
    int limit = 250,
  }) async {
    if (!Platform.isAndroid) return [];
    try {
      final raw = await _channel.invokeListMethod<dynamic>('queryMediaStore', {
        'filterType': filterType,
        'limit': limit,
      });
      if (raw == null) return [];
      return raw
          .whereType<Map>()
          .map((m) => MediaLibraryItem.fromPlatformMap(m))
          .where((item) => item.uri.isNotEmpty)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<String?> getVideoThumbnail(String uri) async {
    if (!Platform.isAndroid || uri.isEmpty) return null;
    try {
      return await _channel.invokeMethod<String>('getVideoThumbnail', {'uri': uri});
    } catch (_) {
      return null;
    }
  }

  Future<List<MediaLibraryItem>> pickDocuments({bool allowMultiple = true}) async {
    if (!Platform.isAndroid) return [];
    try {
      final raw = await _channel.invokeListMethod<dynamic>('pickDocuments', {
        'allowMultiple': allowMultiple,
      });
      if (raw == null) return [];
      final items = raw.whereType<Map>().map(MediaLibraryItem.fromPlatformMap).toList();
      for (final item in items) {
        await _db.recordRecentMediaItem({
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
      }
      return items;
    } catch (_) {
      return [];
    }
  }

  Future<({String uri, String displayName})?> pickAndPersistFolder() async {
    final picked = await AndroidStorageService.pickDirectory();
    if (picked == null || picked['uri'] == null) return null;
    final uri = picked['uri']!;
    final name = picked['displayName'] ?? 'Selected Folder';
    await _db.saveGrantedFolder(uri, name);
    return (uri: uri, displayName: name);
  }

  Future<List<MediaLibraryItem>> listFolderContents(String treeUri) async {
    if (!Platform.isAndroid) return [];
    final raw = await _channel.invokeListMethod<dynamic>('listFolderContents', {
      'treeUri': treeUri,
    });
    if (raw == null) return [];
    return raw.whereType<Map>().map(MediaLibraryItem.fromPlatformMap).toList();
  }

  /// Resolves a `content://` URI to a cached local file path (streaming copy)
  /// ONLY when a native path is needed by FFmpeg or C++ processing.
  Future<String> materializeToLocalPath(String uriOrPath, {String? fileName}) async {
    if (!uriOrPath.startsWith('content://')) {
      return uriOrPath;
    }
    final path = await _channel.invokeMethod<String>('materializeUriToCache', {
      'uri': uriOrPath,
      'fileName': fileName,
    });
    if (path == null || path.isEmpty) {
      throw Exception('Failed to access content URI: $uriOrPath');
    }
    return path;
  }

  Future<String> readTextContent(String uriOrPath) async {
    if (!uriOrPath.startsWith('content://')) {
      return await File(uriOrPath).readAsString();
    }
    final text = await _channel.invokeMethod<String>('readTextFromUri', {'uri': uriOrPath});
    if (text == null) {
      throw Exception('Failed to read subtitle document: $uriOrPath');
    }
    return text;
  }

  Future<bool> checkUriReadable(String uriOrPath) async {
    if (!uriOrPath.startsWith('content://')) {
      return File(uriOrPath).existsSync();
    }
    try {
      return await _channel.invokeMethod<bool>('checkUriReadable', {'uri': uriOrPath}) ?? false;
    } catch (_) {
      return false;
    }
  }
}
