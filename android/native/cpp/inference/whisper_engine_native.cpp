#include "whisper_engine_native.hpp"
#include "../audio/audio_processor.hpp"

#include <algorithm>
#include <cctype>
#include <chrono>
#include <filesystem>
#include <sstream>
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
  return text.empty() ||
      text == "[BLANK_AUDIO]" ||
      text == "(blank audio)" ||
      text == "[Music]" ||
      text == "[Applause]" ||
      text == "[SOUND]" ||
      text == "...";
}

std::string toLowerAscii(std::string s) {
  for (char& ch : s) {
    ch = static_cast<char>(std::tolower(static_cast<unsigned char>(ch)));
  }
  return s;
}

bool isRepetitiveHallucination(const std::string& text) {
  if (isBlankMarker(text)) return true;

  std::istringstream iss(toLowerAscii(text));
  std::vector<std::string> words;
  std::string w;
  while (iss >> w) {
    words.push_back(w);
  }
  if (words.size() < 6) return false;

  // Detect same short phrase (1-3 words) looping >= 4 times in a single segment
  for (size_t span = 1; span <= 3 && span * 4 <= words.size(); ++span) {
    int consecutive = 1;
    for (size_t i = span; i + span <= words.size(); i += span) {
      bool same = true;
      for (size_t k = 0; k < span; ++k) {
        if (words[i - span + k] != words[i + k]) {
          same = false;
          break;
        }
      }
      if (same) {
        consecutive++;
        if (consecutive >= 4) return true;
      } else {
        consecutive = 1;
      }
    }
  }
  return false;
}

bool isSpecialWhisperToken(const char* tokText) {
  if (!tokText || tokText[0] == '\0') return true;
  if (tokText[0] == '[' && tokText[1] == '_') return true;
  return false;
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
    void* userData,
    bool noiseReduction,
    bool wordTimestamps,
    bool suppressHallucinations) {
  TranscribeWindowResult result;

  if (isCancelRequested()) {
    result.status = 3;
    result.errorMessage = "Cancelled before starting chunk";
    return result;
  }

  // Stream ONLY the target window PCM into memory
  std::vector<float> pcmf32;
  std::string audioErr;
  if (!AudioProcessor::loadPcmWindow(wavPath, startMs, endMs, normalizeAudio, pcmf32, audioErr, noiseReduction)) {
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
  wparams.token_timestamps = wordTimestamps;
  wparams.suppress_blank = true;
  wparams.suppress_non_speech_tokens = suppressHallucinations;
  if (suppressHallucinations) {
    wparams.entropy_thold = 2.4f;
    wparams.logprob_thold = -1.0f;
  }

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
  double segProbTotal = 0.0;
  int segProbCount = 0;
  std::string lastCleanLower;
  int consecutiveDupCount = 0;

  for (int i = 0; i < nSeg; ++i) {
    const char* rawText = whisper_full_get_segment_text(ctx_, i);
    if (!rawText) continue;
    const std::string clean = trimAscii(rawText);
    if (suppressHallucinations ? isRepetitiveHallucination(clean) : isBlankMarker(clean)) {
      continue;
    }

    const std::string cleanLower = toLowerAscii(clean);
    if (suppressHallucinations && !cleanLower.empty() && cleanLower == lastCleanLower) {
      consecutiveDupCount++;
      if (consecutiveDupCount >= 2) {
        continue;
      }
    } else {
      consecutiveDupCount = 0;
      lastCleanLower = cleanLower;
    }

    // Whisper returns timestamps in 10ms units relative to chunk start
    const int64_t relT0 = whisper_full_get_segment_t0(ctx_, i) * 10LL;
    const int64_t relT1 = whisper_full_get_segment_t1(ctx_, i) * 10LL;
    const int64_t absStart = std::max<int64_t>(0, startMs + relT0);
    const int64_t absEnd = std::max<int64_t>(absStart + 250, startMs + relT1);

    // Aggregate real token probabilities and optional word timestamps
    const int nTokens = whisper_full_n_tokens(ctx_, i);
    double probSum = 0.0;
    int probCount = 0;
    std::vector<NativeWord> words;
    std::string curWord;
    int64_t curWordStart = absStart;
    int64_t curWordEnd = absStart;
    double curWordProbSum = 0.0;
    int curWordTokCount = 0;

    for (int t = 0; t < nTokens; ++t) {
      const char* tokText = whisper_full_get_token_text(ctx_, i, t);
      if (isSpecialWhisperToken(tokText)) continue;
      const whisper_token_data td = whisper_full_get_token_data(ctx_, i, t);
      probSum += td.p;
      probCount++;

      if (wordTimestamps) {
        std::string piece(tokText);
        const bool startsNewWord = !piece.empty() && (piece[0] == ' ' || piece[0] == '\n');
        const int64_t tokStart = std::max<int64_t>(absStart, startMs + td.t0 * 10LL);
        const int64_t tokEnd = std::max<int64_t>(tokStart + 40, startMs + td.t1 * 10LL);

        if (startsNewWord && !curWord.empty()) {
          const std::string trimmedWord = trimAscii(curWord);
          if (!trimmedWord.empty()) {
            words.push_back({
              curWordStart,
              std::max(curWordStart + 40, curWordEnd),
              trimmedWord,
              curWordTokCount > 0 ? static_cast<float>(curWordProbSum / curWordTokCount) : 0.0f,
            });
          }
          curWord.clear();
          curWordProbSum = 0.0;
          curWordTokCount = 0;
        }
        if (curWord.empty()) {
          curWordStart = tokStart;
        }
        curWord += piece;
        curWordEnd = tokEnd;
        curWordProbSum += td.p;
        curWordTokCount++;
      }
    }

    if (wordTimestamps && !curWord.empty()) {
      const std::string trimmedWord = trimAscii(curWord);
      if (!trimmedWord.empty()) {
        words.push_back({
          curWordStart,
          std::max(curWordStart + 40, curWordEnd),
          trimmedWord,
          curWordTokCount > 0 ? static_cast<float>(curWordProbSum / curWordTokCount) : 0.0f,
        });
      }
    }

    const float segConf = probCount > 0 ? static_cast<float>(probSum / probCount) : 0.0f;
    if (probCount > 0) {
      segProbTotal += segConf;
      segProbCount++;
    }

    NativeSegment segItem;
    segItem.startMs = absStart;
    segItem.endMs = absEnd;
    segItem.text = clean;
    segItem.confidence = segConf;
    segItem.words = std::move(words);
    result.segments.push_back(std::move(segItem));
  }

  result.languageConfidence = segProbCount > 0
      ? static_cast<float>(segProbTotal / segProbCount)
      : 0.0f;

  result.status = 0;
  return result;
}

} // namespace aisub
