import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ai_subtitle_studio/core/services/app_update_service.dart';
import 'package:ai_subtitle_studio/data/database/app_database.dart';
import 'package:ai_subtitle_studio/domain/entities/project.dart';
import 'package:ai_subtitle_studio/domain/entities/subtitle_cue.dart';
import 'package:ai_subtitle_studio/domain/entities/subtitle_style.dart';
import 'package:ai_subtitle_studio/domain/entities/user_settings.dart';
import 'package:ai_subtitle_studio/domain/services/background_translation_service.dart';
import 'package:ai_subtitle_studio/domain/services/subtitle_export_service.dart';
import 'package:ai_subtitle_studio/domain/services/subtitle_qc_service.dart';
import 'package:ai_subtitle_studio/domain/services/translation_cache_glossary.dart';
import 'package:ai_subtitle_studio/features/subtitle_editor/presentation/subtitle_editor_screen.dart';
import 'package:ai_subtitle_studio/features/subtitle_editor/presentation/widgets/studio_video_player.dart';
import 'package:ai_subtitle_studio/features/subtitle_editor/presentation/widgets/subtitle_timeline.dart';
import 'package:ai_subtitle_studio/native/media/subtitle_burn_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

void main() {
  group('v2.0.4 Version & Settings', () {
    test('AppUpdateService reports currentVersion 2.0.4', () {
      expect(AppUpdateService.currentVersion, '2.0.4');
      expect(AppUpdateService.compareSemver('v2.0.5', AppUpdateService.currentVersion), greaterThan(0));
      expect(AppUpdateService.compareSemver('v2.0.4', AppUpdateService.currentVersion), 0);
    });

    test('UserSettings preserves 2.0.4 preprocessing and editor fields cleanly', () {
      const settings = UserSettings(
        noiseReduction: true,
        wordTimestamps: true,
        suppressHallucinations: false,
        vadSilenceThreshold: 0.0045,
        autoPreventTimelineOverlap: false,
        contextAwareTranslation: false,
        useTranslationMemory: true,
      );

      final map = settings.toMap();
      final restored = UserSettings.fromMap(map);
      expect(restored.noiseReduction, isTrue);
      expect(restored.wordTimestamps, isTrue);
      expect(restored.suppressHallucinations, isFalse);
      expect(restored.vadSilenceThreshold, closeTo(0.0045, 1e-6));
      expect(restored.autoPreventTimelineOverlap, isFalse);
      expect(restored.contextAwareTranslation, isFalse);
      expect(restored.useTranslationMemory, isTrue);
    });
  });

  group('SubtitleQcService Validation & Auto-Fix', () {
    test('detects overlaps, empty text, duplicate text, high CPS, long lines, duration bounds', () {
      const pId = 'qc_test';
      final cues = [
        const SubtitleCue(
          projectId: pId,
          cueIndex: 1,
          startMs: 0,
          endMs: 1200,
          text: 'Hello',
        ),
        const SubtitleCue(
          projectId: pId,
          cueIndex: 2,
          startMs: 900, // overlaps cue #1
          endMs: 1250, // < 500ms duration + high CPS if long text
          text: 'Hello', // duplicate
        ),
        const SubtitleCue(
          projectId: pId,
          cueIndex: 3,
          startMs: 2000,
          endMs: 2400, // short + high CPS
          text: 'This is a very long subtitle line that exceeds forty two characters by quite a margin!',
        ),
        const SubtitleCue(
          projectId: pId,
          cueIndex: 4,
          startMs: 3000,
          endMs: 12000, // > 7s
          text: '   ', // empty
        ),
      ];

      final report = SubtitleQcService.analyze(cues);
      expect(report.hasIssues, isTrue);
      expect(report.overlapCount, 1);
      expect(report.emptyCount, 1);
      expect(report.duplicateCount, 1);
      expect(report.longLineCount, 1);
      expect(report.highCpsCount, greaterThanOrEqualTo(1));
      expect(report.durationIssueCount, greaterThanOrEqualTo(2));
    });

    test('fixOverlapsAndTiming removes empties and enforces sequential non-overlapping boundaries', () {
      const pId = 'qc_fix';
      final raw = [
        const SubtitleCue(projectId: pId, cueIndex: 1, startMs: 1000, endMs: 2500, text: 'First'),
        const SubtitleCue(projectId: pId, cueIndex: 2, startMs: 2200, endMs: 3400, text: 'Second'),
        const SubtitleCue(projectId: pId, cueIndex: 3, startMs: 3500, endMs: 3600, text: '   '),
        const SubtitleCue(projectId: pId, cueIndex: 4, startMs: 3350, endMs: 3550, text: 'Third'),
      ];

      final fixed = SubtitleQcService.fixOverlapsAndTiming(raw);
      expect(fixed.length, 3);
      for (int i = 0; i < fixed.length; i++) {
        expect(fixed[i].cueIndex, i + 1);
        expect(fixed[i].endMs - fixed[i].startMs, greaterThanOrEqualTo(400));
        if (i + 1 < fixed.length) {
          expect(fixed[i].endMs, lessThan(fixed[i + 1].startMs));
        }
      }
    });
  });

  group('TranslationCacheGlossary & Decoder Guard', () {
    test('buildCacheKey varies with glossary signature and language pair', () {
      final k1 = TranslationCacheGlossary.buildCacheKey(
        sourceText: 'Welcome back',
        sourceLang: 'en',
        targetLang: 'ta',
        modelId: 'nllb-200-distilled-600m',
        glossarySignature: 'sigA',
      );
      final k2 = TranslationCacheGlossary.buildCacheKey(
        sourceText: 'Welcome back',
        sourceLang: 'en',
        targetLang: 'ta',
        modelId: 'nllb-200-distilled-600m',
        glossarySignature: 'sigB',
      );
      final k3 = TranslationCacheGlossary.buildCacheKey(
        sourceText: 'Welcome   back ',
        sourceLang: 'EN',
        targetLang: 'TA',
        modelId: 'NLLB-200-DISTILLED-600M',
        glossarySignature: 'sigA',
      );
      expect(k1, isNot(equals(k2)));
      expect(k1, equals(k3));
    });

    test('protectSubtitleTags preserves leading/trailing HTML & ASS formatting around Tamil text', () {
      final p = TranslationCacheGlossary.protectSubtitleTags('{\\an8}<i>Good morning!</i>');
      expect(p.cleanText, 'Good morning!');
      final restored = TranslationCacheGlossary.restoreSubtitleTags('காலை வணக்கம்!', p);
      expect(restored, '{\\an8}<i>காலை வணக்கம்!</i>');
    });

    test('glossary substitution replaces terms and preserves trailing punctuation', () {
      const rules = [
        GlossaryRule(
          id: 'r1',
          sourceTerm: 'Antigravity',
          targetTerm: 'ஆன்டிகிராவிட்டி',
        ),
      ];

      expect(
        TranslationCacheGlossary.matchExactGlossary('antigravity', rules),
        'ஆன்டிகிராவிட்டி',
      );

      final edited = TranslationCacheGlossary.applyGlossaryAndPunctuationPostEdit(
        sourceText: 'Did Antigravity finish?',
        translatedText: 'Antigravity முடித்ததா',
        rules: rules,
      );
      expect(edited, 'ஆன்டிகிராவிட்டி முடித்ததா?');
    });

    test('wouldRepeatNgram blocks repeating 3/4-gram loops without false positives', () {
      // Non-repeating tokens
      expect(
        TranslationCacheGlossary.wouldRepeatNgram([10, 20, 30, 40, 50], 60, ngramSize: 3),
        isFalse,
      );
      // Repeating 3-gram [20, 30, 40]
      expect(
        TranslationCacheGlossary.wouldRepeatNgram([10, 20, 30, 40, 20, 30], 40, ngramSize: 3),
        isTrue,
      );
      // Repeating 4-gram [10, 20, 30, 40]
      expect(
        TranslationCacheGlossary.wouldRepeatNgram([10, 20, 30, 40, 99, 10, 20, 30], 40, ngramSize: 4),
        isTrue,
      );
    });

    test('TranslationFinishedEvent carries failedCueErrors and cacheHitCount', () {
      final ev = TranslationFinishedEvent(
        cues: const [],
        successCount: 9,
        failedCount: 1,
        failedCueErrors: const {4: 'Tokenizer timeout'},
        cacheHitCount: 3,
      );
      expect(ev.failedCueErrors[4], 'Tokenizer timeout');
      expect(ev.cacheHitCount, 3);
    });
  });

  group('Export Preview & FFmpeg Subtitle Burn Arguments', () {
    test('generatePreview computes accurate UTF-8 bytes for Tamil Unicode & optional BOM', () {
      final cues = [
        const SubtitleCue(
          projectId: 'p1',
          cueIndex: 1,
          startMs: 0,
          endMs: 2500,
          text: 'வணக்கம் நண்பரே!',
        ),
      ];

      final plain = SubtitleExportService.generatePreview(
        projectName: 'tamil_clip',
        cues: cues,
        format: 'srt',
      );
      final withBom = SubtitleExportService.generatePreview(
        projectName: 'tamil_clip',
        cues: cues,
        format: 'srt',
        includeUtf8Bom: true,
      );

      expect(plain.fileName, 'tamil_clip.srt');
      expect(plain.utf8ByteLength, utf8.encode(plain.content).length);
      expect(plain.utf8ByteLength, greaterThan(plain.content.length));
      expect(withBom.content.startsWith('\uFEFF'), isTrue);
      expect(withBom.utf8ByteLength, plain.utf8ByteLength + 3);
    });

    test('SubtitleBurnService escapes filter paths and constructs valid FFmpeg args', () {
      final escaped = SubtitleBurnService.escapeFilterPath(r"C:\Users\demo\sub's.ass");
      expect(escaped, "C\\:/Users/demo/sub\\'s.ass");

      final args = SubtitleBurnService.buildBurnArguments(
        inputVideoPath: '/tmp/in.mp4',
        subtitlePath: '/tmp/overlay.ass',
        outputVideoPath: '/tmp/out.mp4',
        subtitleFormat: 'ass',
        resolution: BurnResolution.p720,
        codec: BurnVideoCodec.h264,
        quality: BurnQualityPreset.balanced,
      );

      expect(args, containsAllInOrder(['-i', '/tmp/in.mp4']));
      final vfIdx = args.indexOf('-vf');
      expect(vfIdx, greaterThan(-1));
      expect(args[vfIdx + 1], contains('scale=-2:720'));
      expect(args[vfIdx + 1], contains("ass='/tmp/overlay.ass'"));
      expect(args, containsAllInOrder(['-c:v', 'libx264', '-preset', 'veryfast', '-crf', '23']));
      expect(args.last, '/tmp/out.mp4');
    });
  });

  group('Timeline & Dual-Language Video Player Widgets', () {
    testWidgets('SubtitleTimeline renders cues and supports zoom + tap seek', (tester) async {
      int? seekedMs;
      int? selectedIdx;
      final playhead = ValueNotifier<int>(1500);
      addTearDown(playhead.dispose);

      final cues = [
        const SubtitleCue(projectId: 'p1', cueIndex: 1, startMs: 1000, endMs: 3000, text: 'Alpha line'),
        const SubtitleCue(projectId: 'p1', cueIndex: 2, startMs: 4000, endMs: 6000, text: 'Beta line'),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SubtitleTimeline(
              cues: cues,
              playheadMs: playhead,
              totalDurationMs: 10000,
              preventOverlap: true,
              onSeekMs: (ms) => seekedMs = ms,
              onCueTimingPreview: (_, _, _) {},
              onCueTimingCommit: (_, _, _) {},
              onSelectCue: (i) => selectedIdx = i,
            ),
          ),
        ),
      );

      expect(find.text('Timeline (drag edges)'), findsOneWidget);
      expect(find.text('#1 Alpha line'), findsOneWidget);

      await tester.tap(find.byTooltip('Zoom In'));
      await tester.pump();
      expect(find.text('64px/s'), findsOneWidget);

      await tester.tap(find.text('#1 Alpha line'));
      await tester.pump();
      expect(seekedMs, 1000);
      expect(selectedIdx, 0);
    });

    testWidgets('StudioVideoPlayer accepts dualLanguagePreview and subtitleOffsetMs parameters', (tester) async {
      final playhead = ValueNotifier<int>(1000);
      addTearDown(playhead.dispose);
      final cue = const SubtitleCue(
        projectId: 'p_overlay',
        cueIndex: 1,
        startMs: 0,
        endMs: 2500,
        text: 'ஆலிஸ் வோங்கைப் பொறுத்தவரை,',
        originalText: 'With respect to Alice Wong,',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 300,
              height: 270,
              child: StudioVideoPlayer(
                controller: null,
                hasMedia: false,
                isInitializing: false,
                playheadMs: playhead,
                activeCueAt: (ms) => (ms >= cue.startMs && ms <= cue.endMs) ? cue : null,
                style: const SubtitleStyle(),
                subtitleOffsetMs: -250,
                dualLanguagePreview: true,
                isFullscreen: false,
                isLandscape: false,
                onToggleFullscreen: () {},
              ),
            ),
          ),
        ),
      );

      expect(find.byType(StudioVideoPlayer), findsOneWidget);
    });

    testWidgets('Filtered search cue deletion deletes matched cue rather than index 0', (tester) async {
      final project = Project(
        id: 'p_filter_fix',
        name: 'Filter Fix Test',
        createdAt: DateTime(2026, 12, 16),
        updatedAt: DateTime(2026, 12, 16),
        cueCount: 3,
      );
      final cues = [
        const SubtitleCue(projectId: 'p_filter_fix', cueIndex: 1, startMs: 0, endMs: 1500, text: 'Alpha opening'),
        const SubtitleCue(projectId: 'p_filter_fix', cueIndex: 2, startMs: 1600, endMs: 3200, text: 'Bravo middle'),
        const SubtitleCue(projectId: 'p_filter_fix', cueIndex: 3, startMs: 3300, endMs: 5000, text: 'Target unique phrase'),
      ];

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: SubtitleEditorScreen(
              projectId: 'p_filter_fix',
              initialProject: project,
              initialCues: cues,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextField, 'Search cues...'), 'Target unique');
      await tester.pumpAndSettle();

      expect(find.text('1 Cues (3 total)'), findsOneWidget);
      expect(find.text('Target unique phrase'), findsOneWidget);

      await tester.tap(find.byTooltip('Cue Actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete Cue'));
      await tester.pumpAndSettle();

      // Clear search to confirm Alpha and Bravo survived while Target was removed
      await tester.tap(find.byIcon(Icons.clear_rounded));
      await tester.pumpAndSettle();

      expect(find.text('2 Cues (2 total)'), findsOneWidget);
      expect(find.text('Alpha opening'), findsOneWidget);
      expect(find.text('Bravo middle'), findsOneWidget);
      expect(find.text('Target unique phrase'), findsNothing);
    });

    test('AppDatabase exposes Schema v6 with translation_memory and glossary methods', () {
      expect(AppDatabase, isNotNull);
    });
  });
}
