import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ai_subtitle_studio/data/remote/ai_server_client.dart';
import 'package:ai_subtitle_studio/domain/entities/performance_profile.dart';
import 'package:ai_subtitle_studio/domain/entities/server_config.dart';
import 'package:ai_subtitle_studio/domain/entities/subtitle_cue.dart';
import 'package:ai_subtitle_studio/domain/entities/subtitle_style.dart';
import 'package:ai_subtitle_studio/domain/entities/translation_pack_info.dart';
import 'package:ai_subtitle_studio/domain/entities/user_settings.dart';
import 'package:ai_subtitle_studio/domain/services/free_online_translation_service.dart';
import 'package:ai_subtitle_studio/domain/services/language_catalogue_service.dart';
import 'package:ai_subtitle_studio/domain/services/pipeline_progress.dart';
import 'package:ai_subtitle_studio/features/subtitle_editor/presentation/widgets/studio_video_player.dart';
import 'package:ai_subtitle_studio/native/storage/media_library_service.dart';

void main() {
  group('MediaLibraryItem & Content URI Support', () {
    test('parses MediaStore/SAF item and formats metadata cleanly', () {
      final item = MediaLibraryItem(
        uri: 'content://media/external/video/media/42',
        name: 'interview_clip.mp4',
        mimeType: 'video/mp4',
        sizeBytes: 15 * 1024 * 1024,
        durationMs: 125000,
        width: 1920,
        height: 1080,
        type: MediaLibraryType.video,
        modifiedAt: DateTime(2026, 1, 1),
      );

      expect(item.isContentUri, isTrue);
      expect(item.type, MediaLibraryType.video);
      expect(item.formattedDuration, '02:05');
      expect(item.resolutionLabel, '1920x1080');
      expect(item.formattedSize, '15.0 MB');
    });

    test('parses subtitle and folder entries safely', () {
      final sub = MediaLibraryItem(
        uri: 'content://com.android.externalstorage.documents/document/primary%3ADownload%2Fsubs.srt',
        name: 'subs.srt',
        type: MediaLibraryType.subtitle,
        sizeBytes: 2048,
        modifiedAt: DateTime(2026, 1, 1),
      );
      expect(sub.type, MediaLibraryType.subtitle);
      expect(sub.formattedSize, '2 KB');
    });
  });

  group('PipelineProgressTracker (No Fabricated Progress)', () {
    test('does not jump on beginStage and advances monotonically on real events', () {
      final tracker = PipelineProgressTracker(
        needsExtraction: true,
        needsTranslation: true,
      );

      expect(tracker.overallProgress, 0.0);
      tracker.beginStage(PipelineStage.inspection, indeterminate: true);
      expect(tracker.overallProgress, 0.0);
      expect(tracker.isCurrentStageIndeterminate, isTrue);

      tracker.completeStage(PipelineStage.inspection);
      final afterInspect = tracker.overallProgress;
      expect(afterInspect, closeTo(0.03, 0.001));

      tracker.beginStage(PipelineStage.extraction);
      expect(tracker.overallProgress, closeTo(afterInspect, 0.0001));

      tracker.updateStage(PipelineStage.extraction, 0.5);
      final midExtract = tracker.overallProgress;
      expect(midExtract, greaterThan(afterInspect));
      expect(midExtract, lessThan(0.20));

      // Out-of-order lower value should never move progress backwards
      tracker.updateStage(PipelineStage.extraction, 0.2);
      expect(tracker.overallProgress, closeTo(midExtract, 0.0001));

      tracker.completeStage(PipelineStage.extraction);
      tracker.completeStage(PipelineStage.transcription);
      tracker.completeStage(PipelineStage.translation);
      tracker.completeStage(PipelineStage.formatting);
      expect(tracker.overallProgress, closeTo(1.0, 0.0001));
    });

    test('normalizes weights when extraction and translation are skipped', () {
      final tracker = PipelineProgressTracker(
        needsExtraction: false,
        needsTranslation: false,
      );
      expect(tracker.weights[PipelineStage.extraction], 0.0);
      expect(tracker.weights[PipelineStage.translation], 0.0);
      tracker.completeStage(PipelineStage.inspection);
      tracker.completeStage(PipelineStage.transcription);
      tracker.completeStage(PipelineStage.formatting);
      expect(tracker.overallProgress, closeTo(1.0, 0.0001));
    });
  });

  group('LanguageCatalogueService', () {
    final svc = LanguageCatalogueService();

    test('exposes full 99 Whisper languages and restricts .en models to English', () {
      final multi = svc.getSpeechLanguagesForModel('small-q5_1');
      expect(multi.length, 100); // auto + 99 Whisper languages

      final enOnly = svc.getSpeechLanguagesForModel('base.en-q5_1');
      expect(enOnly.length, 1);
      expect(enOnly.first.code, 'en');
    });

    test('resolves Korean -> Tamil via NLLB-200 and unsupported pairs honestly', () async {
      final mockPacks = [
        const TranslationPackInfo(
          id: 'opus-mt-en-es',
          sourceLang: 'en',
          targetLang: 'es',
          displayName: 'English → Spanish',
          provider: 'OPUS-MT',
          modelType: 'opus-mt',
          totalSizeBytes: 60 * 1024 * 1024,
          encoderUrl: 'https://example.com/enc.onnx',
          decoderUrl: 'https://example.com/dec.onnx',
          tokenizerUrl: 'https://example.com/tok.json',
          description: 'OPUS-MT',
          isInstalled: true,
          localPath: '/tmp/en-es',
        ),
        const TranslationPackInfo(
          id: 'nllb-200-600m',
          sourceLang: 'multi',
          targetLang: 'multi',
          displayName: 'NLLB-200 (200 Languages)',
          provider: 'Meta NLLB-200',
          modelType: 'nllb-200',
          totalSizeBytes: 420 * 1024 * 1024,
          encoderUrl: 'https://example.com/enc.onnx',
          decoderUrl: 'https://example.com/dec.onnx',
          tokenizerUrl: 'https://example.com/tok.json',
          description: 'Multilingual',
          isInstalled: false,
        ),
      ];

      final enEs = await svc.resolveTranslationPair(
        sourceCode: 'en',
        targetCode: 'es',
        hasRemoteServer: false,
        overridePacks: mockPacks,
      );
      expect(enEs.status, TranslationSupportStatus.localInstalled);

      final koTa = await svc.resolveTranslationPair(
        sourceCode: 'ko',
        targetCode: 'ta',
        hasRemoteServer: false,
        overridePacks: mockPacks,
      );
      expect(koTa.status, TranslationSupportStatus.localDownloadable);
      expect(koTa.matchingPack?.id, 'nllb-200-600m');

      final unsupported = await svc.resolveTranslationPair(
        sourceCode: 'en',
        targetCode: 'haw',
        hasRemoteServer: false,
        overridePacks: mockPacks,
      );
      expect(unsupported.status, TranslationSupportStatus.unsupported);

      final cloudFallback = await svc.resolveTranslationPair(
        sourceCode: 'en',
        targetCode: 'haw',
        hasRemoteServer: true,
        overridePacks: mockPacks,
      );
      expect(cloudFallback.status, TranslationSupportStatus.cloudAvailable);
    });
  });

  group('AiServerClient Async Job Protocol (Mock HttpServer)', () {
    late HttpServer server;
    late String baseUrl;
    int pollCount = 0;
    bool cancelHit = false;
    HttpOverrides? previousOverrides;

    setUp(() async {
      previousOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      pollCount = 0;
      cancelHit = false;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      baseUrl = 'http://127.0.0.1:${server.port}';

      server.listen((HttpRequest req) async {
        final path = req.uri.path;
        if (path == '/v1/capabilities' && req.method == 'GET') {
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({
              'version': '2.0.0',
              'device': 'cuda (float16)',
              'async_jobs': true,
              'sse_events': true,
              'transcription_models': ['tiny', 'small'],
              'translation_supported': true,
            }));
          await req.response.close();
          return;
        }

        if (path == '/v1/jobs' && req.method == 'POST') {
          await req.drain<void>();
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'job_id': 'job-123', 'status': 'queued'}));
          await req.response.close();
          return;
        }

        if (path == '/v1/jobs/job-123' && req.method == 'GET') {
          pollCount++;
          if (pollCount < 2) {
            req.response
              ..statusCode = 200
              ..headers.contentType = ContentType.json
              ..write(jsonEncode({
                'job_id': 'job-123',
                'status': 'transcribing',
                'progress': 0.5,
                'message': 'Transcribed 1 segment...',
              }));
          } else {
            req.response
              ..statusCode = 200
              ..headers.contentType = ContentType.json
              ..write(jsonEncode({
                'job_id': 'job-123',
                'status': 'completed',
                'progress': 1.0,
                'message': 'Completed',
                'result': {
                  'language': 'en',
                  'text': 'Hello studio world',
                  'segments': [
                    {'start_ms': 0, 'end_ms': 1500, 'text': 'Hello studio world'},
                  ],
                },
              }));
          }
          await req.response.close();
          return;
        }

        if (path == '/v1/jobs/job-123/cancel' && req.method == 'POST') {
          cancelHit = true;
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'job_id': 'job-123', 'status': 'cancelled'}));
          await req.response.close();
          return;
        }

        if (path == '/api/v1/translate' && req.method == 'POST') {
          final body = await utf8.decoder.bind(req).join();
          final decoded = jsonDecode(body) as Map<String, dynamic>;
          final texts = (decoded['texts'] as List).cast<String>();
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({
              'translations': texts.map((t) => '[ES] $t').toList(),
            }));
          await req.response.close();
          return;
        }

        req.response.statusCode = 404;
        await req.response.close();
      });
    });

    tearDown(() async {
      await server.close(force: true);
      HttpOverrides.global = previousOverrides;
    });

    test('tests capabilities, uploads audio, polls progress, and translates', () async {
      final now = DateTime.now();
      final config = AiServerConfig(
        id: 'test-srv',
        name: 'Local Mock Server',
        mode: ExecutionMode.userHostedServer,
        baseUrl: baseUrl,
        apiFormat: ServerApiFormat.aiSubServer,
        transcriptionModelId: 'small',
        createdAt: now,
        updatedAt: now,
      );
      final client = AiServerClient();

      final status = await client.testConnection(config, overrideApiKey: '');
      expect(status.ok, isTrue);
      expect(status.capabilities?.asyncJobs, isTrue);
      expect(status.availableModels, contains('small'));

      final tempDir = await Directory.systemTemp.createTemp('aisub_mock_');
      final audioFile = File('${tempDir.path}/sample.wav')..writeAsBytesSync([1, 2, 3, 4]);
      final progressEvents = <double>[];

      final cues = await client.transcribeRemote(
        config: config,
        audioPath: audioFile.path,
        projectId: 'p1',
        language: 'en',
        onProgress: (p, _) => progressEvents.add(p),
      );
      expect(cues.length, 1);
      expect(cues.first.text, 'Hello studio world');
      expect(progressEvents.last, 1.0);

      final translated = await client.translateRemote(
        config: config,
        cues: cues,
        sourceLang: 'en',
        targetLang: 'es',
        outputMode: SubtitleOutputMode.translatedOnly,
      );
      expect(translated.first.text, '[ES] Hello studio world');

      // Verify cancellation triggers /v1/jobs/job-123/cancel
      pollCount = 0;
      bool cancelAfterStart = false;
      await expectLater(
        client.transcribeRemote(
          config: config,
          audioPath: audioFile.path,
          projectId: 'p1',
          language: 'en',
          isCancelled: () => cancelAfterStart,
          onProgress: (p, _) {
            if (p >= 0.35) cancelAfterStart = true;
          },
        ),
        throwsException,
      );
      expect(cancelHit, isTrue);

      await tempDir.delete(recursive: true);
    });
  });

  group('StudioVideoPlayer Widget States', () {
    testWidgets('renders empty state and error retry state cleanly', (tester) async {
      final playhead = ValueNotifier<int>(0);
      bool retried = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 220,
              child: StudioVideoPlayer(
                controller: null,
                hasMedia: false,
                isInitializing: false,
                playheadMs: playhead,
                activeCueAt: (_) => null,
                style: const SubtitleStyle(),
                isFullscreen: false,
                isLandscape: false,
                onToggleFullscreen: () {},
              ),
            ),
          ),
        ),
      );
      expect(find.text('No media attached to project'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 220,
              child: StudioVideoPlayer(
                controller: null,
                hasMedia: true,
                isInitializing: false,
                errorMessage: 'Decoder failed',
                onRetry: () => retried = true,
                playheadMs: playhead,
                activeCueAt: (_) => null,
                style: const SubtitleStyle(),
                isFullscreen: false,
                isLandscape: false,
                onToggleFullscreen: () {},
              ),
            ),
          ),
        ),
      );
      expect(find.text('Decoder failed'), findsOneWidget);
      await tester.tap(find.text('Retry Player'));
      expect(retried, isTrue);

      playhead.dispose();
    });
  });

  group('UserSettings & FreeOnlineTranslationService', () {
    test('persists appLocaleCode, hasSelectedAppLanguage, and Liquid Glass themeStyle', () {
      const initial = UserSettings();
      expect(initial.appLocaleCode, 'en');
      expect(initial.hasSelectedAppLanguage, isFalse);
      expect(initial.themeStyle, AppThemeStyle.liquidGlass);

      final updated = initial.copyWith(
        appLocaleCode: 'ta',
        hasSelectedAppLanguage: true,
        themeStyle: AppThemeStyle.studio,
      );
      final restored = UserSettings.fromMap(updated.toMap());
      expect(restored.appLocaleCode, 'ta');
      expect(restored.hasSelectedAppLanguage, isTrue);
      expect(restored.themeStyle, AppThemeStyle.studio);
    });

    test('FreeOnlineTranslationService returns identical cues when source == target', () async {
      final cues = [
        const SubtitleCue(
          projectId: 'p1',
          cueIndex: 1,
          startMs: 0,
          endMs: 1000,
          text: 'Hello',
        ),
      ];
      final res = await FreeOnlineTranslationService().translateCues(
        cues: cues,
        sourceLang: 'en',
        targetLang: 'en',
      );
      expect(res.length, 1);
      expect(res.first.text, 'Hello');
    });
  });
}
