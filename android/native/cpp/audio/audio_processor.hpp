#ifndef AI_SUB_AUDIO_PROCESSOR_HPP
#define AI_SUB_AUDIO_PROCESSOR_HPP

#include <cstdint>
#include <string>
#include <vector>
#include "ai_sub_engine.h"

namespace aisub {

class AudioProcessor {
public:
  static constexpr int32_t kWhisperSampleRate = 16000;

  static int32_t inspectWav(const std::string& wavPath, AiSubAudioInfo* outInfo);

  /**
   * Streams WAV in 100ms frames, computes short-time RMS energy + ZCR,
   * splits at low-energy frames near targetChunkMs with overlapMs,
   * and marks pure-silence chunks with has_speech = 0.
   */
  static int32_t planVadChunks(
      const std::string& wavPath,
      int32_t targetChunkMs,
      int32_t overlapMs,
      float silenceRmsThreshold,
      std::vector<AiSubChunkPlan>& outPlans);

  /**
   * Reads ONLY the [startMs, endMs] window from wavPath, converts to mono float32,
   * resamples to 16kHz if needed, removes DC offset, optionally applies gentle
   * noise reduction (85Hz high-pass + soft noise floor gate), and optionally
   * applies gentle RMS/peak normalization.
   */
  static bool loadPcmWindow(
      const std::string& wavPath,
      int32_t startMs,
      int32_t endMs,
      bool normalize,
      std::vector<float>& outPcm16k,
      std::string& outError,
      bool gentleNoiseReduction = false);
};

} // namespace aisub

#endif // AI_SUB_AUDIO_PROCESSOR_HPP
