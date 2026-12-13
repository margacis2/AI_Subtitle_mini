import 'package:flutter_test/flutter_test.dart';
import 'package:ai_subtitle_studio/data/serializers/txt_serializer.dart';
import 'package:ai_subtitle_studio/domain/entities/performance_profile.dart';
import 'package:ai_subtitle_studio/domain/entities/processing_job.dart';
import 'package:ai_subtitle_studio/domain/entities/server_config.dart';
import 'package:ai_subtitle_studio/domain/entities/subtitle_cue.dart';
import 'package:ai_subtitle_studio/domain/entities/whisper_model_info.dart';
import 'package:ai_subtitle_studio/domain/services/chunk_merger.dart';
import 'package:ai_subtitle_studio/domain/services/subtitle_export_service.dart';
import 'package:ai_subtitle_studio/native/bindings/rust_scheduler_ffi.dart';

void main() {
  group('AI Subtitle Mini 2.0 Core Engine & Pipeline Tests', () {
    test('ChunkMerger deduplicates overlapping boundary words and keeps monotonic timestamps', () {
      const pId = 'p1';
      final chunk1 = [
        const SubtitleCue(
          projectId: pId,
          cueIndex: 1,
          startMs: 0,
          endMs: 29500,
          text: 'Hello everyone and welcome back to the show',
        ),
      ];
      final chunk2 = [
        const SubtitleCue(
          projectId: pId,
          cueIndex: 1,
          startMs: 28500,
          endMs: 34000,
          text: 'back to the show where we build native engines',
        ),
      ];

      final merged = ChunkMerger.mergeSegments(
        accumulated: chunk1,
        incoming: chunk2,
        projectId: pId,
      );

      expect(merged.length, 2);
      expect(merged[0].text, 'Hello everyone and welcome back to the show');
      expect(merged[1].text, 'where we build native engines');
      expect(merged[1].startMs >= merged[0].endMs, isTrue);
    });

    test('WhisperModelInfo catalog includes verified quantized Q5_1/Q8_0 models and RAM checks', () {
      final tinyQ5 = WhisperModelInfo.catalog.firstWhere((m) => m.id == 'tiny-q5_1');
      final medium = WhisperModelInfo.catalog.firstWhere((m) => m.id == 'medium');

      expect(tinyQ5.sha256, isNotNull);
      expect(tinyQ5.sha256!.length, 64);
      expect(tinyQ5.isRamCompatible(1500), isTrue);
      expect(medium.isRamCompatible(1500), isFalse);
      expect(medium.isRamCompatible(4096), isTrue);
    });

    test('SubtitleExportService applies Original, Translated, and Bilingual modes accurately', () {
      final cues = [
        const SubtitleCue(
          projectId: 'p1',
          cueIndex: 1,
          startMs: 1000,
          endMs: 3000,
          text: 'Hello world',
          originalText: 'こんにちは世界',
        ),
      ];

      final orig = SubtitleExportService.applyOutputMode(cues, SubtitleOutputMode.originalOnly);
      expect(orig.first.text, 'こんにちは世界');

      final trans = SubtitleExportService.applyOutputMode(cues, SubtitleOutputMode.translatedOnly);
      expect(trans.first.text, 'Hello world');

      final dual = SubtitleExportService.applyOutputMode(cues, SubtitleOutputMode.bilingual);
      expect(dual.first.text, 'こんにちは世界\nHello world');
    });

    test('TxtSerializer timestamped export & parse round-trip preserves lines and times', () {
      final cues = [
        const SubtitleCue(projectId: 'p1', cueIndex: 1, startMs: 1500, endMs: 4200, text: 'First line'),
        const SubtitleCue(projectId: 'p1', cueIndex: 2, startMs: 5000, endMs: 7500, text: 'Second line'),
      ];

      final serialized = TxtSerializer.serialize(cues, includeTimestamps: true);
      final parsed = TxtSerializer.parse(serialized, projectId: 'p1');
      expect(parsed.length, 2);
      expect(parsed[0].startMs, 1500);
      expect(parsed[0].endMs, 4200);
      expect(parsed[0].text, 'First line');
      expect(parsed[1].text, 'Second line');
    });

    test('RustSchedulerFfi thermal policy throttles under severe heat and computes backoff', () {
      final rust = RustSchedulerFfi();
      final severe = rust.recommendPolicy(
        profileCode: PerformanceProfile.performance.code,
        thermalStatus: 3, // SEVERE
        batteryPct: 80,
        isCharging: false,
        availableRamMb: 6000,
        cpuCores: 8,
      );
      expect(severe.throttled, isTrue);
      expect(severe.threads <= 2, isTrue);
      expect(severe.maxConcurrency, 1);

      expect(rust.retryBackoffMs(0), 1000);
      expect(rust.retryBackoffMs(2), 4000);
      expect(rust.retryBackoffMs(10), 30000);
    });

    test('AiServerConfig formats effectiveEndpoint with and without custom port', () {
      final now = DateTime.now();
      final lanCfg = AiServerConfig(
        id: 's1',
        name: 'LAN PC',
        mode: ExecutionMode.userHostedServer,
        baseUrl: 'http://192.168.1.50/',
        port: 8000,
        createdAt: now,
        updatedAt: now,
      );
      expect(lanCfg.effectiveEndpoint, 'http://192.168.1.50:8000');

      final cloudCfg = AiServerConfig(
        id: 's2',
        name: 'Cloud',
        mode: ExecutionMode.cloudApi,
        baseUrl: 'https://api.openai.com///',
        createdAt: now,
        updatedAt: now,
      );
      expect(cloudCfg.effectiveEndpoint, 'https://api.openai.com');
    });

    test('ProcessingJob 2.0 fields round-trip cleanly through toMap and fromMap', () {
      final job = ProcessingJob(
        id: 'j1',
        projectId: 'p1',
        title: 'Test Movie',
        stage: JobStage.paused,
        progress: 0.45,
        createdAt: DateTime(2026, 12, 13, 12, 0),
        selectedModel: 'base-q5_1',
        priority: 25,
        executionMode: ExecutionMode.userHostedServer,
        performanceProfile: PerformanceProfile.batterySaver,
        rtf: 0.42,
        pausedAtChunk: 4,
      );

      final map = job.toMap();
      final restored = ProcessingJob.fromMap(map);
      expect(restored.priority, 25);
      expect(restored.executionMode, ExecutionMode.userHostedServer);
      expect(restored.performanceProfile, PerformanceProfile.batterySaver);
      expect(restored.rtf, closeTo(0.42, 1e-6));
      expect(restored.pausedAtChunk, 4);
    });
  });
}
