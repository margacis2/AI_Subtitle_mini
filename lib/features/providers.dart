import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/platform/device_info_service.dart';
import '../core/utils/app_haptics.dart';
import '../data/database/app_database.dart';
import '../domain/entities/benchmark_record.dart';
import '../domain/entities/performance_profile.dart';
import '../domain/entities/processing_job.dart';
import '../domain/entities/project.dart';
import '../domain/entities/server_config.dart';
import '../domain/entities/subtitle_cue.dart';
import '../domain/entities/translation_pack_info.dart';
import '../domain/entities/user_settings.dart';
import '../domain/entities/whisper_model_info.dart';
import '../domain/services/job_scheduler.dart';
import '../domain/services/translation_pack_manager.dart';
import '../native/whisper/whisper_model_manager.dart';

// --- USER SETTINGS NOTIFIER ---
class UserSettingsNotifier extends Notifier<UserSettings> {
  static const String _key = 'user_settings';
  static UserSettings? preloadedInitial;

  @override
  UserSettings build() {
    if (preloadedInitial != null) {
      return preloadedInitial!;
    }
    _loadSettings();
    return const UserSettings();
  }

  Future<void> _loadSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final str = prefs.getString(_key);
      if (str != null) {
        state = UserSettings.fromMap(jsonDecode(str));
      }
    } catch (_) {}
  }

  Future<void> updateSettings(UserSettings settings) async {
    state = settings;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(settings.toMap()));
    } catch (_) {}
  }

  void setThemeMode(ThemeMode mode) => updateSettings(state.copyWith(themeMode: mode));
  void setCensorMaskType(CensorMaskType type) => updateSettings(state.copyWith(censorMaskType: type));
  void setExportFormat(String format) => updateSettings(state.copyWith(defaultExportFormat: format));
  void setModelId(String id) => updateSettings(state.copyWith(selectedModelId: id));
  void setThreadCount(int count) => updateSettings(state.copyWith(threadCount: count));
  void setPerformanceProfile(PerformanceProfile profile) => updateSettings(state.copyWith(performanceProfile: profile));
  void setExecutionMode(ExecutionMode mode) => updateSettings(state.copyWith(defaultExecutionMode: mode));
  void setOutputMode(SubtitleOutputMode mode) => updateSettings(state.copyWith(defaultOutputMode: mode));
  void setAppLocale(String code) => updateSettings(state.copyWith(appLocaleCode: code, hasSelectedAppLanguage: true));
  void setBrightnessPreference(AppBrightnessPreference pref) {
    AppHaptics.selection();
    final mode = switch (pref) {
      AppBrightnessPreference.light => ThemeMode.light,
      AppBrightnessPreference.system => ThemeMode.system,
      AppBrightnessPreference.dark || AppBrightnessPreference.amoled => ThemeMode.dark,
    };
    updateSettings(state.copyWith(
      brightnessPreference: pref,
      themeMode: mode,
    ));
  }

  void setUseLiquidGlass(bool enabled) {
    AppHaptics.selection();
    updateSettings(state.copyWith(useLiquidGlass: enabled));
  }

  void setEnableHaptics(bool enabled) {
    AppHaptics.enabled = enabled;
    if (enabled) AppHaptics.selection();
    updateSettings(state.copyWith(enableHaptics: enabled));
  }

  void setNoiseReduction(bool v) => updateSettings(state.copyWith(noiseReduction: v));
  void setWordTimestamps(bool v) => updateSettings(state.copyWith(wordTimestamps: v));
  void setSuppressHallucinations(bool v) => updateSettings(state.copyWith(suppressHallucinations: v));
  void setVadSilenceThreshold(double v) => updateSettings(state.copyWith(vadSilenceThreshold: v));
  void setAutoPreventTimelineOverlap(bool v) => updateSettings(state.copyWith(autoPreventTimelineOverlap: v));
  void setContextAwareTranslation(bool v) => updateSettings(state.copyWith(contextAwareTranslation: v));
  void setUseTranslationMemory(bool v) => updateSettings(state.copyWith(useTranslationMemory: v));
}

final settingsProvider = NotifierProvider<UserSettingsNotifier, UserSettings>(
  UserSettingsNotifier.new,
);

// --- PROJECTS NOTIFIER ---
class ProjectsNotifier extends AsyncNotifier<List<Project>> {
  final AppDatabase _db = AppDatabase();

  @override
  FutureOr<List<Project>> build() async {
    return await _db.getAllProjects();
  }

  Future<void> loadProjects() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() => _db.getAllProjects());
  }

  Future<void> addOrUpdateProject(Project project) async {
    await _db.saveProject(project);
    await loadProjects();
  }

  Future<void> deleteProject(String id) async {
    await _db.deleteProject(id);
    await loadProjects();
  }
}

final projectsProvider = AsyncNotifierProvider<ProjectsNotifier, List<Project>>(
  ProjectsNotifier.new,
);

// --- JOBS NOTIFIER ---
class JobsNotifier extends AsyncNotifier<List<ProcessingJob>> {
  final AppDatabase _db = AppDatabase();
  StreamSubscription<ProcessingJob>? _sub;

  @override
  FutureOr<List<ProcessingJob>> build() async {
    _sub?.cancel();
    _sub = JobScheduler().jobStream.listen((job) {
      if (state.hasValue) {
        final current = state.value!;
        final idx = current.indexWhere((j) => j.id == job.id);
        List<ProcessingJob> updated;
        if (idx != -1) {
          updated = List<ProcessingJob>.from(current);
          updated[idx] = job;
        } else {
          updated = [job, ...current];
        }
        state = AsyncValue.data(updated);
      }
      if (job.stage == JobStage.completed) {
        ref.read(projectsProvider.notifier).loadProjects();
        ref.invalidate(benchmarksProvider);
      }
    });

    ref.onDispose(() {
      _sub?.cancel();
    });

    return await _db.getAllJobs();
  }

  Future<void> loadJobs() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() => _db.getAllJobs());
  }

  Future<void> addJob(ProcessingJob job, {bool startImmediately = true}) async {
    await _db.saveJob(job);
    await loadJobs();
    if (startImmediately) {
      JobScheduler().triggerQueueProcessing(settings: ref.read(settingsProvider));
    }
  }

  Future<void> addBatchJobs(List<ProcessingJob> jobs, {bool startImmediately = true}) async {
    for (final job in jobs) {
      await _db.saveJob(job);
    }
    await loadJobs();
    if (startImmediately) {
      JobScheduler().triggerQueueProcessing(settings: ref.read(settingsProvider));
    }
  }

  void processAllQueued() {
    JobScheduler().triggerQueueProcessing(settings: ref.read(settingsProvider));
  }

  void processSelectedQueued(Set<String> jobIds) {
    JobScheduler().triggerQueueProcessing(
      settings: ref.read(settingsProvider),
      onlyJobIds: jobIds,
    );
  }

  Future<void> pauseJob(String id) async {
    await JobScheduler().pauseJob(id);
    await loadJobs();
  }

  Future<void> deleteJob(String id) async {
    await _db.deleteJob(id);
    await loadJobs();
  }

  Future<void> retryJob(String id) async {
    await JobScheduler().retryJob(id, settings: ref.read(settingsProvider));
    await loadJobs();
  }

  Future<void> resumeJob(String id) async {
    await JobScheduler().resumeJob(id, settings: ref.read(settingsProvider));
    await loadJobs();
  }

  Future<void> cancelJob(String id) async {
    await JobScheduler().cancelJob(id);
    await loadJobs();
  }

  Future<void> reorderPriority(String id, int newPriority) async {
    await JobScheduler().reorderJobPriority(id, newPriority);
    await loadJobs();
  }

  Future<void> clearCompleted() async {
    await _db.clearCompletedJobs();
    await loadJobs();
  }

  Future<void> deleteSelectedJobs(Set<String> ids) async {
    await _db.deleteJobsBatch(ids.toList());
    await loadJobs();
  }

  Future<void> removeFailedJobs() async {
    await _db.removeFailedJobs();
    await loadJobs();
  }

  Future<void> retrySelectedJobs(Set<String> ids) async {
    final settings = ref.read(settingsProvider);
    for (final id in ids) {
      await JobScheduler().retryJob(id, settings: settings);
    }
    await loadJobs();
  }

  Future<void> cancelSelectedJobs(Set<String> ids) async {
    for (final id in ids) {
      await JobScheduler().cancelJob(id);
    }
    await loadJobs();
  }
}

final jobsProvider = AsyncNotifierProvider<JobsNotifier, List<ProcessingJob>>(
  JobsNotifier.new,
);

// --- SERVER CONFIGS PROVIDER ---
final serverConfigsProvider = FutureProvider<List<AiServerConfig>>((ref) async {
  return await AppDatabase().getServerConfigs();
});

final activeServerConfigProvider = FutureProvider<AiServerConfig?>((ref) async {
  return await AppDatabase().getActiveServerConfig();
});

// --- BENCHMARKS & ERROR LOGS PROVIDERS ---
final benchmarksProvider = FutureProvider<List<ProcessingBenchmark>>((ref) async {
  return await AppDatabase().getRecentBenchmarks();
});

final errorLogsProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  return await AppDatabase().getErrorLogs();
});

// --- CURRENT PROJECT CUES PROVIDER ---
final projectCuesProvider = FutureProvider.family<List<SubtitleCue>, String>((ref, projectId) async {
  return await AppDatabase().getCuesForProject(projectId);
});

// --- WHISPER MODELS PROVIDER ---
final whisperModelsProvider = FutureProvider<List<WhisperModelInfo>>((ref) async {
  final settings = ref.watch(settingsProvider);
  return await WhisperModelManager().getModelsWithStatus(customDirectory: settings.customModelDirectory);
});

// --- LANGUAGE PACKS PROVIDER ---
final languagePacksProvider = FutureProvider<List<TranslationPackInfo>>((ref) async {
  return await TranslationPackManager().getPacksWithStatus();
});

// --- DIAGNOSTICS PROVIDER ---
final diagnosticsProvider = FutureProvider<DeviceDiagnostics>((ref) async {
  return await DeviceInfoService().getDiagnostics();
});
