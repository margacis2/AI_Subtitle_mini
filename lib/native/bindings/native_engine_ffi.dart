import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'package:ffi/ffi.dart';

final class AiSubCapabilitiesStruct extends ffi.Struct {
  @ffi.Int32()
  external int cpuCores;
  @ffi.Int32()
  external int hasNeon;
  @ffi.Int32()
  external int hasFp16;
  @ffi.Int32()
  external int hasVulkan;
  @ffi.Int32()
  external int hasOpencl;

  @ffi.Array<ffi.Char>(32)
  external ffi.Array<ffi.Char> archName;

  @ffi.Array<ffi.Char>(256)
  external ffi.Array<ffi.Char> systemInfo;
}

final class AiSubAudioInfoStruct extends ffi.Struct {
  @ffi.Int32()
  external int valid;
  @ffi.Int32()
  external int sampleRate;
  @ffi.Int32()
  external int channels;
  @ffi.Int32()
  external int bitsPerSample;
  @ffi.Int64()
  external int totalFrames;
  @ffi.Int64()
  external int durationMs;
  @ffi.Float()
  external double peakAmplitude;
  @ffi.Float()
  external double rmsDb;
}

final class AiSubChunkPlanStruct extends ffi.Struct {
  @ffi.Int32()
  external int chunkIndex;
  @ffi.Int32()
  external int startMs;
  @ffi.Int32()
  external int endMs;
  @ffi.Int32()
  external int overlapPrevMs;
  @ffi.Int32()
  external int hasSpeech;
  @ffi.Float()
  external double avgRms;
}

class NativeCapabilities {
  final int cpuCores;
  final bool hasNeon;
  final bool hasFp16;
  final bool hasVulkan;
  final bool hasOpenCl;
  final String archName;
  final String systemInfo;

  const NativeCapabilities({
    required this.cpuCores,
    required this.hasNeon,
    required this.hasFp16,
    required this.hasVulkan,
    required this.hasOpenCl,
    required this.archName,
    required this.systemInfo,
  });
}

class NativeAudioInfo {
  final bool valid;
  final int sampleRate;
  final int channels;
  final int bitsPerSample;
  final int totalFrames;
  final int durationMs;
  final double peakAmplitude;
  final double rmsDb;

  const NativeAudioInfo({
    required this.valid,
    required this.sampleRate,
    required this.channels,
    required this.bitsPerSample,
    required this.totalFrames,
    required this.durationMs,
    required this.peakAmplitude,
    required this.rmsDb,
  });
}

class NativeChunkPlan {
  final int chunkIndex;
  final int startMs;
  final int endMs;
  final int overlapPrevMs;
  final bool hasSpeech;
  final double avgRms;

  const NativeChunkPlan({
    required this.chunkIndex,
    required this.startMs,
    required this.endMs,
    required this.overlapPrevMs,
    required this.hasSpeech,
    required this.avgRms,
  });
}

typedef _ProgressCbNative = ffi.Void Function(ffi.Int32 progressPct, ffi.Pointer<ffi.Void> userData);

typedef _VersionNative = ffi.Pointer<Utf8> Function();
typedef _VersionDart = ffi.Pointer<Utf8> Function();

typedef _ProbeCapsNative = ffi.Int32 Function(ffi.Pointer<AiSubCapabilitiesStruct>);
typedef _ProbeCapsDart = int Function(ffi.Pointer<AiSubCapabilitiesStruct>);

typedef _LoadModelNative = ffi.Int32 Function(ffi.Pointer<Utf8>, ffi.Uint64, ffi.Pointer<ffi.Int64>);
typedef _LoadModelDart = int Function(ffi.Pointer<Utf8>, int, ffi.Pointer<ffi.Int64>);

typedef _UnloadModelNative = ffi.Void Function();
typedef _UnloadModelDart = void Function();

typedef _IsLoadedNative = ffi.Int32 Function(ffi.Pointer<Utf8>);
typedef _IsLoadedDart = int Function(ffi.Pointer<Utf8>);

typedef _InspectWavNative = ffi.Int32 Function(ffi.Pointer<Utf8>, ffi.Pointer<AiSubAudioInfoStruct>);
typedef _InspectWavDart = int Function(ffi.Pointer<Utf8>, ffi.Pointer<AiSubAudioInfoStruct>);

typedef _PlanChunksNative = ffi.Int32 Function(
  ffi.Pointer<Utf8>,
  ffi.Int32,
  ffi.Int32,
  ffi.Float,
  ffi.Pointer<ffi.Pointer<AiSubChunkPlanStruct>>,
  ffi.Pointer<ffi.Int32>,
);
typedef _PlanChunksDart = int Function(
  ffi.Pointer<Utf8>,
  int,
  int,
  double,
  ffi.Pointer<ffi.Pointer<AiSubChunkPlanStruct>>,
  ffi.Pointer<ffi.Int32>,
);

typedef _FreePlanNative = ffi.Void Function(ffi.Pointer<AiSubChunkPlanStruct>);
typedef _FreePlanDart = void Function(ffi.Pointer<AiSubChunkPlanStruct>);

typedef _TranscribeWindowNative = ffi.Int32 Function(
  ffi.Pointer<Utf8>,
  ffi.Pointer<Utf8>,
  ffi.Int32,
  ffi.Int32,
  ffi.Pointer<Utf8>,
  ffi.Int32,
  ffi.Int32,
  ffi.Int32,
  ffi.Pointer<ffi.NativeFunction<_ProgressCbNative>>,
  ffi.Pointer<ffi.Void>,
  ffi.Pointer<ffi.Pointer<Utf8>>,
);
typedef _TranscribeWindowDart = int Function(
  ffi.Pointer<Utf8>,
  ffi.Pointer<Utf8>,
  int,
  int,
  ffi.Pointer<Utf8>,
  int,
  int,
  int,
  ffi.Pointer<ffi.NativeFunction<_ProgressCbNative>>,
  ffi.Pointer<ffi.Void>,
  ffi.Pointer<ffi.Pointer<Utf8>>,
);

typedef _TranscribeWindowExNative = ffi.Int32 Function(
  ffi.Pointer<Utf8>,
  ffi.Pointer<Utf8>,
  ffi.Int32,
  ffi.Int32,
  ffi.Pointer<Utf8>,
  ffi.Int32,
  ffi.Int32,
  ffi.Int32,
  ffi.Int32,
  ffi.Int32,
  ffi.Int32,
  ffi.Pointer<ffi.NativeFunction<_ProgressCbNative>>,
  ffi.Pointer<ffi.Void>,
  ffi.Pointer<ffi.Pointer<Utf8>>,
);
typedef _TranscribeWindowExDart = int Function(
  ffi.Pointer<Utf8>,
  ffi.Pointer<Utf8>,
  int,
  int,
  ffi.Pointer<Utf8>,
  int,
  int,
  int,
  int,
  int,
  int,
  ffi.Pointer<ffi.NativeFunction<_ProgressCbNative>>,
  ffi.Pointer<ffi.Void>,
  ffi.Pointer<ffi.Pointer<Utf8>>,
);

typedef _VoidFnNative = ffi.Void Function();
typedef _VoidFnDart = void Function();

typedef _FreeStringNative = ffi.Void Function(ffi.Pointer<Utf8>);
typedef _FreeStringDart = void Function(ffi.Pointer<Utf8>);

typedef _ArgmaxNative = ffi.Int32 Function(
  ffi.Pointer<ffi.Float>,
  ffi.Int32,
  ffi.Int32,
  ffi.Int32,
  ffi.Int32,
);
typedef _ArgmaxDart = int Function(
  ffi.Pointer<ffi.Float>,
  int,
  int,
  int,
  int,
);

class NativeEngineFfi {
  static final NativeEngineFfi _instance = NativeEngineFfi._internal();
  factory NativeEngineFfi() => _instance;

  ffi.DynamicLibrary? _lib;
  bool _attempted = false;

  NativeEngineFfi._internal();

  bool get isAvailable => _ensureLoaded() != null;

  ffi.DynamicLibrary? _ensureLoaded() {
    if (_attempted) return _lib;
    _attempted = true;
    if (!Platform.isAndroid) return null;
    try {
      _lib = ffi.DynamicLibrary.open('libai_sub_engine.so');
    } catch (_) {
      _lib = null;
    }
    return _lib;
  }

  String _readCharArray(ffi.Array<ffi.Char> arr, int maxLen) {
    final bytes = <int>[];
    for (int i = 0; i < maxLen; i++) {
      final b = arr[i];
      if (b == 0) break;
      bytes.add(b & 0xFF);
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  String? getVersion() {
    final lib = _ensureLoaded();
    if (lib == null) return null;
    final fn = lib.lookupFunction<_VersionNative, _VersionDart>('ai_sub_engine_version');
    return fn().toDartString();
  }

  NativeCapabilities? probeCapabilities() {
    final lib = _ensureLoaded();
    if (lib == null) return null;
    final fn = lib.lookupFunction<_ProbeCapsNative, _ProbeCapsDart>('ai_sub_probe_capabilities');
    final ptr = calloc<AiSubCapabilitiesStruct>();
    try {
      final rc = fn(ptr);
      if (rc != 0) return null;
      final r = ptr.ref;
      return NativeCapabilities(
        cpuCores: r.cpuCores,
        hasNeon: r.hasNeon != 0,
        hasFp16: r.hasFp16 != 0,
        hasVulkan: r.hasVulkan != 0,
        hasOpenCl: r.hasOpencl != 0,
        archName: _readCharArray(r.archName, 32),
        systemInfo: _readCharArray(r.systemInfo, 256),
      );
    } finally {
      calloc.free(ptr);
    }
  }

  ({int status, int loadMs}) loadModel(String modelPath, {int availableRamBytes = 0}) {
    final lib = _ensureLoaded();
    if (lib == null) return (status: -1, loadMs: 0);
    final fn = lib.lookupFunction<_LoadModelNative, _LoadModelDart>('ai_sub_load_model');
    final pathPtr = modelPath.toNativeUtf8();
    final loadMsPtr = calloc<ffi.Int64>();
    try {
      final rc = fn(pathPtr, availableRamBytes, loadMsPtr);
      return (status: rc, loadMs: loadMsPtr.value);
    } finally {
      calloc.free(pathPtr);
      calloc.free(loadMsPtr);
    }
  }

  void unloadModel() {
    final lib = _ensureLoaded();
    if (lib == null) return;
    final fn = lib.lookupFunction<_UnloadModelNative, _UnloadModelDart>('ai_sub_unload_model');
    fn();
  }

  bool isModelLoaded(String modelPath) {
    final lib = _ensureLoaded();
    if (lib == null) return false;
    final fn = lib.lookupFunction<_IsLoadedNative, _IsLoadedDart>('ai_sub_is_model_loaded');
    final pathPtr = modelPath.toNativeUtf8();
    try {
      return fn(pathPtr) != 0;
    } finally {
      calloc.free(pathPtr);
    }
  }

  NativeAudioInfo? inspectWav(String wavPath) {
    final lib = _ensureLoaded();
    if (lib == null) return null;
    final fn = lib.lookupFunction<_InspectWavNative, _InspectWavDart>('ai_sub_wav_inspect');
    final pathPtr = wavPath.toNativeUtf8();
    final infoPtr = calloc<AiSubAudioInfoStruct>();
    try {
      final rc = fn(pathPtr, infoPtr);
      if (rc != 0) return null;
      final r = infoPtr.ref;
      return NativeAudioInfo(
        valid: r.valid != 0,
        sampleRate: r.sampleRate,
        channels: r.channels,
        bitsPerSample: r.bitsPerSample,
        totalFrames: r.totalFrames,
        durationMs: r.durationMs,
        peakAmplitude: r.peakAmplitude,
        rmsDb: r.rmsDb,
      );
    } finally {
      calloc.free(pathPtr);
      calloc.free(infoPtr);
    }
  }

  List<NativeChunkPlan>? planVadChunks(
    String wavPath, {
    int targetChunkMs = 30000,
    int overlapMs = 1500,
    double silenceRmsThreshold = 0.0025,
  }) {
    final lib = _ensureLoaded();
    if (lib == null) return null;
    final planFn = lib.lookupFunction<_PlanChunksNative, _PlanChunksDart>('ai_sub_vad_plan_chunks');
    final freeFn = lib.lookupFunction<_FreePlanNative, _FreePlanDart>('ai_sub_free_chunk_plan');

    final pathPtr = wavPath.toNativeUtf8();
    final outPtrPtr = calloc<ffi.Pointer<AiSubChunkPlanStruct>>();
    final countPtr = calloc<ffi.Int32>();

    try {
      final rc = planFn(pathPtr, targetChunkMs, overlapMs, silenceRmsThreshold, outPtrPtr, countPtr);
      if (rc != 0 || outPtrPtr.value == ffi.nullptr || countPtr.value <= 0) {
        return null;
      }
      final arr = outPtrPtr.value;
      final count = countPtr.value;
      final result = <NativeChunkPlan>[];
      for (int i = 0; i < count; i++) {
        final item = (arr + i).ref;
        result.add(NativeChunkPlan(
          chunkIndex: item.chunkIndex,
          startMs: item.startMs,
          endMs: item.endMs,
          overlapPrevMs: item.overlapPrevMs,
          hasSpeech: item.hasSpeech != 0,
          avgRms: item.avgRms,
        ));
      }
      freeFn(arr);
      return result;
    } finally {
      calloc.free(pathPtr);
      calloc.free(outPtrPtr);
      calloc.free(countPtr);
    }
  }

  Map<String, dynamic> transcribeWindow({
    required String wavPath,
    required String modelPath,
    required int startMs,
    required int endMs,
    required String language,
    required int threads,
    bool translateToEn = false,
    bool normalizeAudio = true,
    bool noiseReduction = false,
    bool wordTimestamps = false,
    bool suppressHallucinations = true,
  }) {
    final lib = _ensureLoaded();
    if (lib == null) {
      throw UnsupportedError('libai_sub_engine.so is unavailable on this platform');
    }

    final freeStr = lib.lookupFunction<_FreeStringNative, _FreeStringDart>('ai_sub_free_string');

    final wavPtr = wavPath.toNativeUtf8();
    final modelPtr = modelPath.toNativeUtf8();
    final langPtr = language.toNativeUtf8();
    final outJsonPtr = calloc<ffi.Pointer<Utf8>>();

    try {
      try {
        final fnEx = lib.lookupFunction<_TranscribeWindowExNative, _TranscribeWindowExDart>(
          'ai_sub_transcribe_window_ex',
        );
        fnEx(
          wavPtr,
          modelPtr,
          startMs,
          endMs,
          langPtr,
          threads,
          translateToEn ? 1 : 0,
          normalizeAudio ? 1 : 0,
          noiseReduction ? 1 : 0,
          wordTimestamps ? 1 : 0,
          suppressHallucinations ? 1 : 0,
          ffi.nullptr,
          ffi.nullptr,
          outJsonPtr,
        );
      } on ArgumentError {
        final fn = lib.lookupFunction<_TranscribeWindowNative, _TranscribeWindowDart>(
          'ai_sub_transcribe_window',
        );
        fn(
          wavPtr,
          modelPtr,
          startMs,
          endMs,
          langPtr,
          threads,
          translateToEn ? 1 : 0,
          normalizeAudio ? 1 : 0,
          ffi.nullptr,
          ffi.nullptr,
          outJsonPtr,
        );
      }
      if (outJsonPtr.value == ffi.nullptr) {
        return {'status': 4, 'error': 'Null native response', 'segments': <dynamic>[]};
      }
      final jsonStr = outJsonPtr.value.toDartString();
      freeStr(outJsonPtr.value);
      return jsonDecode(jsonStr) as Map<String, dynamic>;
    } finally {
      calloc.free(wavPtr);
      calloc.free(modelPtr);
      calloc.free(langPtr);
      calloc.free(outJsonPtr);
    }
  }

  void requestCancel() {
    final lib = _ensureLoaded();
    if (lib == null) return;
    lib.lookupFunction<_VoidFnNative, _VoidFnDart>('ai_sub_request_cancel')();
  }

  void resetCancel() {
    final lib = _ensureLoaded();
    if (lib == null) return;
    lib.lookupFunction<_VoidFnNative, _VoidFnDart>('ai_sub_reset_cancel')();
  }

  int argmaxLastLogits(
    ffi.Pointer<ffi.Float> logitsPtr,
    int seqLen,
    int vocabSize,
    int padId,
    int unkId,
  ) {
    final lib = _ensureLoaded();
    if (lib != null) {
      final fn = lib.lookupFunction<_ArgmaxNative, _ArgmaxDart>('ai_sub_argmax_last_logits');
      return fn(logitsPtr, seqLen, vocabSize, padId, unkId);
    }
    // Pure Dart fallback for desktop unit tests
    final offset = (seqLen - 1) * vocabSize;
    int bestId = -1;
    double maxLogit = -double.infinity;
    for (int v = 0; v < vocabSize; v++) {
      if (v == padId || v == unkId) continue;
      final val = logitsPtr[offset + v];
      if (val > maxLogit) {
        maxLogit = val;
        bestId = v;
      }
    }
    return bestId;
  }
}
