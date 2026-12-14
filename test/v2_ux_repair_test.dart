import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ai_subtitle_studio/app/app.dart';
import 'package:ai_subtitle_studio/app/theme/app_theme.dart';
import 'package:ai_subtitle_studio/data/remote/ai_server_client.dart';
import 'package:ai_subtitle_studio/domain/entities/performance_profile.dart';
import 'package:ai_subtitle_studio/domain/entities/server_config.dart';
import 'package:ai_subtitle_studio/domain/entities/subtitle_cue.dart';
import 'package:ai_subtitle_studio/domain/entities/subtitle_style.dart';
import 'package:ai_subtitle_studio/domain/entities/translation_pack_info.dart';
import 'package:ai_subtitle_studio/domain/entities/user_settings.dart';
import 'package:ai_subtitle_studio/domain/entities/whisper_model_info.dart';
import 'package:ai_subtitle_studio/domain/services/cloud_transcription_providers.dart';
import 'package:ai_subtitle_studio/domain/services/free_online_translation_service.dart';
import 'package:ai_subtitle_studio/domain/services/language_catalogue_service.dart';
import 'package:ai_subtitle_studio/domain/services/pipeline_progress.dart';
import 'package:ai_subtitle_studio/features/providers.dart';
import 'package:ai_subtitle_studio/features/subtitle_editor/presentation/widgets/studio_video_player.dart';
import 'package:ai_subtitle_studio/native/storage/media_library_service.dart';
import 'package:ai_subtitle_studio/native/storage/segmented_downloader.dart';
import 'package:ai_subtitle_studio/native/translation/onnx_translation_engine.dart';
import 'package:ai_subtitle_studio/native/translation/unigram_tokenizer.dart';
import 'package:ai_subtitle_studio/native/whisper/model_download_manager.dart';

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
    test('persists appLocaleCode, hasSelectedAppLanguage, and 4-way brightnessPreference', () {
      const initial = UserSettings();
      expect(initial.appLocaleCode, 'en');
      expect(initial.hasSelectedAppLanguage, isFalse);
      expect(AppBrightnessPreference.values.length, 4);

      final updated = initial.copyWith(
        appLocaleCode: 'ta',
        hasSelectedAppLanguage: true,
        brightnessPreference: AppBrightnessPreference.amoled,
      );
      final restored = UserSettings.fromMap(updated.toMap());
      expect(restored.appLocaleCode, 'ta');
      expect(restored.hasSelectedAppLanguage, isTrue);
      expect(restored.brightnessPreference, AppBrightnessPreference.amoled);
    });

    test('AppTheme exposes unified Material 3 Light, Dark, and AMOLED Black', () {
      expect(AppTheme.lightTheme.brightness, Brightness.light);
      expect(AppTheme.darkTheme.brightness, Brightness.dark);
      expect(AppTheme.amoledDarkTheme.scaffoldBackgroundColor, Colors.black);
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

  group('UnigramTokenizer & ModelDownloadTask & Colab Notebook', () {
    test('handles accented text like "Tomá?" and reports missing tokenizer cleanly', () async {
      final missing = await UnigramTokenizer.fromFile('nonexistent_tokenizer_12345.json');
      expect(missing.loadError, isNotNull);

      final tmpDir = await Directory.systemTemp.createTemp('tok_test_');
      final tokFile = File('${tmpDir.path}/tokenizer.json');
      await tokFile.writeAsString(jsonEncode({
        'model': {
          'vocab': [
            ['</s>', 0.0],
            ['<unk>', -10.0],
            ['<pad>', -10.0],
            ['\u2581Tom', -1.0],
            ['a', -1.0],
            ['?', -1.0],
          ],
        },
      }));

      final tok = await UnigramTokenizer.fromFile(tokFile.path);
      expect(tok.loadError, isNull);
      final ids = tok.encode('Tomá?');
      expect(ids, isNotEmpty);
      expect(ids.last, tok.eosTokenId);

      await tmpDir.delete(recursive: true);
    });

    test('ModelDownloadTask formats downloaded bytes, speed, and ETA', () {
      final model = WhisperModelInfo.catalog.first;
      final task = ModelDownloadTask(
        model: model,
        state: ModelDownloadState.downloading,
        progress: 0.5,
        downloadedBytes: 15 * 1024 * 1024,
        totalBytes: 30 * 1024 * 1024,
        speedBytesPerSec: 3.2 * 1024 * 1024,
        etaSeconds: 18,
      );
      expect(task.formattedDownloaded, '15.0 MB');
      expect(task.formattedTotal, '30.0 MB');
      expect(task.formattedSpeed, '3.2 MB/s');
      expect(task.formattedEta, '18s remaining');
    });

    test('Colab notebook JSON is valid nbformat 4 with 300 MB limit', () {
      final nbFile = File('colab/AI_Subtitle_Mini_2_Colab.ipynb');
      expect(nbFile.existsSync(), isTrue);
      final nb = jsonDecode(nbFile.readAsStringSync()) as Map<String, dynamic>;
      expect(nb['nbformat'], 4);
      expect((nb['cells'] as List).length, greaterThanOrEqualTo(4));
      expect(nbFile.readAsStringSync(), contains('MAX_UPLOAD_MB = 300'));
    });
  });

  group('Theme Matrix Switching & SegmentedDownloader & Desktop & Cloud', () {
    test('switches cleanly between System, Light, Dark, and AMOLED', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(settingsProvider.notifier);

      notifier.setBrightnessPreference(AppBrightnessPreference.system);
      expect(container.read(settingsProvider).themeMode, ThemeMode.system);

      notifier.setBrightnessPreference(AppBrightnessPreference.light);
      expect(container.read(settingsProvider).themeMode, ThemeMode.light);

      // Light -> AMOLED (must force ThemeMode.dark + amoled)
      notifier.setBrightnessPreference(AppBrightnessPreference.amoled);
      var s = container.read(settingsProvider);
      expect(s.brightnessPreference, AppBrightnessPreference.amoled);
      expect(s.themeMode, ThemeMode.dark);

      // AMOLED -> Light
      notifier.setBrightnessPreference(AppBrightnessPreference.light);
      s = container.read(settingsProvider);
      expect(s.brightnessPreference, AppBrightnessPreference.light);
      expect(s.themeMode, ThemeMode.light);

      // Light -> Dark
      notifier.setBrightnessPreference(AppBrightnessPreference.dark);
      expect(container.read(settingsProvider).themeMode, ThemeMode.dark);
    });

    test('AppDesktopScrollBehavior supports mouse and trackpad', () {
      const behavior = AppDesktopScrollBehavior();
      expect(behavior.dragDevices, contains(PointerDeviceKind.mouse));
      expect(behavior.dragDevices, contains(PointerDeviceKind.trackpad));
    });

    test('NLLB-200 registry and Cloud Providers & Kaggle notebook are valid', () {
      expect(OnnxTranslationEngine.nllbLangCodes['en'], 'eng_Latn');
      expect(OnnxTranslationEngine.nllbLangCodes['ta'], 'tam_Taml');
      expect(OnnxTranslationEngine.nllbLangCodes['hi'], 'hin_Deva');
      expect(OnnxTranslationEngine.nllbLangCodes['fr'], 'fra_Latn');
      expect(OnnxTranslationEngine.nllbLangCodes['ja'], 'jpn_Jpan');
      expect(OnnxTranslationEngine.nllbLangCodes['ko'], 'kor_Hang');

      expect(CloudTranscriptionProvider.registry.length, 6);
      final kaggleNb = File('kaggle/AI_Subtitle_Mini_2_Kaggle.ipynb');
      expect(kaggleNb.existsSync(), isTrue);
      final parsed = jsonDecode(kaggleNb.readAsStringSync()) as Map<String, dynamic>;
      expect(parsed['nbformat'], 4);
    });

    test('SegmentedDownloader handles Range and non-Range servers accurately', () async {
      final prev = HttpOverrides.current;
      HttpOverrides.global = null;
      final payload = List<int>.generate(1024 * 64, (i) => i % 251);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final tmpDir = await Directory.systemTemp.createTemp('seg_dl_');

      try {
        server.listen((req) async {
          if (req.uri.path == '/range') {
            req.response.headers.set('Accept-Ranges', 'bytes');
            if (req.method == 'HEAD') {
              req.response.headers.set('Content-Length', payload.length);
              req.response.statusCode = 200;
              await req.response.close();
              return;
            }
            final rangeHdr = req.headers.value('range');
            if (rangeHdr != null && rangeHdr.startsWith('bytes=')) {
              final parts = rangeHdr.substring(6).split('-');
              final start = int.parse(parts[0]);
              final end = parts[1].isNotEmpty ? int.parse(parts[1]) : payload.length - 1;
              final slice = payload.sublist(start, end + 1);
              req.response.statusCode = 206;
              req.response.headers.set('Content-Length', slice.length);
              req.response.headers.set('Content-Range', 'bytes $start-$end/${payload.length}');
              req.response.add(slice);
              await req.response.close();
              return;
            }
            req.response.statusCode = 200;
            req.response.headers.set('Content-Length', payload.length);
            req.response.add(payload);
            await req.response.close();
            return;
          }

          if (req.uri.path == '/norange') {
            if (req.method == 'HEAD') {
              req.response.headers.set('Content-Length', payload.length);
              req.response.statusCode = 200;
              await req.response.close();
              return;
            }
            req.response.statusCode = 200;
            req.response.headers.set('Content-Length', payload.length);
            req.response.add(payload);
            await req.response.close();
            return;
          }

          req.response.statusCode = 404;
          await req.response.close();
        });

        final baseUrl = 'http://127.0.0.1:${server.port}';
        final rangeOut = '${tmpDir.path}/range_file.bin';
        DownloadProgressStats? lastRangeStats;
        await SegmentedDownloader.downloadFile(
          url: '$baseUrl/range',
          destPath: rangeOut,
          cancelToken: CancelToken(),
          maxSegments: 3,
          minSegmentedBytes: 1024,
          onProgress: (s) => lastRangeStats = s,
        );
        expect(File(rangeOut).readAsBytesSync(), equals(payload));
        expect(lastRangeStats?.totalParts, 3);
        expect(lastRangeStats?.supportsRange, isTrue);

        final noRangeOut = '${tmpDir.path}/norange_file.bin';
        DownloadProgressStats? lastNoRangeStats;
        await SegmentedDownloader.downloadFile(
          url: '$baseUrl/norange',
          destPath: noRangeOut,
          cancelToken: CancelToken(),
          maxSegments: 3,
          minSegmentedBytes: 1024,
          onProgress: (s) => lastNoRangeStats = s,
        );
        expect(File(noRangeOut).readAsBytesSync(), equals(payload));
        expect(lastNoRangeStats?.totalParts, 1);
        expect(lastNoRangeStats?.supportsRange, isFalse);
      } finally {
        await server.close(force: true);
        await tmpDir.delete(recursive: true);
        HttpOverrides.global = prev;
      }
    });
  });
}
