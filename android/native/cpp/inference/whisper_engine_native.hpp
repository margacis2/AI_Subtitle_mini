#ifndef AI_SUB_WHISPER_ENGINE_NATIVE_HPP
#define AI_SUB_WHISPER_ENGINE_NATIVE_HPP

#include <atomic>
#include <cstdint>
#include <mutex>
#include <string>
#include <vector>

#include "ai_sub_engine.h"
#include "whisper.h"

namespace aisub {

struct NativeWord {
  int64_t startMs;
  int64_t endMs;
  std::string word;
  float probability;
};

struct NativeSegment {
  int64_t startMs;
  int64_t endMs;
  std::string text;
  float confidence = 0.0f;
  std::vector<NativeWord> words;
};

struct TranscribeWindowResult {
  int32_t status = 0; // 0=ok, 1=audio err, 2=model err, 3=cancelled, 4=whisper err
  std::string detectedLanguage;
  float languageConfidence = 0.0f;
  std::string errorMessage;
  std::vector<NativeSegment> segments;
};

class WhisperEngineNative {
public:
  static WhisperEngineNative& instance();

  int32_t loadModel(const std::string& modelPath, uint64_t availableRamBytes, int64_t* outLoadMs);
  void unloadModel();
  bool isModelLoaded(const std::string& modelPath);

  TranscribeWindowResult transcribeWindow(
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
      bool noiseReduction = false,
      bool wordTimestamps = false,
      bool suppressHallucinations = true);

  void requestCancel();
  void resetCancel();
  bool isCancelRequested() const;

private:
  WhisperEngineNative() = default;
  ~WhisperEngineNative();

  std::mutex mutex_;
  whisper_context* ctx_ = nullptr;
  std::string loadedModelPath_;
  std::atomic<bool> cancelRequested_{false};
};

} // namespace aisub

#endif // AI_SUB_WHISPER_ENGINE_NATIVE_HPP
