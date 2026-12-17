import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/theme/liquid_glass_chrome.dart';
import '../../../core/platform/device_info_service.dart';
import '../../../data/database/app_database.dart';
import '../../../native/storage/android_storage_service.dart';
import '../../providers.dart';

class DiagnosticsScreen extends ConsumerWidget {
  const DiagnosticsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final diagAsync = ref.watch(diagnosticsProvider);
    final logsAsync = ref.watch(errorLogsProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: StudioAppBar(
        title: const Text('Hardware & Resource Monitor'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () {
              ref.invalidate(diagnosticsProvider);
              ref.invalidate(errorLogsProvider);
            },
          ),
        ],
      ),
      body: diagAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(child: Text('Error loading diagnostics: $err')),
        data: (diag) {
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _buildSectionHeader(theme, 'CPU & HARDWARE CAPABILITIES', Icons.memory_rounded),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      _row('Device Model', '${diag.manufacturer} ${diag.deviceModel}'),
                      _row('Operating System', diag.osVersion),
                      _row('CPU / ABI', diag.cpuArchitecture),
                      _row('CPU Cores', '${diag.cpuCoreCount} logical cores'),
                      _row(
                        'CPU Utilization',
                        diag.cpuUsagePercent != null
                            ? '${diag.cpuUsagePercent!.toStringAsFixed(1)}%'
                            : 'Unavailable (OS restricted)',
                      ),
                      _row(
                        'ARM NEON SIMD',
                        diag.hasNeonAcceleration ? 'Verified Active' : 'Not Available',
                        highlight: diag.hasNeonAcceleration,
                      ),
                      _row(
                        'ARMv8.2 FP16',
                        diag.hasFp16Acceleration ? 'Compiled & Supported' : 'Standard F32/INT8',
                        highlight: diag.hasFp16Acceleration,
                      ),
                      _row(
                        'Android NNAPI',
                        diag.nnapiAvailable ? 'API Available (ONNX probed)' : 'Unavailable (< API 27)',
                      ),
                      _row(
                        'Vulkan Hardware',
                        diag.vulkanHardwareLevel >= 0 ? 'Level ${diag.vulkanHardwareLevel} (CPU Whisper active)' : 'Not Reported',
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              _buildSectionHeader(theme, 'MEMORY, BATTERY & THERMAL', Icons.thermostat_rounded),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      _row('Device RAM', diag.formattedRam, isWarning: diag.lowMemory),
                      _row(
                        'App Memory (PSS)',
                        diag.appMemoryMb != null
                            ? '${diag.appMemoryMb!.toStringAsFixed(1)} MB'
                            : 'Unavailable on this host',
                      ),
                      _row('Battery Level', diag.batteryLevel >= 0 ? '${diag.batteryLevel}%' : 'Unavailable'),
                      _row('Charging State', diag.batteryState.name.toUpperCase()),
                      if (diag.batteryTempC != null)
                        _row('Battery Temp', '${diag.batteryTempC!.toStringAsFixed(1)} °C'),
                      _row(
                        'Thermal Status',
                        diag.thermalStatusLabel,
                        isWarning: diag.thermalStatusCode >= 3,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              _buildSectionHeader(theme, 'STORAGE USAGE', Icons.storage_rounded),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      _row('Internal Storage', diag.formattedStorage),
                      _row('Whisper Models', DeviceDiagnostics.formatBytes(diag.whisperModelsBytes)),
                      _row('Translation Packs', DeviceDiagnostics.formatBytes(diag.translationPacksBytes)),
                      _row('Temp Audio Cache', DeviceDiagnostics.formatBytes(diag.cacheBytes)),
                      _row('Total App Data', DeviceDiagnostics.formatBytes(diag.appDataBytes)),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.cleaning_services_rounded, size: 16),
                          label: const Text('Clear Temp Cache'),
                          onPressed: () async {
                            final freed = await AndroidStorageService.clearTempCache();
                            ref.invalidate(diagnosticsProvider);
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Cleared ${DeviceDiagnostics.formatBytes(freed)} of temp audio cache.')),
                              );
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              _buildSectionHeader(theme, 'HYBRID NATIVE RUNTIME STATUS', Icons.speed_rounded),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      _row(
                        'C++ Native Engine',
                        diag.cppEngineLoaded ? 'Loaded (libai_sub_engine.so)' : 'Host Fallback',
                        highlight: diag.cppEngineLoaded,
                      ),
                      _row(
                        'Rust Orchestrator',
                        diag.rustOrchestratorLoaded ? 'Loaded (libai_sub_rust.so)' : 'Host Fallback',
                        highlight: diag.rustOrchestratorLoaded,
                      ),
                      _row('Inference Backend', diag.nativeBackendSummary),
                      _row('Translation Runtime', 'ONNX Runtime Mobile (Zero-Copy Argmax)'),
                      _row('Media Pipeline', 'FFmpegKit + Native Streaming WAV/VAD'),
                      _row('Database Engine', 'SQLite 3 (WAL mode, Schema v6)'),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _buildSectionHeader(theme, 'RECENT ERROR LOGS', Icons.bug_report_outlined),
                  TextButton(
                    onPressed: () async {
                      await AppDatabase().clearErrorLogs();
                      ref.invalidate(errorLogsProvider);
                    },
                    child: const Text('Clear'),
                  ),
                ],
              ),
              logsAsync.when(
                loading: () => const SizedBox.shrink(),
                error: (_, __) => const SizedBox.shrink(),
                data: (logs) {
                  if (logs.isEmpty) {
                    return const Card(
                      child: Padding(
                        padding: EdgeInsets.all(14),
                        child: Text('No recorded runtime errors.'),
                      ),
                    );
                  }
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        children: logs.take(15).map((l) {
                          return ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text('${l['source']}: ${l['message']}', maxLines: 2, overflow: TextOverflow.ellipsis),
                            subtitle: Text(l['created_at']?.toString() ?? '', style: const TextStyle(fontSize: 11)),
                          );
                        }).toList(),
                      ),
                    ),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSectionHeader(ThemeData theme, String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Row(
        children: [
          Icon(icon, size: 18, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Text(
            title,
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.bold,
              letterSpacing: 0.8,
              color: theme.colorScheme.primary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String val, {bool highlight = false, bool isWarning = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text(label, style: const TextStyle(color: Colors.grey))),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              val,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: isWarning
                    ? Colors.orangeAccent
                    : (highlight ? Colors.green : null),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
