import 'dart:async';
import 'dart:io';
import 'package:uuid/uuid.dart';
import '../../core/platform/device_info_service.dart';
import '../../core/platform/foreground_service_bridge.dart';
import '../../data/database/app_database.dart';
import '../../data/remote/ai_server_client.dart';
import '../../native/bindings/rust_scheduler_ffi.dart';
import '../../native/media/audio_extractor.dart';
import '../../native/media/wav_utils.dart';
import '../../native/storage/media_library_service.dart';
import '../../native/whisper/whisper_engine.dart';
import '../../native/whisper/whisper_model_manager.dart';
import '../entities/benchmark_record.dart';
import '../entities/performance_profile.dart';
import '../entities/processing_job.dart';
import '../entities/project.dart';
import '../entities/subtitle_cue.dart';
import '../entities/user_settings.dart';
import 'offline_translation_engine.dart';
import 'pipeline_progress.dart';
import 'profanity_filter_service.dart';
import 'subtitle_splitting_service.dart';
import 'translation_pack_manager.dart';

class ProjectCuesEvent {
  final String projectId;
  final List<SubtitleCue> cues;
  const ProjectCuesEvent({required this.projectId, required this.cues});
}

class JobScheduler {
  static final JobScheduler _instance = JobScheduler._internal();
  factory JobScheduler() => _instance;
  JobScheduler._internal() {
    ForegroundServiceBridge().listenCancelEvents(() {
      if (_currentActiveJobId != null) {
        cancelJob(_currentActiveJobId!);
      }
    });
  }

  final AppDatabase _db = AppDatabase();
  final AudioExtractor _audioExtractor = AudioExtractor();
  final WhisperEngine _whisperEngine = WhisperEngine();
  final WhisperModelManager _modelManager = WhisperModelManager();
  final OfflineTranslationEngine _translationEngine = OfflineTranslationEngine();
  final SubtitleSplittingService _splittingService = const SubtitleSplittingService();
  final RustSchedulerFfi _rust = RustSchedulerFfi();
  final AiServerClient _serverClient = AiServerClient();

  final StreamController<ProcessingJob> _jobStreamController = StreamController<ProcessingJob>.broadcast();
  Stream<ProcessingJob> get jobStream => _jobStreamController.stream;

  final StreamController<ProjectCuesEvent> _cuesStreamController = StreamController<ProjectCuesEvent>.broadcast();
  Stream<ProjectCuesEvent> get cuesStream => _cuesStreamController.stream;

  void notifyCuesUpdated(String projectId, List<SubtitleCue> cues) {
    _cuesStreamController.add(ProjectCuesEvent(projectId: projectId, cues: cues));
  }

  final Set<String> _cancelledJobIds = {};
  final Set<String> _pausedJobIds = {};
  bool _isProcessing = false;
  String? _currentActiveJobId;
  Set<String>? _selectedFilterIds;

  bool get isProcessing => _isProcessing;

  void triggerQueueProcessing({UserSettings? settings, Set<String>? onlyJobIds}) {
    _selectedFilterIds = onlyJobIds;
    if (_isProcessing) return;
    _processLoop(settings ?? const UserSettings());
  }

  Future<void> _processLoop(UserSettings settings) async {
    _isProcessing = true;
    try {
      while (true) {
        final diag = await DeviceInfoService().getDiagnostics();
        final policy = _rust.recommendPolicy(
          profileCode: settings.performanceProfile.code,
          thermalStatus: diag.thermalStatusCode,
          batteryPct: diag.batteryLevel,
          isCharging: diag.batteryState.name == 'charging',
          availableRamMb: diag.availableRamMb,
          cpuCores: diag.cpuCoreCount,
        );

        final allJobs = await _db.getAllJobs();
        final queued = allJobs.where((j) {
          if (j.stage != JobStage.queued) return false;
          if (_selectedFilterIds != null && !_selectedFilterIds!.contains(j.id)) return false;
          return true;
        }).toList();

        if (queued.isEmpty) break;

        for (final j in queued) {
          _rust.enqueue(
            id: j.id,
            projectId: j.projectId,
            priority: j.priority,
            totalChunks: j.totalChunks ?? 1,
            modelSizeMb: 150,
            createdMs: j.createdAt.millisecondsSinceEpoch,
          );
        }

        final nextId = _rust.nextJob(maxConcurrency: settings.sequentialBatchOnly ? 1 : policy.maxConcurrency);
        final job = queued.where((j) => j.id == nextId).firstOrNull ?? queued.first;

        _currentActiveJobId = job.id;
        await _executeJob(job, settings, diag, policy);
        _rust.markFinished(job.id);
        _currentActiveJobId = null;
      }
    } catch (e, st) {
      await _db.logError(source: 'JobScheduler', message: e.toString(), details: st.toString());
    } finally {
      _isProcessing = false;
      _currentActiveJobId = null;
      _selectedFilterIds = null;
      _whisperEngine.unloadCachedModel();
      await ForegroundServiceBridge().stop();
    }
  }

  Future<void> _executeJob(
    ProcessingJob job,
    UserSettings settings,
    DeviceDiagnostics diag,
    RustPolicyRecommendation policy,
  ) async {
    try {
      if (_cancelledJobIds.contains(job.id)) {
        throw Exception('Job cancelled by user.');
      }

      final project = await _db.getProject(job.projectId);
      if (project == null) {
        final failed = job.copyWith(
          stage: JobStage.failed,
          errorDetails: 'Project metadata not found.',
          currentStep: 'Failed: project metadata missing',
        );
        await _db.saveJob(failed);
        _jobStreamController.add(failed);
        return;
      }

      String audioPath = project.audioPath ?? '';
      final needsExtraction = audioPath.isEmpty || !File(audioPath).existsSync();
      final needsTranslation = project.targetLanguage != null &&
          project.targetLanguage!.isNotEmpty &&
          project.targetLanguage != project.sourceLanguage;

      final tracker = PipelineProgressTracker(
        needsExtraction: needsExtraction,
        needsTranslation: needsTranslation,
      );

      tracker.beginStage(PipelineStage.inspection, indeterminate: true);
      await _updateJob(
        job,
        JobStage.preparing,
        tracker.overallProgress,
        'Inspecting media source...',
      );
      await ForegroundServiceBridge().startOrUpdate(
        title: project.name,
        stage: 'Inspecting media...',
        progressPercent: (tracker.overallProgress * 100).round(),
      );

      String? materializedTempPath;
      String? resolvedMediaPath = project.mediaPath;
      if (needsExtraction &&
          resolvedMediaPath != null &&
          resolvedMediaPath.startsWith('content://')) {
        resolvedMediaPath = await MediaLibraryService().materializeToLocalPath(
          resolvedMediaPath,
          fileName: project.name.contains('.') ? project.name : null,
        );
        materializedTempPath = resolvedMediaPath;
      }
      tracker.completeStage(PipelineStage.inspection);

      // 1. Extract 16kHz Mono PCM WAV
      if (needsExtraction) {
        if (resolvedMediaPath != null && File(resolvedMediaPath).existsSync()) {
          tracker.beginStage(PipelineStage.extraction);
          await _updateJob(
            job,
            JobStage.extractingAudio,
            tracker.overallProgress,
            'Extracting 16kHz audio track...',
          );
          final extractedFile = await _audioExtractor.extractAudio(
            inputPath: resolvedMediaPath,
            knownDurationMs: project.durationMs,
            applyNoiseReduction: settings.noiseReduction,
            isCancelled: () => _cancelledJobIds.contains(job.id) || _pausedJobIds.contains(job.id),
            onProgress: (p, s) {
              tracker.updateStage(PipelineStage.extraction, p);
              final pct = tracker.overallProgress;
              _updateJob(job, JobStage.extractingAudio, pct, s);
              ForegroundServiceBridge().startOrUpdate(
                title: project.name,
                stage: s,
                progressPercent: (pct * 100).round(),
              );
            },
          );
          audioPath = extractedFile.path;
          await _db.saveProject(project.copyWith(audioPath: audioPath));
          tracker.completeStage(PipelineStage.extraction);
        } else {
          throw Exception('Media file could not be accessed.');
        }
      }
      if (materializedTempPath != null) {
        try {
          final tmp = File(materializedTempPath);
          if (await tmp.exists()) await tmp.delete();
        } catch (_) {}
      }

      if (_pausedJobIds.contains(job.id)) {
        await _markPaused(job, job.currentChunk ?? 1);
        return;
      }
      if (_cancelledJobIds.contains(job.id)) {
        throw Exception('Job cancelled by user.');
      }

      final audioFile = File(audioPath);
      final totalAudioMs = WavUtils.getDurationMs(audioFile);
      final audioDurationSec = (totalAudioMs / 1000).round();
      final effectiveMode = job.executionMode;

      List<SubtitleCue> rawCues;
      int loadTimeMs = 0;
      int processTimeMs = 0;
      double measuredRtf;
      String backendLabel;

      if (effectiveMode == ExecutionMode.local) {
        // 2A. Local Native C++ Whisper Inference
        final selectedModelId = job.selectedModel.isNotEmpty ? job.selectedModel : project.selectedModel;
        final models = await _modelManager.getModelsWithStatus(customDirectory: settings.customModelDirectory);
        final matchingModel = models.where((m) => m.id.toLowerCase() == selectedModelId.toLowerCase()).firstOrNull;

        if (matchingModel == null ||
            !matchingModel.isInstalled ||
            matchingModel.localPath == null ||
            !File(matchingModel.localPath!).existsSync()) {
          throw StateError(
            'Whisper ${selectedModelId.toUpperCase()} model is not installed locally. Download it in AI Models.',
          );
        }

        if (diag.availableRamMb > 0 && !matchingModel.isRamCompatible(diag.availableRamMb)) {
          throw StateError(
            'Available RAM (${diag.availableRamMb} MB) is below the safe threshold (${matchingModel.minRamMb} MB) for ${matchingModel.displayName}. Choose a smaller quantized model.',
          );
        }

        final existingCues = await _db.getCuesForProject(project.id);
        final startChunkIdx = ((job.pausedAtChunk ?? job.currentChunk ?? 1) - 1).clamp(0, 100000);
        final effectiveThreads = settings.performanceProfile == PerformanceProfile.auto
            ? policy.threads
            : settings.threadCount.clamp(1, policy.threads.clamp(2, 8));

        tracker.beginStage(PipelineStage.transcription);
        await _updateJob(
          job,
          JobStage.transcribing,
          tracker.overallProgress,
          policy.throttled ? '${policy.reason} ($effectiveThreads threads)...' : 'Running native C++ Whisper ($effectiveThreads threads)...',
          audioDurationSeconds: audioDurationSec,
        );

        final metrics = await _whisperEngine.transcribe(
          audioPath: audioPath,
          modelPath: matchingModel.localPath!,
          projectId: project.id,
          language: project.sourceLanguage,
          threadCount: effectiveThreads,
          targetChunkMs: policy.chunkMs,
          startChunkIndex: startChunkIdx,
          availableRamBytes: diag.availableRamBytes,
          enableVad: settings.enableVad,
          normalizeAudio: settings.normalizeAudio,
          noiseReduction: settings.noiseReduction,
          wordTimestamps: settings.wordTimestamps,
          suppressHallucinations: settings.suppressHallucinations,
          vadSilenceThreshold: settings.vadSilenceThreshold,
          existingCues: existingCues,
          isCancelled: () => _cancelledJobIds.contains(job.id),
          isPaused: () => _pausedJobIds.contains(job.id),
          onCuesGenerated: (newlyGenerated, allAccumulated) async {
            final splitCues = _splittingService.splitCues(allAccumulated);
            final masked = ProfanityFilterService.maskCues(
              splitCues,
              settings.censorMaskType,
              placeholder: settings.censorPlaceholder,
            );
            await _db.replaceCuesForProject(project.id, masked);
            _cuesStreamController.add(ProjectCuesEvent(projectId: project.id, cues: masked));
          },
          onProgress: (p, s) {
            tracker.updateStage(PipelineStage.transcription, p);
            _updateJob(job, JobStage.transcribing, tracker.overallProgress, s, audioDurationSeconds: audioDurationSec);
          },
          onDetailedProgress: ({
            required double progress,
            required String step,
            int? currentChunk,
            int? totalChunks,
            Duration? elapsed,
            Duration? estimatedRemaining,
            Duration? audioDuration,
            double? rtf,
          }) {
            tracker.updateStage(PipelineStage.transcription, progress);
            final pct = tracker.overallProgress;
            _updateJob(
              job,
              JobStage.transcribing,
              pct,
              step,
              elapsedSeconds: elapsed?.inSeconds,
              etaSeconds: estimatedRemaining?.inSeconds,
              audioDurationSeconds: audioDuration?.inSeconds ?? audioDurationSec,
              currentChunk: currentChunk,
              totalChunks: totalChunks,
              rtf: rtf,
            );
            ForegroundServiceBridge().startOrUpdate(
              title: project.name,
              stage: step,
              progressPercent: (pct * 100).round(),
            );
          },
        );

        rawCues = metrics.cues;
        loadTimeMs = metrics.loadTimeMs;
        processTimeMs = metrics.processTimeMs;
        measuredRtf = metrics.rtf;
        backendLabel = diag.hasNeonAcceleration ? 'whisper.cpp (ARM64 NEON)' : 'whisper.cpp (CPU)';
        tracker.completeStage(PipelineStage.transcription);
      } else {
        // 2B. Cloud API or User-Hosted Server Transcription
        final activeServer = await _db.getActiveServerConfig();
        if (activeServer == null) {
          throw StateError('No active Cloud/Remote server configured. Open Cloud & Server Settings to configure one.');
        }

        final sw = Stopwatch()..start();
        tracker.beginStage(PipelineStage.transcription);
        await _updateJob(
          job,
          JobStage.transcribing,
          tracker.overallProgress,
          'Uploading audio to ${activeServer.name}...',
          audioDurationSeconds: audioDurationSec,
        );

        rawCues = await _serverClient.transcribeRemote(
          config: activeServer,
          audioPath: audioPath,
          projectId: project.id,
          language: project.sourceLanguage,
          isCancelled: () => _cancelledJobIds.contains(job.id) || _pausedJobIds.contains(job.id),
          onProgress: (p, s) {
            tracker.updateStage(PipelineStage.transcription, p);
            final pct = tracker.overallProgress;
            _updateJob(job, JobStage.transcribing, pct, s, elapsedSeconds: sw.elapsed.inSeconds);
            ForegroundServiceBridge().startOrUpdate(
              title: project.name,
              stage: s,
              progressPercent: (pct * 100).round(),
            );
          },
        );
        sw.stop();
        processTimeMs = sw.elapsedMilliseconds;
        measuredRtf = totalAudioMs > 0 ? processTimeMs / totalAudioMs : 0.0;
        backendLabel = '${effectiveMode.displayName} (${activeServer.name})';
        tracker.completeStage(PipelineStage.transcription);
      }

      if (_pausedJobIds.contains(job.id)) {
        await _markPaused(job, job.currentChunk ?? 1);
        return;
      }
      if (_cancelledJobIds.contains(job.id)) {
        throw Exception('Job cancelled by user.');
      }

      // 3. Translation (Local ONNX or Remote Server)
      List<SubtitleCue> cuesToFormat = rawCues;
      if (needsTranslation) {
        tracker.beginStage(PipelineStage.translation);
        await _updateJob(job, JobStage.translating, tracker.overallProgress, 'Translating subtitles to ${project.targetLanguage}...');
        final transWatch = Stopwatch()..start();

        if (effectiveMode == ExecutionMode.local) {
          final packs = await TranslationPackManager().getPacksWithStatus();
          final matchingPack = packs
              .where((p) => p.sourceLang == project.sourceLanguage && p.targetLang == project.targetLanguage && p.isInstalled)
              .firstOrNull ??
              packs.where((p) => p.id == 'nllb-200-600m' && p.isInstalled).firstOrNull;

          if (matchingPack == null || matchingPack.localPath == null) {
            throw StateError(
              'No installed local translation pack supports ${project.sourceLanguage} -> ${project.targetLanguage}. Install a compatible pack or NLLB-200 in Language Packs.',
            );
          }

          cuesToFormat = await _translationEngine.translateCues(
            cues: rawCues,
            sourceLang: project.sourceLanguage,
            targetLang: project.targetLanguage!,
            packLocalPath: matchingPack.localPath,
            outputMode: project.outputMode,
            isCancelled: () => _cancelledJobIds.contains(job.id),
            onProgress: (p, s) {
              tracker.updateStage(PipelineStage.translation, p);
              final elapsedSec = transWatch.elapsed.inSeconds;
              final etaSec = p > 0.05 ? ((elapsedSec / p) - elapsedSec).round() : null;
              _updateJob(
                job,
                JobStage.translating,
                tracker.overallProgress,
                s,
                elapsedSeconds: elapsedSec,
                etaSeconds: etaSec,
              );
            },
          );
        } else {
          final activeServer = await _db.getActiveServerConfig();
          if (activeServer == null) {
            throw StateError('No active Cloud/Remote server configured for translation.');
          }
          cuesToFormat = await _serverClient.translateRemote(
            config: activeServer,
            cues: rawCues,
            sourceLang: project.sourceLanguage,
            targetLang: project.targetLanguage!,
            outputMode: project.outputMode,
            isCancelled: () => _cancelledJobIds.contains(job.id),
            onProgress: (p, s) {
              tracker.updateStage(PipelineStage.translation, p);
              _updateJob(job, JobStage.translating, tracker.overallProgress, s);
            },
          );
        }
        transWatch.stop();
        tracker.completeStage(PipelineStage.translation);
      }

      if (_cancelledJobIds.contains(job.id)) {
        throw Exception('Job cancelled by user.');
      }

      // 4. Formatting, Splitting, Profanity Policy & Save
      tracker.beginStage(PipelineStage.formatting);
      await _updateJob(job, JobStage.formatting, tracker.overallProgress, 'Formatting subtitle cues & timing...');
      final splitCues = _splittingService.splitCues(cuesToFormat);
      final finalCues = ProfanityFilterService.maskCues(
        splitCues,
        settings.censorMaskType,
        placeholder: settings.censorPlaceholder,
      );

      await _db.replaceCuesForProject(project.id, finalCues);
      _cuesStreamController.add(ProjectCuesEvent(projectId: project.id, cues: finalCues));

      await _db.saveProject(project.copyWith(
        status: ProjectStatus.ready,
        cueCount: finalCues.length,
        updatedAt: DateTime.now(),
      ));

      // Record genuine benchmark telemetry
      if (processTimeMs > 0 && totalAudioMs > 0) {
        await _db.recordBenchmark(ProcessingBenchmark(
          id: const Uuid().v4(),
          jobId: job.id,
          modelId: job.selectedModel,
          backend: backendLabel,
          deviceAbi: diag.supportedAbis.isNotEmpty ? diag.supportedAbis.first : diag.cpuArchitecture,
          audioDurationMs: totalAudioMs,
          loadTimeMs: loadTimeMs,
          processTimeMs: processTimeMs,
          rtf: measuredRtf,
          availableRamMbBefore: diag.availableRamMb,
          threads: policy.threads,
          createdAt: DateTime.now(),
        ));
      }

      final completedJob = job.copyWith(
        stage: JobStage.completed,
        progress: 1.0,
        currentStep: 'Completed (${finalCues.length} cues · ${measuredRtf.toStringAsFixed(2)}x RTF)',
        completedAt: DateTime.now(),
        etaSeconds: 0,
        rtf: measuredRtf,
      );
      await _db.saveJob(completedJob);
      _jobStreamController.add(completedJob);
    } catch (e, st) {
      if (_pausedJobIds.contains(job.id)) {
        await _markPaused(job, job.currentChunk ?? 1);
        return;
      }

      final isCancel = e.toString().toLowerCase().contains('cancelled') || _cancelledJobIds.contains(job.id);
      if (!isCancel) {
        await _db.logError(source: 'Job:${job.title}', message: e.toString(), details: st.toString());
      }
      final endJob = job.copyWith(
        stage: isCancel ? JobStage.cancelled : JobStage.failed,
        errorDetails: isCancel ? null : e.toString(),
        currentStep: isCancel ? 'Job cancelled by user' : 'Failed: $e',
        completedAt: DateTime.now(),
        clearEta: true,
      );
      await _db.saveJob(endJob);
      _jobStreamController.add(endJob);
    } finally {
      _cancelledJobIds.remove(job.id);
      _pausedJobIds.remove(job.id);
    }
  }

  Future<void> _markPaused(ProcessingJob job, int chunk) async {
    final latest = await _db.getJob(job.id) ?? job;
    final paused = latest.copyWith(
      stage: JobStage.paused,
      pausedAtChunk: chunk,
      currentStep: 'Paused at chunk $chunk of ${latest.totalChunks ?? 1}',
      clearEta: true,
    );
    await _db.saveJob(paused);
    _jobStreamController.add(paused);
  }

  Future<void> _updateJob(
    ProcessingJob job,
    JobStage stage,
    double progress,
    String step, {
    int? elapsedSeconds,
    int? etaSeconds,
    int? audioDurationSeconds,
    int? currentChunk,
    int? totalChunks,
    double? rtf,
  }) async {
    final latest = await _db.getJob(job.id) ?? job;
    final updated = latest.copyWith(
      stage: stage,
      progress: progress.clamp(0.0, 1.0),
      currentStep: step,
      elapsedSeconds: elapsedSeconds ?? latest.elapsedSeconds,
      etaSeconds: etaSeconds ?? latest.etaSeconds,
      audioDurationSeconds: audioDurationSeconds ?? latest.audioDurationSeconds,
      currentChunk: currentChunk ?? latest.currentChunk,
      totalChunks: totalChunks ?? latest.totalChunks,
      rtf: rtf ?? latest.rtf,
    );
    await _db.saveJob(updated);
    _jobStreamController.add(updated);
  }

  Future<void> pauseJob(String jobId) async {
    _pausedJobIds.add(jobId);
    _rust.pause(jobId);
    final job = await _db.getJob(jobId);
    if (job != null && job.stage == JobStage.queued) {
      await _markPaused(job, job.currentChunk ?? 1);
    }
  }

  Future<void> cancelJob(String jobId) async {
    _cancelledJobIds.add(jobId);
    _rust.cancel(jobId);
    final job = await _db.getJob(jobId);
    if (job != null) {
      final cancelled = job.copyWith(
        stage: JobStage.cancelled,
        currentStep: 'Job cancelled by user',
        completedAt: DateTime.now(),
        clearEta: true,
      );
      await _db.saveJob(cancelled);
      _jobStreamController.add(cancelled);
    }
  }

  Future<void> retryJob(String jobId, {UserSettings? settings}) async {
    _cancelledJobIds.remove(jobId);
    _pausedJobIds.remove(jobId);
    final job = await _db.getJob(jobId);
    if (job != null) {
      final retried = job.copyWith(
        stage: JobStage.queued,
        progress: 0.0,
        currentStep: 'Queued for retry (#${job.retryCount + 1})',
        retryCount: job.retryCount + 1,
        clearErrorDetails: true,
        clearCompletedAt: true,
        clearEta: true,
        pausedAtChunk: 1,
      );
      await _db.saveJob(retried);
      _jobStreamController.add(retried);
      triggerQueueProcessing(settings: settings);
    }
  }

  Future<void> resumeJob(String jobId, {UserSettings? settings}) async {
    _cancelledJobIds.remove(jobId);
    _pausedJobIds.remove(jobId);
    _rust.resume(jobId);
    final job = await _db.getJob(jobId);
    if (job != null) {
      final chunkToResume = job.pausedAtChunk ?? ((job.currentChunk != null && job.currentChunk! > 1) ? job.currentChunk! : 1);
      final resumed = job.copyWith(
        stage: JobStage.queued,
        currentStep: 'Resuming from chunk $chunkToResume of ${job.totalChunks ?? 1}...',
        clearErrorDetails: true,
        clearCompletedAt: true,
        pausedAtChunk: chunkToResume,
      );
      await _db.saveJob(resumed);
      _jobStreamController.add(resumed);
      triggerQueueProcessing(settings: settings);
    }
  }

  Future<void> reorderJobPriority(String jobId, int newPriority) async {
    _rust.reorder(jobId, newPriority);
    await _db.updateJobPriority(jobId, newPriority);
  }

  Future<void> recoverOrphanedJobs() async {
    final allJobs = await _db.getAllJobs();
    for (final job in allJobs) {
      if (job.stage.isRunning) {
        final existingCues = await _db.getCuesForProject(job.projectId);
        final recoverable = job.copyWith(
          stage: JobStage.recoverable,
          pausedAtChunk: job.currentChunk ?? 1,
          currentStep:
              'Interrupted at chunk ${job.currentChunk ?? 0}/${job.totalChunks ?? 0} (${existingCues.length} cues saved). Tap Resume.',
        );
        await _db.saveJob(recoverable);
        _jobStreamController.add(recoverable);
      }
    }
  }
}
