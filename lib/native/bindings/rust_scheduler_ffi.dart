import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';

class RustPolicyRecommendation {
  final int threads;
  final int chunkMs;
  final int maxConcurrency;
  final bool throttled;
  final String reason;

  const RustPolicyRecommendation({
    required this.threads,
    required this.chunkMs,
    required this.maxConcurrency,
    required this.throttled,
    required this.reason,
  });
}

class RustChunkMetrics {
  final double progress;
  final int etaMs;
  final double rtf;
  final int remainingChunks;

  const RustChunkMetrics({
    required this.progress,
    required this.etaMs,
    required this.rtf,
    required this.remainingChunks,
  });
}

typedef _InitNative = ffi.Int32 Function();
typedef _InitDart = int Function();

typedef _EnqueueNative = ffi.Int32 Function(
  ffi.Pointer<Utf8>,
  ffi.Pointer<Utf8>,
  ffi.Int32,
  ffi.Int32,
  ffi.Int32,
  ffi.Int64,
);
typedef _EnqueueDart = int Function(
  ffi.Pointer<Utf8>,
  ffi.Pointer<Utf8>,
  int,
  int,
  int,
  int,
);

typedef _IdStrNative = ffi.Int32 Function(ffi.Pointer<Utf8>);
typedef _IdStrDart = int Function(ffi.Pointer<Utf8>);

typedef _ReorderNative = ffi.Int32 Function(ffi.Pointer<Utf8>, ffi.Int32);
typedef _ReorderDart = int Function(ffi.Pointer<Utf8>, int);

typedef _NextJobNative = ffi.Pointer<Utf8> Function(ffi.Int32);
typedef _NextJobDart = ffi.Pointer<Utf8> Function(int);

typedef _ReportChunkNative = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8>, ffi.Int32, ffi.Int64, ffi.Int64);
typedef _ReportChunkDart = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8>, int, int, int);

typedef _RecommendPolicyNative = ffi.Pointer<Utf8> Function(
  ffi.Int32,
  ffi.Int32,
  ffi.Int32,
  ffi.Int32,
  ffi.Int32,
  ffi.Int32,
);
typedef _RecommendPolicyDart = ffi.Pointer<Utf8> Function(int, int, int, int, int, int);

typedef _VerifySha256Native = ffi.Int32 Function(ffi.Pointer<Utf8>, ffi.Pointer<Utf8>);
typedef _VerifySha256Dart = int Function(ffi.Pointer<Utf8>, ffi.Pointer<Utf8>);

typedef _RetryBackoffNative = ffi.Int64 Function(ffi.Int32);
typedef _RetryBackoffDart = int Function(int);

typedef _CanAllocNative = ffi.Int32 Function(ffi.Int32, ffi.Int32);
typedef _CanAllocDart = int Function(int, int);

typedef _FreeStrNative = ffi.Void Function(ffi.Pointer<Utf8>);
typedef _FreeStrDart = void Function(ffi.Pointer<Utf8>);

class RustSchedulerFfi {
  static final RustSchedulerFfi _instance = RustSchedulerFfi._internal();
  factory RustSchedulerFfi() => _instance;

  ffi.DynamicLibrary? _lib;
  bool _attempted = false;

  RustSchedulerFfi._internal();

  bool get isAvailable => _ensureLoaded() != null;

  ffi.DynamicLibrary? _ensureLoaded() {
    if (_attempted) return _lib;
    _attempted = true;
    if (!Platform.isAndroid) return null;
    try {
      _lib = ffi.DynamicLibrary.open('libai_sub_rust.so');
      _lib!.lookupFunction<_InitNative, _InitDart>('rust_sched_init')();
    } catch (_) {
      _lib = null;
    }
    return _lib;
  }

  void enqueue({
    required String id,
    required String projectId,
    required int priority,
    required int totalChunks,
    required int modelSizeMb,
    required int createdMs,
  }) {
    final lib = _ensureLoaded();
    if (lib == null) return;
    final fn = lib.lookupFunction<_EnqueueNative, _EnqueueDart>('rust_sched_enqueue');
    final idPtr = id.toNativeUtf8();
    final pPtr = projectId.toNativeUtf8();
    try {
      fn(idPtr, pPtr, priority, totalChunks, modelSizeMb, createdMs);
    } finally {
      calloc.free(idPtr);
      calloc.free(pPtr);
    }
  }

  void remove(String id) {
    final lib = _ensureLoaded();
    if (lib == null) return;
    final fn = lib.lookupFunction<_IdStrNative, _IdStrDart>('rust_sched_remove');
    final idPtr = id.toNativeUtf8();
    try {
      fn(idPtr);
    } finally {
      calloc.free(idPtr);
    }
  }

  void reorder(String id, int newPriority) {
    final lib = _ensureLoaded();
    if (lib == null) return;
    final fn = lib.lookupFunction<_ReorderNative, _ReorderDart>('rust_sched_reorder');
    final idPtr = id.toNativeUtf8();
    try {
      fn(idPtr, newPriority);
    } finally {
      calloc.free(idPtr);
    }
  }

  String? nextJob({int maxConcurrency = 1}) {
    final lib = _ensureLoaded();
    if (lib == null) return null;
    final fn = lib.lookupFunction<_NextJobNative, _NextJobDart>('rust_sched_next_job');
    final freeFn = lib.lookupFunction<_FreeStrNative, _FreeStrDart>('rust_sched_free_string');
    final ptr = fn(maxConcurrency);
    if (ptr == ffi.nullptr) return null;
    final id = ptr.toDartString();
    freeFn(ptr);
    return id;
  }

  void markFinished(String id) {
    final lib = _ensureLoaded();
    if (lib == null) return;
    final fn = lib.lookupFunction<_IdStrNative, _IdStrDart>('rust_sched_mark_finished');
    final idPtr = id.toNativeUtf8();
    try {
      fn(idPtr);
    } finally {
      calloc.free(idPtr);
    }
  }

  void pause(String id) {
    final lib = _ensureLoaded();
    if (lib == null) return;
    final fn = lib.lookupFunction<_IdStrNative, _IdStrDart>('rust_sched_pause');
    final idPtr = id.toNativeUtf8();
    try {
      fn(idPtr);
    } finally {
      calloc.free(idPtr);
    }
  }

  void resume(String id) {
    final lib = _ensureLoaded();
    if (lib == null) return;
    final fn = lib.lookupFunction<_IdStrNative, _IdStrDart>('rust_sched_resume');
    final idPtr = id.toNativeUtf8();
    try {
      fn(idPtr);
    } finally {
      calloc.free(idPtr);
    }
  }

  void cancel(String id) {
    final lib = _ensureLoaded();
    if (lib == null) return;
    final fn = lib.lookupFunction<_IdStrNative, _IdStrDart>('rust_sched_cancel');
    final idPtr = id.toNativeUtf8();
    try {
      fn(idPtr);
    } finally {
      calloc.free(idPtr);
    }
  }

  /// 0 = running, 1 = paused, 2 = cancelled, -1 = not tracked
  int getControlState(String id) {
    final lib = _ensureLoaded();
    if (lib == null) return -1;
    final fn = lib.lookupFunction<_IdStrNative, _IdStrDart>('rust_sched_get_control_state');
    final idPtr = id.toNativeUtf8();
    try {
      return fn(idPtr);
    } finally {
      calloc.free(idPtr);
    }
  }

  RustChunkMetrics? reportChunk({
    required String id,
    required int completedChunks,
    required int chunkElapsedMs,
    required int chunkAudioMs,
  }) {
    final lib = _ensureLoaded();
    if (lib == null) return null;
    final fn = lib.lookupFunction<_ReportChunkNative, _ReportChunkDart>('rust_sched_report_chunk');
    final freeFn = lib.lookupFunction<_FreeStrNative, _FreeStrDart>('rust_sched_free_string');
    final idPtr = id.toNativeUtf8();
    try {
      final ptr = fn(idPtr, completedChunks, chunkElapsedMs, chunkAudioMs);
      if (ptr == ffi.nullptr) return null;
      final map = jsonDecode(ptr.toDartString()) as Map<String, dynamic>;
      freeFn(ptr);
      return RustChunkMetrics(
        progress: (map['progress'] as num).toDouble(),
        etaMs: (map['eta_ms'] as num).toInt(),
        rtf: (map['rtf'] as num).toDouble(),
        remainingChunks: (map['remaining_chunks'] as num).toInt(),
      );
    } finally {
      calloc.free(idPtr);
    }
  }

  RustPolicyRecommendation recommendPolicy({
    required int profileCode,
    required int thermalStatus,
    required int batteryPct,
    required bool isCharging,
    required int availableRamMb,
    required int cpuCores,
  }) {
    final lib = _ensureLoaded();
    if (lib != null) {
      final fn = lib.lookupFunction<_RecommendPolicyNative, _RecommendPolicyDart>('rust_sched_recommend_policy');
      final freeFn = lib.lookupFunction<_FreeStrNative, _FreeStrDart>('rust_sched_free_string');
      final ptr = fn(profileCode, thermalStatus, batteryPct, isCharging ? 1 : 0, availableRamMb, cpuCores);
      if (ptr != ffi.nullptr) {
        final map = jsonDecode(ptr.toDartString()) as Map<String, dynamic>;
        freeFn(ptr);
        return RustPolicyRecommendation(
          threads: (map['threads'] as num).toInt(),
          chunkMs: (map['chunk_ms'] as num).toInt(),
          maxConcurrency: (map['max_concurrency'] as num).toInt(),
          throttled: map['throttled'] == true,
          reason: map['reason'] as String? ?? '',
        );
      }
    }

    // Host/test fallback matching Rust policy rules
    final cores = cpuCores.clamp(1, 16);
    if (thermalStatus >= 3 || (!isCharging && batteryPct >= 0 && batteryPct <= 20)) {
      return RustPolicyRecommendation(
        threads: cores.clamp(1, 2),
        chunkMs: 20000,
        maxConcurrency: 1,
        throttled: true,
        reason: 'Thermal or battery saver throttling active',
      );
    }
    if (profileCode == 1) {
      return RustPolicyRecommendation(
        threads: (cores ~/ 4).clamp(2, 3),
        chunkMs: 20000,
        maxConcurrency: 1,
        throttled: false,
        reason: 'Battery Saver profile',
      );
    }
    if (profileCode == 3) {
      return RustPolicyRecommendation(
        threads: ((cores * 3) ~/ 4).clamp(4, 6),
        chunkMs: 30000,
        maxConcurrency: availableRamMb >= 6144 ? 2 : 1,
        throttled: false,
        reason: 'Performance profile',
      );
    }
    return RustPolicyRecommendation(
      threads: (cores ~/ 2).clamp(2, 4),
      chunkMs: 30000,
      maxConcurrency: 1,
      throttled: false,
      reason: 'Balanced profile',
    );
  }

  int retryBackoffMs(int retryCount) {
    final lib = _ensureLoaded();
    if (lib != null) {
      final fn = lib.lookupFunction<_RetryBackoffNative, _RetryBackoffDart>('rust_sched_retry_backoff_ms');
      return fn(retryCount);
    }
    final shift = retryCount.clamp(0, 6);
    return (1000 * (1 << shift)).clamp(1000, 30000);
  }

  int recordRetry(String id) {
    final lib = _ensureLoaded();
    if (lib == null) return 1;
    final fn = lib.lookupFunction<_IdStrNative, _IdStrDart>('rust_sched_record_retry');
    final idPtr = id.toNativeUtf8();
    try {
      return fn(idPtr);
    } finally {
      calloc.free(idPtr);
    }
  }

  bool canAllocateModel({
    required int modelSizeMb,
    required int availableRamMb,
  }) {
    final lib = _ensureLoaded();
    if (lib != null) {
      final fn = lib.lookupFunction<_CanAllocNative, _CanAllocDart>('rust_sched_can_allocate_model');
      return fn(modelSizeMb, availableRamMb) == 1;
    }
    if (availableRamMb <= 0 || modelSizeMb <= 0) return true;
    return ((modelSizeMb * 135) ~/ 100 + 128) <= availableRamMb;
  }

  Future<bool> verifyFileSha256(String filePath, String expectedHex) async {
    final lib = _ensureLoaded();
    if (lib != null) {
      final fn = lib.lookupFunction<_VerifySha256Native, _VerifySha256Dart>('rust_sched_verify_sha256');
      final pPtr = filePath.toNativeUtf8();
      final ePtr = expectedHex.toNativeUtf8();
      try {
        return fn(pPtr, ePtr) == 0;
      } finally {
        calloc.free(pPtr);
        calloc.free(ePtr);
      }
    }
    final file = File(filePath);
    if (!await file.exists()) return false;
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString().toLowerCase() == expectedHex.trim().toLowerCase();
  }
}
