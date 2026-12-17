import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:math';
import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:onnxruntime/onnxruntime.dart';
// ignore: implementation_imports
import 'package:onnxruntime/src/bindings/onnxruntime_bindings_generated.dart' as ort_bg;
import '../bindings/native_engine_ffi.dart';
import '../../domain/services/translation_cache_glossary.dart';
import 'unigram_tokenizer.dart';

class TranslationException implements Exception {
  final String message;
  final String sourceLang;
  final String targetLang;
  final int? cueIndex;

  TranslationException({
    required this.message,
    required this.sourceLang,
    required this.targetLang,
    this.cueIndex,
  });

  @override
  String toString() {
    final cueStr = cueIndex != null ? ' (cue #$cueIndex)' : '';
    return 'TranslationException[$sourceLang->$targetLang]$cueStr: $message';
  }
}

class _DialogueSegment {
  final String text;
  final bool isSourceScript;
  const _DialogueSegment(this.text, this.isSourceScript);
}

class OnnxTranslationEngine {
  static final OnnxTranslationEngine _instance = OnnxTranslationEngine._internal();
  factory OnnxTranslationEngine() => _instance;
  OnnxTranslationEngine._internal();

  static const Map<String, String> nllbLangCodes = {
    'en': 'eng_Latn',
    'ta': 'tam_Taml',
    'hi': 'hin_Deva',
    'te': 'tel_Telu',
    'ml': 'mal_Mlym',
    'kn': 'kan_Knda',
    'bn': 'ben_Beng',
    'mr': 'mar_Deva',
    'gu': 'guj_Gujr',
    'pa': 'pan_Guru',
    'ur': 'urd_Arab',
    'fr': 'fra_Latn',
    'de': 'deu_Latn',
    'es': 'spa_Latn',
    'pt': 'por_Latn',
    'it': 'ita_Latn',
    'ru': 'rus_Cyrl',
    'ar': 'arb_Arab',
    'tr': 'tur_Latn',
    'ja': 'jpn_Jpan',
    'ko': 'kor_Hang',
    'zh': 'zho_Hans',
    'id': 'ind_Latn',
    'vi': 'vie_Latn',
    'th': 'tha_Thai',
  };

  static final RegExp _annotationPattern = RegExp(
    r'(\([^)\n]{1,40}\)|\[[^\]\n]{1,40}\]|♪[^♪\n]*♪|♪)',
  );

  bool _ortInitialized = false;
  String? _loadedPackPath;
  OrtSession? _encoderSession;
  OrtSession? _decoderSession;
  UnigramTokenizer? _tokenizer;
  OrtSessionOptions? _sessionOptions;
  String _activeExecutionProvider = 'CPUExecutionProvider';

  String get activeExecutionProvider => _activeExecutionProvider;

  void _ensureOrt() {
    if (!_ortInitialized) {
      try {
        OrtEnv.instance.init();
        _ortInitialized = true;
      } catch (e) {
        debugPrint('[OnnxTranslationEngine] OrtEnv init warning: $e');
      }
    }
  }

  Future<void> loadPack(String packDir, {int intraOpThreads = 2}) async {
    if (_loadedPackPath == packDir && _encoderSession != null && _decoderSession != null && _tokenizer != null) {
      return;
    }

    _ensureOrt();
    _releaseSessions();

    final encoderFile = File('$packDir/encoder_model_quantized.onnx');
    final decoderFile = File('$packDir/decoder_model_quantized.onnx');
    final tokenizerFile = File('$packDir/tokenizer.json');

    if (!await encoderFile.exists() || !await decoderFile.exists()) {
      throw FileSystemException(
        'Neural model files not found in $packDir. Ensure the language pack is fully downloaded.',
        encoderFile.path,
      );
    }

    _sessionOptions = OrtSessionOptions()
      ..setInterOpNumThreads(1)
      ..setIntraOpNumThreads(intraOpThreads.clamp(1, 4))
      ..setSessionGraphOptimizationLevel(GraphOptimizationLevel.ortEnableAll);

    // Probe XNNPACK safely on ARM/x86; fall back cleanly to default CPU provider
    _activeExecutionProvider = 'CPUExecutionProvider';
    try {
      if (_sessionOptions!.appendXnnpackProvider()) {
        _activeExecutionProvider = 'XnnpackExecutionProvider';
      }
    } catch (_) {
      _activeExecutionProvider = 'CPUExecutionProvider';
    }

    try {
      _encoderSession = OrtSession.fromFile(encoderFile, _sessionOptions!);
      _decoderSession = OrtSession.fromFile(decoderFile, _sessionOptions!);
    } catch (_) {
      // Fallback to pure CPU options if XNNPACK fails on quantized ops
      _sessionOptions?.release();
      _sessionOptions = OrtSessionOptions()
        ..setInterOpNumThreads(1)
        ..setIntraOpNumThreads(intraOpThreads.clamp(1, 4))
        ..setSessionGraphOptimizationLevel(GraphOptimizationLevel.ortEnableAll);
      _activeExecutionProvider = 'CPUExecutionProvider';
      _encoderSession = OrtSession.fromFile(encoderFile, _sessionOptions!);
      _decoderSession = OrtSession.fromFile(decoderFile, _sessionOptions!);
    }

    _tokenizer = await UnigramTokenizer.fromFile(tokenizerFile.path);
    if (_tokenizer!.loadError != null) {
      throw TranslationException(
        message: 'Tokenizer error: ${_tokenizer!.loadError}',
        sourceLang: 'init',
        targetLang: 'init',
      );
    }
    _loadedPackPath = packDir;
  }

  /// Validates that encoder, decoder, and tokenizer files exist and are loadable.
  static Future<({bool ok, String? error})> validatePackFiles(String packDir) async {
    final enc = File('$packDir/encoder_model_quantized.onnx');
    final dec = File('$packDir/decoder_model_quantized.onnx');
    final tok = File('$packDir/tokenizer.json');
    if (!await enc.exists() || await enc.length() < 100000) {
      return (ok: false, error: 'Missing or truncated encoder ONNX model.');
    }
    if (!await dec.exists() || await dec.length() < 100000) {
      return (ok: false, error: 'Missing or truncated decoder ONNX model.');
    }
    if (!await tok.exists() || await tok.length() < 512) {
      return (ok: false, error: 'Missing or truncated tokenizer.json.');
    }
    final tokenizer = await UnigramTokenizer.fromFile(tok.path);
    if (tokenizer.loadError != null || tokenizer.vocab.isEmpty) {
      return (ok: false, error: tokenizer.loadError ?? 'Empty tokenizer vocabulary.');
    }
    return (ok: true, error: null);
  }

  void _releaseSessions() {
    try {
      _encoderSession?.release();
      _encoderSession = null;
      _decoderSession?.release();
      _decoderSession = null;
      _sessionOptions?.release();
      _sessionOptions = null;
      _tokenizer = null;
      _loadedPackPath = null;
    } catch (e) {
      debugPrint('[OnnxTranslationEngine] Release sessions error: $e');
    }
  }

  Future<String> translateText({
    required String text,
    required String sourceLang,
    required String targetLang,
    String? packLocalPath,
    int? cueIndex,
    int threads = 2,
    String? previousContext,
  }) async {
    final clean = text.trim();
    if (clean.isEmpty) return clean;

    final src = sourceLang == 'auto' ? 'en' : sourceLang.toLowerCase();
    final tgt = targetLang.toLowerCase();
    if (src == tgt) return clean;

    if (packLocalPath == null || !Directory(packLocalPath).existsSync()) {
      throw TranslationException(
        message: 'Neural language pack is not installed locally. Download it from Language Packs.',
        sourceLang: src,
        targetLang: tgt,
        cueIndex: cueIndex,
      );
    }

    await loadPack(packLocalPath, intraOpThreads: threads);

    if (_encoderSession == null || _decoderSession == null || _tokenizer == null) {
      throw TranslationException(
        message: 'Failed to initialize ONNX runtime sessions for pack: $packLocalPath',
        sourceLang: src,
        targetLang: tgt,
        cueIndex: cueIndex,
      );
    }

    final isNllb = packLocalPath.toLowerCase().contains('nllb');

    // Preserve subtitle annotations like (laughing), [music], ♪ without crashing ONNX
    final annotationPlaceholders = <String, String>{};
    int annIdx = 0;
    final strippedText = clean.replaceAllMapped(_annotationPattern, (m) {
      final token = '__ANN_${annIdx++}__';
      annotationPlaceholders[token] = m.group(0)!;
      return '';
    }).replaceAll(RegExp(r'\s+'), ' ').trim();

    if (strippedText.isEmpty) {
      // Cue is purely non-dialogue annotation (e.g. "(music)" or "[applause]")
      return clean;
    }

    final segments = _segmentMixedDialogue(strippedText, src, tgt);
    String translatedDialogue;
    if (segments.length == 1 && segments[0].isSourceScript) {
      String? contextualResult;
      final prev = previousContext?.trim() ?? '';
      final wordCount = strippedText.split(RegExp(r'\s+')).length;
      if (prev.isNotEmpty && wordCount <= 6) {
        try {
          final combined = _runSeq2Seq(
            text: '$prev\n$strippedText',
            sourceLang: src,
            targetLang: tgt,
            isNllb: isNllb,
            cueIndex: cueIndex,
          );
          final lines = combined
              .split('\n')
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .toList();
          if (lines.length == 2 && lines.last.isNotEmpty) {
            contextualResult = lines.last;
          }
        } catch (_) {}
      }

      translatedDialogue = contextualResult ??
          _runSeq2Seq(
            text: strippedText,
            sourceLang: src,
            targetLang: tgt,
            isNllb: isNllb,
            cueIndex: cueIndex,
          );
    } else {
      final List<String> translatedParts = [];
      for (final seg in segments) {
        if (seg.isSourceScript) {
          final segText = seg.text.trim();
          if (segText.isEmpty) continue;
          final trans = _runSeq2Seq(
            text: segText,
            sourceLang: src,
            targetLang: tgt,
            isNllb: isNllb,
            cueIndex: cueIndex,
          );
          translatedParts.add(trans);
        } else {
          translatedParts.add(seg.text);
        }
      }
      translatedDialogue = _stitchSegments(translatedParts);
    }

    if (translatedDialogue.isEmpty) {
      throw TranslationException(
        message: 'Neural model produced empty translation for dialogue: "$text"',
        sourceLang: src,
        targetLang: tgt,
        cueIndex: cueIndex,
      );
    }

    if (annotationPlaceholders.isNotEmpty) {
      final trailing = annotationPlaceholders.values.join(' ');
      return '$translatedDialogue $trailing'.trim();
    }

    return translatedDialogue;
  }

  List<_DialogueSegment> _segmentMixedDialogue(String text, String sourceLang, String targetLang) {
    RegExp? sourcePattern;
    if (sourceLang == 'ja') {
      sourcePattern = RegExp(r'([\u3040-\u309f\u30a0-\u30ff\u4e00-\u9faf\u3000-\u303f]+)');
    } else if (sourceLang == 'ko') {
      sourcePattern = RegExp(r'([\uac00-\ud7af\u1100-\u11ff]+)');
    } else if (sourceLang == 'zh') {
      sourcePattern = RegExp(r'([\u4e00-\u9fff]+)');
    } else if (sourceLang == 'hi') {
      sourcePattern = RegExp(r'([\u0900-\u097f]+)');
    } else if (sourceLang == 'ta') {
      sourcePattern = RegExp(r'([\u0b80-\u0bff]+)');
    }

    if (sourcePattern == null) {
      return [_DialogueSegment(text, true)];
    }
    if (!sourcePattern.hasMatch(text)) {
      return [_DialogueSegment(text, false)];
    }
    if (targetLang == 'en' && !RegExp(r'[a-zA-Z]').hasMatch(text)) {
      return [_DialogueSegment(text, true)];
    }

    final matches = sourcePattern.allMatches(text).toList();
    if (matches.isEmpty) return [_DialogueSegment(text, true)];

    final segments = <_DialogueSegment>[];
    int lastEnd = 0;

    for (final match in matches) {
      if (match.start > lastEnd) {
        final nonSrc = text.substring(lastEnd, match.start);
        if (nonSrc.trim().isNotEmpty) {
          segments.add(_DialogueSegment(nonSrc, false));
        }
      }
      final src = text.substring(match.start, match.end);
      if (src.trim().isNotEmpty) {
        segments.add(_DialogueSegment(src, true));
      }
      lastEnd = match.end;
    }

    if (lastEnd < text.length) {
      final trailing = text.substring(lastEnd);
      if (trailing.trim().isNotEmpty) {
        segments.add(_DialogueSegment(trailing, false));
      }
    }

    return segments;
  }

  String _stitchSegments(List<String> parts) {
    final buffer = StringBuffer();
    for (int i = 0; i < parts.length; i++) {
      final part = parts[i].trim();
      if (part.isEmpty) continue;
      if (buffer.isNotEmpty) {
        final lastChar = buffer.toString()[buffer.length - 1];
        if (lastChar != ' ' && !RegExp(r'[,.:;?!]').hasMatch(part[0])) {
          buffer.write(' ');
        }
      }
      buffer.write(part);
    }
    return buffer
        .toString()
        .replaceAll(RegExp(r'\s+([,.:;?!])'), r'$1')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Zero-copy argmax over the last timestep of the ONNX decoder logits tensor.
  int _fastArgmaxLogits(OrtValueTensor tensor, int padId, int unkId) {
    try {
      final api = OrtEnv.instance.ortApiPtr.ref;
      final infoPtrPtr = calloc<ffi.Pointer<ort_bg.OrtTensorTypeAndShapeInfo>>();
      final dimsCountPtr = calloc<ffi.Size>();
      final dataPtrPtr = calloc<ffi.Pointer<ffi.Float>>();

      try {
        final s1 = api.GetTensorTypeAndShape.asFunction<
            ort_bg.OrtStatusPtr Function(
              ffi.Pointer<ort_bg.OrtValue>,
              ffi.Pointer<ffi.Pointer<ort_bg.OrtTensorTypeAndShapeInfo>>,
            )>()(
          tensor.ptr,
          infoPtrPtr,
        );
        if (s1 != ffi.nullptr) {
          api.ReleaseStatus.asFunction<void Function(ort_bg.OrtStatusPtr)>()(s1);
          return _fallbackArgmax(tensor, padId, unkId);
        }

        final infoPtr = infoPtrPtr.value;
        final sDimCnt = api.GetDimensionsCount.asFunction<
            ort_bg.OrtStatusPtr Function(
              ffi.Pointer<ort_bg.OrtTensorTypeAndShapeInfo>,
              ffi.Pointer<ffi.Size>,
            )>()(
          infoPtr,
          dimsCountPtr,
        );
        if (sDimCnt != ffi.nullptr) {
          api.ReleaseStatus.asFunction<void Function(ort_bg.OrtStatusPtr)>()(sDimCnt);
          api.ReleaseTensorTypeAndShapeInfo.asFunction<void Function(ffi.Pointer<ort_bg.OrtTensorTypeAndShapeInfo>)>()(infoPtr);
          return _fallbackArgmax(tensor, padId, unkId);
        }

        final dimsCount = dimsCountPtr.value;
        final dimsPtr = calloc<ffi.Int64>(dimsCount);
        final sDims = api.GetDimensions.asFunction<
            ort_bg.OrtStatusPtr Function(
              ffi.Pointer<ort_bg.OrtTensorTypeAndShapeInfo>,
              ffi.Pointer<ffi.Int64>,
              int,
            )>()(
          infoPtr,
          dimsPtr,
          dimsCount,
        );
        api.ReleaseTensorTypeAndShapeInfo.asFunction<void Function(ffi.Pointer<ort_bg.OrtTensorTypeAndShapeInfo>)>()(infoPtr);
        if (sDims != ffi.nullptr) {
          api.ReleaseStatus.asFunction<void Function(ort_bg.OrtStatusPtr)>()(sDims);
          calloc.free(dimsPtr);
          return _fallbackArgmax(tensor, padId, unkId);
        }

        final seqLen = dimsCount >= 2 ? dimsPtr[dimsCount - 2] : 1;
        final vocabSize = dimsCount >= 1 ? dimsPtr[dimsCount - 1] : 0;
        calloc.free(dimsPtr);

        if (seqLen <= 0 || vocabSize <= 0) {
          return _fallbackArgmax(tensor, padId, unkId);
        }

        final s2 = api.GetTensorMutableData.asFunction<
            ort_bg.OrtStatusPtr Function(
              ffi.Pointer<ort_bg.OrtValue>,
              ffi.Pointer<ffi.Pointer<ffi.Void>>,
            )>()(
          tensor.ptr,
          dataPtrPtr.cast(),
        );
        if (s2 != ffi.nullptr) {
          api.ReleaseStatus.asFunction<void Function(ort_bg.OrtStatusPtr)>()(s2);
          return _fallbackArgmax(tensor, padId, unkId);
        }

        return NativeEngineFfi().argmaxLastLogits(
          dataPtrPtr.value,
          seqLen,
          vocabSize,
          padId,
          unkId,
        );
      } finally {
        calloc.free(infoPtrPtr);
        calloc.free(dimsCountPtr);
        calloc.free(dataPtrPtr);
      }
    } catch (_) {
      return _fallbackArgmax(tensor, padId, unkId);
    }
  }

  int _fallbackArgmax(OrtValueTensor tensor, int padId, int unkId) {
    final logitsVal = tensor.value;
    int bestId = _tokenizer!.eosTokenId;
    if (logitsVal is List && logitsVal.isNotEmpty) {
      final batch0 = logitsVal[0];
      if (batch0 is List && batch0.isNotEmpty) {
        final lastStep = batch0.last;
        if (lastStep is List) {
          double maxLogit = -double.infinity;
          for (int v = 0; v < lastStep.length; v++) {
            if (v == padId || v == unkId) continue;
            final logit = (lastStep[v] as num).toDouble();
            if (logit > maxLogit) {
              maxLogit = logit;
              bestId = v;
            }
          }
        }
      }
    }
    return bestId;
  }

  String _runSeq2Seq({
    required String text,
    required String sourceLang,
    required String targetLang,
    required bool isNllb,
    int? cueIndex,
  }) {
    final tokenizer = _tokenizer!;
    List<int> inputTokens = tokenizer.encode(text);

    // NLLB-200 expects source language code token prepended if present in vocab
    if (isNllb) {
      final srcCode = nllbLangCodes[sourceLang];
      final srcId = srcCode != null ? tokenizer.vocab[srcCode] : null;
      if (srcId != null && (inputTokens.isEmpty || inputTokens.first != srcId)) {
        inputTokens = [srcId, ...inputTokens];
      }
    }

    if (inputTokens.isEmpty) {
      throw TranslationException(
        message: 'Tokenizer failed to produce valid input tokens for text: "$text"',
        sourceLang: sourceLang,
        targetLang: targetLang,
        cueIndex: cueIndex,
      );
    }

    final runOptions = OrtRunOptions();
    OrtValueTensor? encInput;
    OrtValueTensor? encMask;
    List<OrtValue?>? encOutputs;

    try {
      final seqLen = inputTokens.length;
      final encShape = [1, seqLen];
      encInput = OrtValueTensor.createTensorWithDataList(inputTokens, encShape);
      encMask = OrtValueTensor.createTensorWithDataList(List.filled(seqLen, 1), encShape);

      encOutputs = _encoderSession!.run(runOptions, {
        'input_ids': encInput,
        'attention_mask': encMask,
      });
      if (encOutputs.isEmpty || encOutputs[0] == null) {
        throw TranslationException(
          message: 'Encoder produced no output tensor.',
          sourceLang: sourceLang,
          targetLang: targetLang,
          cueIndex: cueIndex,
        );
      }
      final encoderHiddenStates = encOutputs[0]!;

      final generatedIds = <int>[
        isNllb ? tokenizer.eosTokenId : tokenizer.padTokenId,
      ];
      if (isNllb) {
        final tgtCode = nllbLangCodes[targetLang] ?? 'eng_Latn';
        final tgtId = tokenizer.vocab[tgtCode];
        if (tgtId != null) {
          generatedIds.add(tgtId);
        }
      }

      final maxLen = min(seqLen * 3 + 24, 140);
      final inputNames = _decoderSession!.inputNames;
      final decoderUsesCacheFlag = inputNames.contains('use_cache_branch');
      final pastInputNames =
          inputNames.where((n) => n.startsWith('past_key_values.')).toList();

      for (int step = 0; step < maxLen; step++) {
        final decInput = OrtValueTensor.createTensorWithDataList(generatedIds, [1, generatedIds.length]);
        final decInputs = <String, OrtValue>{
          'input_ids': decInput,
          'encoder_hidden_states': encoderHiddenStates,
          'encoder_attention_mask': encMask,
        };

        OrtValueTensor? cacheFlagTensor;
        if (decoderUsesCacheFlag) {
          cacheFlagTensor = OrtValueTensor.createTensorWithDataList([false], [1]);
          decInputs['use_cache_branch'] = cacheFlagTensor;
        }
        final List<OrtValueTensor> pastTensors = [];
        for (final pName in pastInputNames) {
          final emptyPast = OrtValueTensor.createTensorWithDataList(
            Float32List(0),
            [1, 16, 0, 64],
          );
          pastTensors.add(emptyPast);
          decInputs[pName] = emptyPast;
        }

        final decOutputs = _decoderSession!.run(runOptions, decInputs);
        decInput.release();
        cacheFlagTensor?.release();
        for (final pt in pastTensors) {
          pt.release();
        }

        if (decOutputs.isEmpty || decOutputs[0] == null) break;

        final logitsTensor = decOutputs[0]! as OrtValueTensor;
        final bestId = _fastArgmaxLogits(logitsTensor, tokenizer.padTokenId, tokenizer.unkTokenId);
        for (final o in decOutputs) {
          o?.release();
        }

        if (bestId < 0 || bestId == tokenizer.eosTokenId) {
          break;
        }
        final contentIds = generatedIds.length > (isNllb ? 2 : 1)
            ? generatedIds.sublist(isNllb ? 2 : 1)
            : const <int>[];
        if (TranslationCacheGlossary.wouldRepeatNgram(
          contentIds,
          bestId,
          ngramSize: 4,
        )) {
          break;
        }
        generatedIds.add(bestId);
      }

      final skipPrefix = isNllb && generatedIds.length > 2 ? 2 : 1;
      final resultTokens = generatedIds.skip(skipPrefix).toList();
      String translated = tokenizer.decode(resultTokens);

      if (translated.isEmpty) {
        throw TranslationException(
          message: 'Neural model produced empty translation for dialogue: "$text"',
          sourceLang: sourceLang,
          targetLang: targetLang,
          cueIndex: cueIndex,
        );
      }

      if (translated.endsWith('?') && !text.endsWith('?') && !text.endsWith('？')) {
        translated = translated.substring(0, translated.length - 1).trim();
      }

      if (sourceLang == 'ja' && targetLang == 'en') {
        final hasJapanese = RegExp(r'[\u3040-\u30ff\u4e00-\u9fff]').hasMatch(translated);
        final hasLatin = RegExp(r'[a-zA-Z]').hasMatch(translated);
        if (hasJapanese && !hasLatin) {
          throw TranslationException(
            message: 'Inference failed to translate Japanese dialogue to English: "$translated"',
            sourceLang: sourceLang,
            targetLang: targetLang,
            cueIndex: cueIndex,
          );
        }
      }

      return translated;
    } catch (e) {
      if (e is TranslationException) rethrow;
      throw TranslationException(
        message: 'ONNX inference error on "$text": $e',
        sourceLang: sourceLang,
        targetLang: targetLang,
        cueIndex: cueIndex,
      );
    } finally {
      encInput?.release();
      encMask?.release();
      if (encOutputs != null) {
        for (final o in encOutputs) {
          o?.release();
        }
      }
      runOptions.release();
    }
  }

  void dispose() {
    _releaseSessions();
  }
}
