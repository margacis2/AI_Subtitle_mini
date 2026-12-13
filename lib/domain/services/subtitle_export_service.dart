import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../data/serializers/ass_serializer.dart';
import '../../data/serializers/srt_serializer.dart';
import '../../data/serializers/txt_serializer.dart';
import '../../data/serializers/vtt_serializer.dart';
import '../../native/storage/android_storage_service.dart';
import '../entities/performance_profile.dart';
import '../entities/subtitle_cue.dart';
import '../entities/subtitle_style.dart';

class ExportResult {
  final String pathOrUri;
  final String fileName;
  final int cueCount;
  final String format;
  final bool isPublic;
  final int byteLength;

  const ExportResult({
    required this.pathOrUri,
    required this.fileName,
    required this.cueCount,
    required this.format,
    required this.isPublic,
    required this.byteLength,
  });
}

class SubtitleExportService {
  SubtitleExportService._();

  static List<SubtitleCue> applyOutputMode(
    List<SubtitleCue> cues,
    SubtitleOutputMode mode,
  ) {
    return cues.map((c) {
      final orig = (c.originalText ?? '').trim();
      final curr = c.text.trim();
      switch (mode) {
        case SubtitleOutputMode.originalOnly:
          return c.copyWith(text: orig.isNotEmpty ? orig : curr);
        case SubtitleOutputMode.bilingual:
          if (orig.isNotEmpty && orig != curr && !curr.startsWith('$orig\n')) {
            return c.copyWith(text: '$orig\n$curr');
          }
          return c;
        case SubtitleOutputMode.translatedOnly:
          return c;
      }
    }).toList();
  }

  /// Exports cues to (.srt, .vtt, .ass, .txt) using Android MediaStore / SAF storage
  /// and validates generated content before returning success.
  static Future<ExportResult> exportToFile({
    required String projectName,
    required List<SubtitleCue> cues,
    required String format, // 'srt', 'vtt', 'ass', 'txt'
    SubtitleStyle style = const SubtitleStyle(),
    SubtitleOutputMode outputMode = SubtitleOutputMode.translatedOnly,
    bool includeTxtTimestamps = false,
    String? customFileName,
    bool saveToPublicDownloads = true,
    String? customTreeUri,
  }) async {
    if (cues.isEmpty) {
      throw StateError('Cannot export empty subtitle list.');
    }

    final preparedCues = applyOutputMode(cues, outputMode);
    final cleanFormat = format.toLowerCase().replaceAll('.', '');
    String content;

    switch (cleanFormat) {
      case 'vtt':
        content = VttSerializer.serialize(preparedCues);
        break;
      case 'ass':
      case 'ssa':
        content = AssSerializer.serialize(preparedCues, style: style);
        break;
      case 'txt':
        content = TxtSerializer.serialize(preparedCues, includeTimestamps: includeTxtTimestamps);
        break;
      case 'srt':
      default:
        content = SrtSerializer.serialize(preparedCues);
        break;
    }

    if (content.trim().isEmpty) {
      throw StateError('Generated subtitle content is empty; aborting export.');
    }

    final rawBase = (customFileName != null && customFileName.trim().isNotEmpty)
        ? customFileName.trim()
        : projectName;
    final safeName = rawBase.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    final fileName = safeName.toLowerCase().endsWith('.$cleanFormat')
        ? safeName
        : '$safeName.$cleanFormat';
    final byteLen = content.length;

    // 1. Custom Storage Access Framework (SAF) folder selected in Settings
    if (customTreeUri != null && customTreeUri.isNotEmpty) {
      final isValid = await AndroidStorageService.checkDirectoryAccess(customTreeUri);
      if (isValid) {
        final savedUri = await AndroidStorageService.saveToCustomDirectory(
          treeUri: customTreeUri,
          fileName: fileName,
          content: content,
          format: cleanFormat,
        );
        return ExportResult(
          pathOrUri: savedUri,
          fileName: fileName,
          cueCount: preparedCues.length,
          format: cleanFormat.toUpperCase(),
          isPublic: true,
          byteLength: byteLen,
        );
      }
    }

    // 2. Default Public Downloads: Download/AI Subtitles/
    if (saveToPublicDownloads) {
      final publicPath = await AndroidStorageService.saveToPublicDownloads(
        fileName: fileName,
        content: content,
        format: cleanFormat,
      );
      return ExportResult(
        pathOrUri: publicPath,
        fileName: fileName,
        cueCount: preparedCues.length,
        format: cleanFormat.toUpperCase(),
        isPublic: true,
        byteLength: byteLen,
      );
    }

    // 3. Fallback to private app documents directory with write verification
    final appDir = await getApplicationDocumentsDirectory();
    final targetFile = File(p.join(appDir.path, fileName));
    await targetFile.writeAsString(content, flush: true);
    if (!await targetFile.exists() || await targetFile.length() == 0) {
      throw FileSystemException('Export verification failed: file not written', targetFile.path);
    }
    return ExportResult(
      pathOrUri: targetFile.path,
      fileName: fileName,
      cueCount: preparedCues.length,
      format: cleanFormat.toUpperCase(),
      isPublic: false,
      byteLength: await targetFile.length(),
    );
  }
}
