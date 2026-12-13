#include "whisper_engine_native.hpp"
#include "../audio/audio_processor.hpp"

#include <algorithm>
#include <chrono>
#include <filesystem>
#include <thread>

namespace aisub {

namespace {

struct CallbackBridge {
  WhisperEngineNative* engine;
  AiSubProgressCb progressCb;
  void* userData;
};

bool onEncoderBegin(struct whisper_context*, struct whisper_state*, void* userData) {
  auto* bridge = static_cast<CallbackBridge*>(userData);
  if (bridge && bridge->engine && bridge->engine->isCancelRequested()) {
    return false;
  }
  return true;
}

void onProgress(struct whisper_context*, struct whisper_state*, int progress, void* userData) {
  auto* bridge = static_cast<CallbackBridge*>(userData);
  if (bridge && bridge->progressCb) {
    bridge->progressCb(progress, bridge->userData);
  }
}

std::string trimAscii(const std::string& s) {
  size_t b = 0;
  while (b < s.size() && (s[b] == ' ' || s[b] == '\t' || s[b] == '\r' || s[b] == '\n')) {
    b++;
  }
  size_t e = s.size();
  while (e > b && (s[e - 1] == ' ' || s[e - 1] == '\t' || s[e - 1] == '\r' || s[e - 1] == '\n')) {
    e--;
  }
  return s.substr(b, e - b);
}

bool isBlankMarker(const std::string& text) {
  return text.empty() || text == "[BLANK_AUDIO]" || text == "(blank audio)" || text == "[Music]";
}

} // namespace

WhisperEngineNative& WhisperEngineNative::instance() {
  static WhisperEngineNative inst;
  return inst;
}

WhisperEngineNative::~WhisperEngineNative() {
  unloadModel();
}

void WhisperEngineNative::requestCancel() {
  cancelRequested_.store(true, std::memory_order_release);
}

void WhisperEngineNative::resetCancel() {
  cancelRequested_.store(false, std::memory_order_release);
}

bool WhisperEngineNative::isCancelRequested() const {
  return cancelRequested_.load(std::memory_order_acquire);
}

bool WhisperEngineNative::isModelLoaded(const std::string& modelPath) {
  std::lock_guard<std::mutex> lock(mutex_);
  return ctx_ != nullptr && loadedModelPath_ == modelPath;
}

void WhisperEngineNative::unloadModel() {
  std::lock_guard<std::mutex> lock(mutex_);
  if (ctx_) {
    whisper_free(ctx_);
    ctx_ = nullptr;
    loadedModelPath_.clear();
  }
}

int32_t WhisperEngineNative::loadModel(
    const std::string& modelPath,
    uint64_t availableRamBytes,
    int64_t* outLoadMs) {
  if (outLoadMs) *outLoadMs = 0;
  if (modelPath.empty()) return 1;

  std::error_code ec;
  if (!std::filesystem::exists(modelPath, ec)) {
    return 1;
  }
  const uint64_t fileSize = std::filesystem::file_size(modelPath, ec);
  if (ec || fileSize < 1024) {
    return 1;
  }

  std::lock_guard<std::mutex> lock(mutex_);
  if (ctx_ != nullptr && loadedModelPath_ == modelPath) {
    return 0;
  }

  // Unload any previously cached model before loading a new one to prevent double RAM footprint
  if (ctx_ != nullptr) {
    whisper_free(ctx_);
    ctx_ = nullptr;
    loadedModelPath_.clear();
  }

  // RAM safety guard: whisper weights + KV/state runtime buffers (~1.35x weights + 128 MB overhead)
  if (availableRamBytes > 0) {
    const uint64_t estimatedNeed = static_cast<uint64_t>(fileSize * 1.35) + (128ULL * 1024ULL * 1024ULL);
    if (estimatedNeed > availableRamBytes) {
      return 2;
    }
  }

  const auto t0 = std::chrono::steady_clock::now();
  whisper_context* newCtx = whisper_init_from_file(modelPath.c_str());
  const auto t1 = std::chrono::steady_clock::now();

  if (!newCtx) {
    return 3;
  }

  ctx_ = newCtx;
  loadedModelPath_ = modelPath;
  if (outLoadMs) {
    *outLoadMs = std::chrono::duration_cast<std::chrono::milliseconds>(t1 - t0).count();
  }
  return 0;
}

TranscribeWindowResult WhisperEngineNative::transcribeWindow(
    const std::string& wavPath,
    const std::string& modelPath,
    int32_t startMs,
    int32_t endMs,
    const std::string& language,
    int32_t threads,
    bool translateToEn,
    bool normalizeAudio,
    AiSubProgressCb progressCb,
    void* userData) {
  TranscribeWindowResult result;

  if (isCancelRequested()) {
    result.status = 3;
    result.errorMessage = "Cancelled before starting chunk";
    return result;
  }

  // Stream ONLY the target window PCM into memory
  std::vector<float> pcmf32;
  std::string audioErr;
  if (!AudioProcessor::loadPcmWindow(wavPath, startMs, endMs, normalizeAudio, pcmf32, audioErr)) {
    result.status = 1;
    result.errorMessage = audioErr;
    return result;
  }

  if (isCancelRequested()) {
    result.status = 3;
    result.errorMessage = "Cancelled after loading audio window";
    return result;
  }

  std::lock_guard<std::mutex> lock(mutex_);
  if (ctx_ == nullptr || loadedModelPath_ != modelPath) {
    if (ctx_ != nullptr) {
      whisper_free(ctx_);
      ctx_ = nullptr;
      loadedModelPath_.clear();
    }
    ctx_ = whisper_init_from_file(modelPath.c_str());
    if (!ctx_) {
      result.status = 2;
      result.errorMessage = "Failed to initialize Whisper model: " + modelPath;
      return result;
    }
    loadedModelPath_ = modelPath;
  }

  whisper_full_params wparams = whisper_full_default_params(WHISPER_SAMPLING_GREEDY);
  const int32_t hwCores = std::max(1, static_cast<int32_t>(std::thread::hardware_concurrency()));
  wparams.n_threads = std::clamp(threads, 1, std::min(8, hwCores));
  wparams.translate = translateToEn;
  wparams.print_realtime = false;
  wparams.print_progress = false;
  wparams.print_timestamps = false;
  wparams.print_special = false;
  wparams.no_context = false;
  wparams.single_segment = false;
  wparams.max_tokens = 0;

  if (language.empty() || language == "auto") {
    wparams.language = "auto";
    wparams.detect_language = false;
  } else {
    if (whisper_lang_id(language.c_str()) == -1) {
      result.status = 4;
      result.errorMessage = "Unsupported Whisper language code: " + language;
      return result;
    }
    wparams.language = language.c_str();
  }

  CallbackBridge bridge{this, progressCb, userData};
  wparams.encoder_begin_callback = onEncoderBegin;
  wparams.encoder_begin_callback_user_data = &bridge;
  wparams.progress_callback = onProgress;
  wparams.progress_callback_user_data = &bridge;

  const int rc = whisper_full(ctx_, wparams, pcmf32.data(), static_cast<int>(pcmf32.size()));
  // Promptly drop PCM buffer once whisper_full finishes
  std::vector<float>().swap(pcmf32);

  if (isCancelRequested()) {
    result.status = 3;
    result.errorMessage = "Transcription cancelled by user";
    return result;
  }
  if (rc != 0) {
    result.status = 4;
    result.errorMessage = "whisper_full failed with code " + std::to_string(rc);
    return result;
  }

  const int langId = whisper_full_lang_id(ctx_);
  if (langId >= 0) {
    const char* langStr = whisper_lang_str(langId);
    if (langStr) result.detectedLanguage = langStr;
  }

  const int nSeg = whisper_full_n_segments(ctx_);
  result.segments.reserve(static_cast<size_t>(std::max(0, nSeg)));
  for (int i = 0; i < nSeg; ++i) {
    const char* rawText = whisper_full_get_segment_text(ctx_, i);
    if (!rawText) continue;
    const std::string clean = trimAscii(rawText);
    if (isBlankMarker(clean)) continue;

    // Whisper returns timestamps in 10ms units relative to chunk start
    const int64_t relT0 = whisper_full_get_segment_t0(ctx_, i) * 10LL;
    const int64_t relT1 = whisper_full_get_segment_t1(ctx_, i) * 10LL;
    const int64_t absStart = std::max<int64_t>(0, startMs + relT0);
    const int64_t absEnd = std::max<int64_t>(absStart + 250, startMs + relT1);

    result.segments.push_back({absStart, absEnd, clean});
  }

  result.status = 0;
  return result;
}

} // namespace aisub
