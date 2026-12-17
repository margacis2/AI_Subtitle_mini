import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/return_code.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../data/serializers/ass_serializer.dart';
import '../../data/serializers/srt_serializer.dart';
import '../../data/serializers/vtt_serializer.dart';
import '../../domain/entities/subtitle_cue.dart';
import '../../domain/entities/subtitle_style.dart';

enum BurnResolution {
  source('Match Source'),
  p1080('1080p Full HD'),
  p720('720p HD'),
  p480('480p SD');

  final String label;
  const BurnResolution(this.label);

  String? get scaleFilter {
    switch (this) {
      case BurnResolution.source:
        return null;
      case BurnResolution.p1080:
        return 'scale=-2:1080';
      case BurnResolution.p720:
        return 'scale=-2:720';
      case BurnResolution.p480:
        return 'scale=-2:480';
    }
  }
}

enum BurnVideoCodec {
  h264('H.264 / MP4 (libx264)', 'libx264'),
  mpeg4('MPEG-4 Fallback (mpeg4)', 'mpeg4');

  final String label;
  final String ffmpegCodec;
  const BurnVideoCodec(this.label, this.ffmpegCodec);
}

enum BurnQualityPreset {
  high('High Quality (CRF 18)', 18, 8000),
  balanced('Balanced (CRF 23)', 23, 4500),
  compact('Compact File (CRF 28)', 28, 2200);

  final String label;
  final int crf;
  final int mpeg4BitrateKbps;
  const BurnQualityPreset(this.label, this.crf, this.mpeg4BitrateKbps);
}

/// Optional FFmpeg hardsub video renderer. Leaves lightweight SRT/VTT/ASS
/// subtitle export unaffected unless user explicitly requests burned-in video.
class SubtitleBurnService {
  SubtitleBurnService._();

  /// Escapes Windows/POSIX path characters for FFmpeg filtergraph `subtitles=`/`ass=`.
  static String escapeFilterPath(String rawPath) {
    return rawPath
        .replaceAll('\\', '/')
        .replaceAll(':', '\\:')
        .replaceAll("'", "\\'");
  }

  static List<String> buildBurnArguments({
    required String inputVideoPath,
    required String subtitlePath,
    required String outputVideoPath,
    String subtitleFormat = 'ass',
    BurnResolution resolution = BurnResolution.source,
    BurnVideoCodec codec = BurnVideoCodec.h264,
    BurnQualityPreset quality = BurnQualityPreset.balanced,
    int? customBitrateKbps,
  }) {
    final cleanFmt = subtitleFormat.toLowerCase().replaceAll('.', '');
    final escapedSub = escapeFilterPath(subtitlePath);
    final subFilter =
        cleanFmt == 'ass' || cleanFmt == 'ssa' ? "ass='$escapedSub'" : "subtitles='$escapedSub'";

    final vfParts = <String>[
      if (resolution.scaleFilter != null) resolution.scaleFilter!,
      subFilter,
    ];

    final args = <String>[
      '-y',
      '-i',
      inputVideoPath,
      '-vf',
      vfParts.join(','),
      '-c:v',
      codec.ffmpegCodec,
    ];

    if (customBitrateKbps != null && customBitrateKbps > 200) {
      args.addAll(['-b:v', '${customBitrateKbps}k']);
    } else if (codec == BurnVideoCodec.h264) {
      args.addAll(['-preset', 'veryfast', '-crf', '${quality.crf}']);
    } else {
      args.addAll(['-b:v', '${quality.mpeg4BitrateKbps}k']);
    }

    args.addAll([
      '-c:a',
      'aac',
      '-b:a',
      '128k',
      '-movflags',
      '+faststart',
      outputVideoPath,
    ]);
    return args;
  }

  static Future<File> burnSubtitlesIntoVideo({
    required String inputVideoPath,
    required List<SubtitleCue> cues,
    required String outputFileName,
    String subtitleFormat = 'ass',
    SubtitleStyle style = const SubtitleStyle(),
    BurnResolution resolution = BurnResolution.source,
    BurnVideoCodec codec = BurnVideoCodec.h264,
    BurnQualityPreset quality = BurnQualityPreset.balanced,
    int? customBitrateKbps,
    int? knownDurationMs,
    void Function(double progress, String status)? onProgress,
    bool Function()? isCancelled,
  }) async {
    if (cues.isEmpty) {
      throw StateError('Cannot burn empty subtitles.');
    }
    final inFile = File(inputVideoPath);
    if (!await inFile.exists()) {
      throw FileSystemException('Source video file not found', inputVideoPath);
    }

    onProgress?.call(0.03, 'Preparing subtitle overlay stream...');
    final tmpDir = await getTemporaryDirectory();
    final outDir = await getApplicationDocumentsDirectory();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final fmt = subtitleFormat.toLowerCase().replaceAll('.', '');

    String subContent;
    String subExt = fmt;
    if (fmt == 'srt') {
      subContent = SrtSerializer.serialize(cues);
    } else if (fmt == 'vtt') {
      subContent = VttSerializer.serialize(cues);
    } else {
      subExt = 'ass';
      subContent = AssSerializer.serialize(cues, style: style);
    }

    final tempSubFile = File(p.join(tmpDir.path, 'burn_sub_$ts.$subExt'));
    await tempSubFile.writeAsString(subContent, encoding: utf8, flush: true);

    final safeBase = outputFileName
        .trim()
        .replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    final finalName = safeBase.toLowerCase().endsWith('.mp4')
        ? safeBase
        : '${safeBase}_subtitled.mp4';
    final outputFile = File(p.join(outDir.path, finalName));

    final args = buildBurnArguments(
      inputVideoPath: inputVideoPath,
      subtitlePath: tempSubFile.path,
      outputVideoPath: outputFile.path,
      subtitleFormat: subExt,
      resolution: resolution,
      codec: codec,
      quality: quality,
      customBitrateKbps: customBitrateKbps,
    );

    try {
      onProgress?.call(0.08, 'Encoding video with burned-in subtitles...');
      if (Platform.isAndroid || Platform.isIOS) {
        final completer = Completer<ReturnCode?>();
        int? sessionId;
        String? lastLogs;

        final session = await FFmpegKit.executeWithArgumentsAsync(
          args,
          (completed) async {
            final rc = await completed.getReturnCode();
            if (!ReturnCode.isSuccess(rc)) {
              lastLogs = await completed.getLogsAsString();
            }
            if (!completer.isCompleted) completer.complete(rc);
          },
          null,
          (stats) {
            if (isCancelled?.call() == true && sessionId != null) {
              FFmpegKit.cancel(sessionId);
              return;
            }
            if (knownDurationMs != null && knownDurationMs > 0) {
              final frac = (stats.getTime() / knownDurationMs).clamp(0.0, 0.98);
              onProgress?.call(
                0.08 + frac * 0.90,
                'Encoding (${(frac * 100).toStringAsFixed(0)}%)...',
              );
            }
          },
        );
        sessionId = session.getSessionId();
        final rc = await completer.future;

        if (isCancelled?.call() == true) {
          if (await outputFile.exists()) await outputFile.delete();
          throw Exception('Video export cancelled by user.');
        }
        if (!ReturnCode.isSuccess(rc) || !await outputFile.exists()) {
          throw Exception(
            'FFmpeg subtitle burn failed: ${lastLogs?.split('\n').last ?? 'return code $rc'}',
          );
        }
      } else {
        final res = await Process.run('ffmpeg', args);
        if (res.exitCode != 0 || !await outputFile.exists()) {
          throw Exception('ffmpeg failed: ${res.stderr}');
        }
      }

      onProgress?.call(1.0, 'Video exported cleanly.');
      return outputFile;
    } finally {
      try {
        if (await tempSubFile.exists()) await tempSubFile.delete();
      } catch (_) {}
    }
  }
}
