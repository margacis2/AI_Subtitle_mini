import 'dart:io';
import 'package:battery_plus/battery_plus.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/services.dart';
import '../../native/bindings/native_engine_ffi.dart';
import '../../native/bindings/rust_scheduler_ffi.dart';

class DeviceDiagnostics {
  final String deviceModel;
  final String manufacturer;
  final String osVersion;
  final int sdkInt;
  final String cpuArchitecture;
  final List<String> supportedAbis;
  final int cpuCoreCount;
  final int batteryLevel;
  final BatteryState batteryState;
  final double? batteryTempC;
  final int thermalStatusCode;
  final String thermalStatusLabel;
  final int totalRamBytes;
  final int availableRamBytes;
  final bool lowMemory;
  final int internalFreeBytes;
  final int internalTotalBytes;
  final int whisperModelsBytes;
  final int translationPacksBytes;
  final int cacheBytes;
  final int appDataBytes;
  final bool hasNeonAcceleration;
  final bool hasFp16Acceleration;
  final bool nnapiAvailable;
  final int vulkanHardwareLevel;
  final bool cppEngineLoaded;
  final bool rustOrchestratorLoaded;
  final String nativeBackendSummary;
  final double? appMemoryMb;
  final double? cpuUsagePercent;

  const DeviceDiagnostics({
    required this.deviceModel,
    required this.manufacturer,
    required this.osVersion,
    required this.sdkInt,
    required this.cpuArchitecture,
    required this.supportedAbis,
    required this.cpuCoreCount,
    required this.batteryLevel,
    required this.batteryState,
    this.batteryTempC,
    required this.thermalStatusCode,
    required this.thermalStatusLabel,
    required this.totalRamBytes,
    required this.availableRamBytes,
    required this.lowMemory,
    required this.internalFreeBytes,
    required this.internalTotalBytes,
    required this.whisperModelsBytes,
    required this.translationPacksBytes,
    required this.cacheBytes,
    required this.appDataBytes,
    required this.hasNeonAcceleration,
    required this.hasFp16Acceleration,
    required this.nnapiAvailable,
    required this.vulkanHardwareLevel,
    required this.cppEngineLoaded,
    required this.rustOrchestratorLoaded,
    required this.nativeBackendSummary,
    this.appMemoryMb,
    this.cpuUsagePercent,
  });

  int get availableRamMb => availableRamBytes ~/ (1024 * 1024);
  int get totalRamMb => totalRamBytes ~/ (1024 * 1024);

  String get formattedRam {
    if (totalRamBytes <= 0) return 'Unavailable on this host';
    final availGb = (availableRamBytes / (1024 * 1024 * 1024)).toStringAsFixed(2);
    final totalGb = (totalRamBytes / (1024 * 1024 * 1024)).toStringAsFixed(2);
    return '$availGb GB free / $totalGb GB total${lowMemory ? ' (LOW MEMORY)' : ''}';
  }

  String get formattedStorage {
    if (internalTotalBytes <= 0) return 'Unavailable on this host';
    final freeGb = (internalFreeBytes / (1024 * 1024 * 1024)).toStringAsFixed(1);
    final totGb = (internalTotalBytes / (1024 * 1024 * 1024)).toStringAsFixed(1);
    return '$freeGb GB free / $totGb GB total';
  }

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 MB';
    final mb = bytes / (1024 * 1024);
    if (mb >= 1024) return '${(mb / 1024).toStringAsFixed(2)} GB';
    return '${mb.toStringAsFixed(1)} MB';
  }
}

class DeviceInfoService {
  static final DeviceInfoService _instance = DeviceInfoService._internal();
  factory DeviceInfoService() => _instance;
  DeviceInfoService._internal();

  static const MethodChannel _hardwareChannel = MethodChannel('com.aisubtitle.ai_sub_mini/hardware');
  final DeviceInfoPlugin _deviceInfoPlugin = DeviceInfoPlugin();
  final Battery _battery = Battery();

  Future<DeviceDiagnostics> getDiagnostics() async {
    final cppCaps = NativeEngineFfi().probeCapabilities();
    final cppLoaded = NativeEngineFfi().isAvailable;
    final rustLoaded = RustSchedulerFfi().isAvailable;

    if (Platform.isAndroid) {
      try {
        final raw = await _hardwareChannel.invokeMapMethod<String, dynamic>('getHardwareDiagnostics');
        if (raw != null) {
          final isCharging = raw['isCharging'] == true;
          final abis = (raw['supportedAbis'] as List?)?.map((e) => e.toString()).toList() ?? const <String>[];
          final primaryAbi = raw['primaryAbi'] as String? ?? (abis.isNotEmpty ? abis.first : 'arm64-v8a');
          final hasNeon = cppCaps?.hasNeon ?? (primaryAbi.contains('arm64') || primaryAbi.contains('armeabi-v7a'));
          final hasFp16 = cppCaps?.hasFp16 ?? false;
          final nnapi = raw['nnapiAvailable'] == true;
          final vulkan = (raw['vulkanHardwareLevel'] as num?)?.toInt() ?? -1;

          final backendDesc = [
            'Whisper C++ CPU (${hasNeon ? 'NEON' : primaryAbi}${hasFp16 ? '+FP16' : ''})',
            if (nnapi) 'ONNX CPU/XNNPACK (NNAPI probed)',
          ].join(' · ');

          return DeviceDiagnostics(
            deviceModel: raw['model'] as String? ?? 'Android Device',
            manufacturer: raw['manufacturer'] as String? ?? 'Unknown',
            osVersion: raw['osVersion'] as String? ?? 'Android',
            sdkInt: (raw['sdkInt'] as num?)?.toInt() ?? 0,
            cpuArchitecture: '$primaryAbi (${abis.join(', ')})',
            supportedAbis: abis,
            cpuCoreCount: (raw['cpuCores'] as num?)?.toInt() ?? Platform.numberOfProcessors,
            batteryLevel: (raw['batteryPercent'] as num?)?.toInt() ?? -1,
            batteryState: isCharging ? BatteryState.charging : BatteryState.discharging,
            batteryTempC: (raw['batteryTempC'] as num?)?.toDouble(),
            thermalStatusCode: (raw['thermalStatusCode'] as num?)?.toInt() ?? -1,
            thermalStatusLabel: raw['thermalStatusLabel'] as String? ?? 'Unknown',
            totalRamBytes: (raw['totalRamBytes'] as num?)?.toInt() ?? 0,
            availableRamBytes: (raw['availableRamBytes'] as num?)?.toInt() ?? 0,
            lowMemory: raw['lowMemory'] == true,
            internalFreeBytes: (raw['internalFreeBytes'] as num?)?.toInt() ?? 0,
            internalTotalBytes: (raw['internalTotalBytes'] as num?)?.toInt() ?? 0,
            whisperModelsBytes: (raw['whisperModelsBytes'] as num?)?.toInt() ?? 0,
            translationPacksBytes: (raw['translationPacksBytes'] as num?)?.toInt() ?? 0,
            cacheBytes: (raw['cacheBytes'] as num?)?.toInt() ?? 0,
            appDataBytes: (raw['appDataBytes'] as num?)?.toInt() ?? 0,
            hasNeonAcceleration: hasNeon,
            hasFp16Acceleration: hasFp16,
            nnapiAvailable: nnapi,
            vulkanHardwareLevel: vulkan,
            cppEngineLoaded: cppLoaded,
            rustOrchestratorLoaded: rustLoaded,
            nativeBackendSummary: backendDesc,
            appMemoryMb: (raw['appMemoryMb'] as num?)?.toDouble(),
            cpuUsagePercent: (raw['cpuUsagePercent'] as num?)?.toDouble(),
          );
        }
      } catch (_) {
        // Fall through to generic host info if channel unavailable in tests
      }
    }

    String model = 'Host Workstation';
    String manufacturer = Platform.operatingSystem;
    String osVersion = Platform.operatingSystemVersion;
    int batteryLevel = -1;
    BatteryState batteryState = BatteryState.unknown;

    try {
      batteryLevel = await _battery.batteryLevel;
      batteryState = await _battery.batteryState;
    } catch (_) {}

    try {
      if (Platform.isWindows) {
        final winInfo = await _deviceInfoPlugin.windowsInfo;
        model = winInfo.computerName;
        manufacturer = 'Windows';
        osVersion = 'Windows build ${winInfo.buildNumber}';
      } else if (Platform.isLinux) {
        final linuxInfo = await _deviceInfoPlugin.linuxInfo;
        model = linuxInfo.name;
        manufacturer = 'Linux';
      } else if (Platform.isMacOS) {
        final macInfo = await _deviceInfoPlugin.macOsInfo;
        model = macInfo.model;
        manufacturer = 'Apple';
      }
    } catch (_) {}

    return DeviceDiagnostics(
      deviceModel: model,
      manufacturer: manufacturer,
      osVersion: osVersion,
      sdkInt: 0,
      cpuArchitecture: Platform.isAndroid ? 'arm64-v8a' : 'x86_64',
      supportedAbis: const [],
      cpuCoreCount: Platform.numberOfProcessors,
      batteryLevel: batteryLevel,
      batteryState: batteryState,
      batteryTempC: null,
      thermalStatusCode: -1,
      thermalStatusLabel: 'Unavailable on desktop host',
      totalRamBytes: 0,
      availableRamBytes: 0,
      lowMemory: false,
      internalFreeBytes: 0,
      internalTotalBytes: 0,
      whisperModelsBytes: 0,
      translationPacksBytes: 0,
      cacheBytes: 0,
      appDataBytes: 0,
      hasNeonAcceleration: Platform.isAndroid || Platform.isIOS,
      hasFp16Acceleration: false,
      nnapiAvailable: false,
      vulkanHardwareLevel: -1,
      cppEngineLoaded: cppLoaded,
      rustOrchestratorLoaded: rustLoaded,
      nativeBackendSummary: 'CPU Host Fallback',
    );
  }
}
