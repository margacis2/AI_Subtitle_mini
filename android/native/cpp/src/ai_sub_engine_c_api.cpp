#include "ai_sub_engine.h"
#include "../audio/audio_processor.hpp"
#include "../inference/whisper_engine_native.hpp"
#include "whisper.h"

#include <cstdlib>
#include <cstring>
#include <limits>
#include <sstream>
#include <string>
#include <thread>
#include <vector>

namespace {

void appendJsonEscaped(std::ostringstream& out, const std::string& str) {
  out << '"';
  for (unsigned char c : str) {
    switch (c) {
      case '"':  out << "\\\""; break;
      case '\\': out << "\\\\"; break;
      case '\b': out << "\\b"; break;
      case '\f': out << "\\f"; break;
      case '\n': out << "\\n"; break;
      case '\r': out << "\\r"; break;
      case '\t': out << "\\t"; break;
      default:
        if (c < 0x20) {
          char buf[8];
          snprintf(buf, sizeof(buf), "\\u%04x", c);
          out << buf;
        } else {
          out << static_cast<char>(c);
        }
    }
  }
  out << '"';
}

char* allocCString(const std::string& s) {
  char* mem = static_cast<char*>(std::malloc(s.size() + 1));
  if (!mem) return nullptr;
  std::memcpy(mem, s.c_str(), s.size() + 1);
  return mem;
}

} // namespace

extern "C" {

AI_SUB_EXPORT const char* ai_sub_engine_version(void) {
  return "ai_sub_engine/2.0.4 (whisper.cpp + VAD + word-ts + anti-hallucination)";
}

AI_SUB_EXPORT int32_t ai_sub_probe_capabilities(AiSubCapabilities* out_caps) {
  if (!out_caps) return 1;
  std::memset(out_caps, 0, sizeof(AiSubCapabilities));

  out_caps->cpu_cores = static_cast<int32_t>(std::thread::hardware_concurrency());
#if defined(__aarch64__) || defined(_M_ARM64)
  std::snprintf(out_caps->arch_name, sizeof(out_caps->arch_name), "arm64-v8a");
  out_caps->has_neon = 1;
#if defined(__ARM_FEATURE_FP16_VECTOR_ARITHMETIC)
  out_caps->has_fp16 = 1;
#else
  out_caps->has_fp16 = 0;
#endif
#elif defined(__arm__)
  std::snprintf(out_caps->arch_name, sizeof(out_caps->arch_name), "armeabi-v7a");
#if defined(__ARM_NEON)
  out_caps->has_neon = 1;
#endif
#elif defined(__x86_64__)
  std::snprintf(out_caps->arch_name, sizeof(out_caps->arch_name), "x86_64");
#else
  std::snprintf(out_caps->arch_name, sizeof(out_caps->arch_name), "unknown");
#endif

  // Honest reporting: Vulkan/OpenCL whisper backends are not linked into this APK build
  out_caps->has_vulkan = 0;
  out_caps->has_opencl = 0;

  const char* sysInfo = whisper_print_system_info();
  if (sysInfo) {
    std::snprintf(out_caps->system_info, sizeof(out_caps->system_info), "%s", sysInfo);
  }
  return 0;
}

AI_SUB_EXPORT int32_t ai_sub_load_model(
    const char* model_path,
    uint64_t available_ram_bytes,
    int64_t* out_load_ms) {
  if (!model_path) return 1;
  return aisub::WhisperEngineNative::instance().loadModel(model_path, available_ram_bytes, out_load_ms);
}

AI_SUB_EXPORT void ai_sub_unload_model(void) {
  aisub::WhisperEngineNative::instance().unloadModel();
}

AI_SUB_EXPORT int32_t ai_sub_is_model_loaded(const char* model_path) {
  if (!model_path) return 0;
  return aisub::WhisperEngineNative::instance().isModelLoaded(model_path) ? 1 : 0;
}

AI_SUB_EXPORT int32_t ai_sub_wav_inspect(const char* wav_path, AiSubAudioInfo* out_info) {
  if (!wav_path || !out_info) return 1;
  return aisub::AudioProcessor::inspectWav(wav_path, out_info);
}

AI_SUB_EXPORT int32_t ai_sub_vad_plan_chunks(
    const char* wav_path,
    int32_t target_chunk_ms,
    int32_t overlap_ms,
    float silence_rms_threshold,
    AiSubChunkPlan** out_chunks,
    int32_t* out_count) {
  if (!wav_path || !out_chunks || !out_count) return 1;
  *out_chunks = nullptr;
  *out_count = 0;

  std::vector<AiSubChunkPlan> plans;
  const int32_t rc = aisub::AudioProcessor::planVadChunks(
      wav_path, target_chunk_ms, overlap_ms, silence_rms_threshold, plans);
  if (rc != 0 || plans.empty()) {
    return rc == 0 ? 1 : rc;
  }

  AiSubChunkPlan* arr = static_cast<AiSubChunkPlan*>(
      std::malloc(plans.size() * sizeof(AiSubChunkPlan)));
  if (!arr) return 2;

  std::memcpy(arr, plans.data(), plans.size() * sizeof(AiSubChunkPlan));
  *out_chunks = arr;
  *out_count = static_cast<int32_t>(plans.size());
  return 0;
}

AI_SUB_EXPORT void ai_sub_free_chunk_plan(AiSubChunkPlan* chunks) {
  if (chunks) {
    std::free(chunks);
  }
}

static void serializeTranscribeResultJson(
    const aisub::TranscribeWindowResult& res,
    bool includeWords,
    std::ostringstream& oss) {
  oss << "{\"status\":" << res.status
      << ",\"detected_language\":";
  appendJsonEscaped(oss, res.detectedLanguage);
  oss << ",\"language_confidence\":" << res.languageConfidence
      << ",\"error\":";
  appendJsonEscaped(oss, res.errorMessage);
  oss << ",\"segments\":[";
  for (size_t i = 0; i < res.segments.size(); ++i) {
    if (i > 0) oss << ',';
    const auto& seg = res.segments[i];
    oss << "{\"start_ms\":" << seg.startMs
        << ",\"end_ms\":" << seg.endMs
        << ",\"confidence\":" << seg.confidence
        << ",\"text\":";
    appendJsonEscaped(oss, seg.text);
    if (includeWords && !seg.words.empty()) {
      oss << ",\"words\":[";
      for (size_t w = 0; w < seg.words.size(); ++w) {
        if (w > 0) oss << ',';
        oss << "{\"start_ms\":" << seg.words[w].startMs
            << ",\"end_ms\":" << seg.words[w].endMs
            << ",\"p\":" << seg.words[w].probability
            << ",\"word\":";
        appendJsonEscaped(oss, seg.words[w].word);
        oss << '}';
      }
      oss << ']';
    }
    oss << '}';
  }
  oss << "]}";
}

AI_SUB_EXPORT int32_t ai_sub_transcribe_window(
    const char* wav_path,
    const char* model_path,
    int32_t start_ms,
    int32_t end_ms,
    const char* language,
    int32_t threads,
    int32_t translate_to_en,
    int32_t normalize_audio,
    AiSubProgressCb progress_cb,
    void* user_data,
    char** out_json) {
  return ai_sub_transcribe_window_ex(
      wav_path,
      model_path,
      start_ms,
      end_ms,
      language,
      threads,
      translate_to_en,
      normalize_audio,
      0,
      0,
      1,
      progress_cb,
      user_data,
      out_json);
}

AI_SUB_EXPORT int32_t ai_sub_transcribe_window_ex(
    const char* wav_path,
    const char* model_path,
    int32_t start_ms,
    int32_t end_ms,
    const char* language,
    int32_t threads,
    int32_t translate_to_en,
    int32_t normalize_audio,
    int32_t noise_reduction,
    int32_t word_timestamps,
    int32_t suppress_hallucinations,
    AiSubProgressCb progress_cb,
    void* user_data,
    char** out_json) {
  if (!wav_path || !model_path || !out_json) return 1;
  *out_json = nullptr;

  const auto res = aisub::WhisperEngineNative::instance().transcribeWindow(
      wav_path,
      model_path,
      start_ms,
      end_ms,
      language ? std::string(language) : std::string("auto"),
      threads,
      translate_to_en != 0,
      normalize_audio != 0,
      progress_cb,
      user_data,
      noise_reduction != 0,
      word_timestamps != 0,
      suppress_hallucinations != 0);

  std::ostringstream oss;
  serializeTranscribeResultJson(res, word_timestamps != 0, oss);
  *out_json = allocCString(oss.str());
  return res.status;
}

AI_SUB_EXPORT void ai_sub_request_cancel(void) {
  aisub::WhisperEngineNative::instance().requestCancel();
}

AI_SUB_EXPORT void ai_sub_reset_cancel(void) {
  aisub::WhisperEngineNative::instance().resetCancel();
}

AI_SUB_EXPORT void ai_sub_free_string(char* ptr) {
  if (ptr) {
    std::free(ptr);
  }
}

AI_SUB_EXPORT int32_t ai_sub_argmax_last_logits(
    const float* logits,
    int32_t seq_len,
    int32_t vocab_size,
    int32_t pad_id,
    int32_t unk_id) {
  if (!logits || seq_len <= 0 || vocab_size <= 0) return -1;
  const float* lastRow = logits + (static_cast<size_t>(seq_len - 1) * static_cast<size_t>(vocab_size));
  int32_t bestId = -1;
  float maxLogit = -std::numeric_limits<float>::infinity();
  for (int32_t v = 0; v < vocab_size; ++v) {
    if (v == pad_id || v == unk_id) continue;
    const float val = lastRow[v];
    if (val > maxLogit) {
      maxLogit = val;
      bestId = v;
    }
  }
  return bestId;
}

} // extern "C"
