import 'dart:convert';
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

class ExportPreviewData {
  final String fileName;
  final String format;
  final String content;
  final int cueCount;
  final int utf8ByteLength;

  const ExportPreviewData({
    required this.fileName,
    required this.format,
    required this.content,
    required this.cueCount,
    required this.utf8ByteLength,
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

  /// Validates chronological order and positive cue durations prior to serialization.
  static List<SubtitleCue> normalizeForPlayerCompatibility(List<SubtitleCue> cues) {
    final sorted = List<SubtitleCue>.from(cues)
      ..sort((a, b) => a.startMs.compareTo(b.startMs));
    final normalized = <SubtitleCue>[];
    for (int i = 0; i < sorted.length; i++) {
      final c = sorted[i];
      if (c.text.trim().isEmpty) continue;
      final start = c.startMs < 0 ? 0 : c.startMs;
      final end = c.endMs <= start ? start + 400 : c.endMs;
      normalized.add(c.copyWith(cueIndex: normalized.length + 1, startMs: start, endMs: end));
    }
    return normalized;
  }

  /// Builds serialized subtitle content + accurate UTF-8 byte count without touching disk.
  static ExportPreviewData generatePreview({
    required String projectName,
    required List<SubtitleCue> cues,
    required String format,
    SubtitleStyle style = const SubtitleStyle(),
    SubtitleOutputMode outputMode = SubtitleOutputMode.translatedOnly,
    bool includeTxtTimestamps = false,
    bool includeUtf8Bom = false,
    String? customFileName,
  }) {
    if (cues.isEmpty) {
      throw StateError('Cannot export empty subtitle list.');
    }

    final validCues = normalizeForPlayerCompatibility(applyOutputMode(cues, outputMode));
    if (validCues.isEmpty) {
      throw StateError('All subtitle cues are empty after validation.');
    }

    final cleanFormat = format.toLowerCase().replaceAll('.', '');
    String content;
    switch (cleanFormat) {
      case 'vtt':
        content = VttSerializer.serialize(validCues);
        break;
      case 'ass':
      case 'ssa':
        content = AssSerializer.serialize(validCues, style: style);
        break;
      case 'txt':
        content = TxtSerializer.serialize(validCues, includeTimestamps: includeTxtTimestamps);
        break;
      case 'srt':
      default:
        content = SrtSerializer.serialize(validCues);
        break;
    }

    if (content.trim().isEmpty) {
      throw StateError('Generated subtitle content is empty; aborting export.');
    }
    if (includeUtf8Bom && !content.startsWith('\uFEFF')) {
      content = '\uFEFF$content';
    }

    final rawBase = (customFileName != null && customFileName.trim().isNotEmpty)
        ? customFileName.trim()
        : projectName;
    final safeName = rawBase.replaceAll(RegExp(r'[^a-zA-Z0-9_\-\u0B80-\u0BFF]'), '_');
    final fileName = safeName.toLowerCase().endsWith('.$cleanFormat')
        ? safeName
        : '$safeName.$cleanFormat';
    final byteLen = utf8.encode(content).length;

    return ExportPreviewData(
      fileName: fileName,
      format: cleanFormat.toUpperCase(),
      content: content,
      cueCount: validCues.length,
      utf8ByteLength: byteLen,
    );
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
    bool includeUtf8Bom = false,
    String? customFileName,
    bool saveToPublicDownloads = true,
    String? customTreeUri,
  }) async {
    final preview = generatePreview(
      projectName: projectName,
      cues: cues,
      format: format,
      style: style,
      outputMode: outputMode,
      includeTxtTimestamps: includeTxtTimestamps,
      includeUtf8Bom: includeUtf8Bom,
      customFileName: customFileName,
    );

    // 1. Custom Storage Access Framework (SAF) folder selected in Settings
    if (customTreeUri != null && customTreeUri.isNotEmpty) {
      final isValid = await AndroidStorageService.checkDirectoryAccess(customTreeUri);
      if (isValid) {
        final savedUri = await AndroidStorageService.saveToCustomDirectory(
          treeUri: customTreeUri,
          fileName: preview.fileName,
          content: preview.content,
          format: preview.format.toLowerCase(),
        );
        return ExportResult(
          pathOrUri: savedUri,
          fileName: preview.fileName,
          cueCount: preview.cueCount,
          format: preview.format,
          isPublic: true,
          byteLength: preview.utf8ByteLength,
        );
      }
    }

    // 2. Default Public Downloads: Download/AI Subtitles/
    if (saveToPublicDownloads) {
      final publicPath = await AndroidStorageService.saveToPublicDownloads(
        fileName: preview.fileName,
        content: preview.content,
        format: preview.format.toLowerCase(),
      );
      return ExportResult(
        pathOrUri: publicPath,
        fileName: preview.fileName,
        cueCount: preview.cueCount,
        format: preview.format,
        isPublic: true,
        byteLength: preview.utf8ByteLength,
      );
    }

    // 3. Fallback to private app documents directory with write verification
    final appDir = await getApplicationDocumentsDirectory();
    final targetFile = File(p.join(appDir.path, preview.fileName));
    await targetFile.writeAsString(preview.content, encoding: utf8, flush: true);
    if (!await targetFile.exists() || await targetFile.length() == 0) {
      throw FileSystemException('Export verification failed: file not written', targetFile.path);
    }
    return ExportResult(
      pathOrUri: targetFile.path,
      fileName: preview.fileName,
      cueCount: preview.cueCount,
      format: preview.format,
      isPublic: false,
      byteLength: await targetFile.length(),
    );
  }

  /// Exports multiple subtitle projects cleanly in batch.
  static Future<List<ExportResult>> exportBatch({
    required List<({String projectName, List<SubtitleCue> cues})> items,
    required String format,
    SubtitleStyle style = const SubtitleStyle(),
    SubtitleOutputMode outputMode = SubtitleOutputMode.translatedOnly,
    bool includeUtf8Bom = false,
    bool saveToPublicDownloads = true,
    String? customTreeUri,
  }) async {
    final results = <ExportResult>[];
    for (final item in items) {
      if (item.cues.isEmpty) continue;
      final res = await exportToFile(
        projectName: item.projectName,
        cues: item.cues,
        format: format,
        style: style,
        outputMode: outputMode,
        includeUtf8Bom: includeUtf8Bom,
        saveToPublicDownloads: saveToPublicDownloads,
        customTreeUri: customTreeUri,
      );
      results.add(res);
    }
    return results;
  }
}
