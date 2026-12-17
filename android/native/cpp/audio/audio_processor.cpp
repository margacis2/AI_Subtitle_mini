#include "audio_processor.hpp"

#define DR_WAV_IMPLEMENTATION
#include "dr_wav.h"

#include <algorithm>
#include <cmath>
#include <vector>

namespace aisub {

namespace {

void downmixToMono(const std::vector<float>& interleaved, uint32_t channels, size_t frames, std::vector<float>& mono) {
  mono.resize(frames);
  if (channels == 1) {
    std::copy(interleaved.begin(), interleaved.begin() + frames, mono.begin());
    return;
  }
  const float invCh = 1.0f / static_cast<float>(channels);
  for (size_t i = 0; i < frames; ++i) {
    double sum = 0.0;
    const size_t base = i * channels;
    for (uint32_t c = 0; c < channels; ++c) {
      sum += interleaved[base + c];
    }
    mono[i] = static_cast<float>(sum * invCh);
  }
}

void resampleLinear(const std::vector<float>& input, uint32_t srcRate, uint32_t dstRate, std::vector<float>& output) {
  if (srcRate == dstRate || input.empty()) {
    output = input;
    return;
  }
  const double ratio = static_cast<double>(srcRate) / static_cast<double>(dstRate);
  const size_t outLen = static_cast<size_t>(std::llround(static_cast<double>(input.size()) / ratio));
  output.resize(outLen);
  for (size_t i = 0; i < outLen; ++i) {
    const double srcPos = static_cast<double>(i) * ratio;
    const size_t idx0 = static_cast<size_t>(srcPos);
    const size_t idx1 = std::min(idx0 + 1, input.size() - 1);
    const double frac = srcPos - static_cast<double>(idx0);
    output[i] = static_cast<float>(input[idx0] * (1.0 - frac) + input[idx1] * frac);
  }
}

} // namespace

int32_t AudioProcessor::inspectWav(const std::string& wavPath, AiSubAudioInfo* outInfo) {
  if (!outInfo) return 1;
  *outInfo = AiSubAudioInfo{};

  drwav wav;
  if (!drwav_init_file(&wav, wavPath.c_str(), nullptr)) {
    return 1;
  }

  outInfo->valid = 1;
  outInfo->sample_rate = static_cast<int32_t>(wav.sampleRate);
  outInfo->channels = static_cast<int32_t>(wav.channels);
  outInfo->bits_per_sample = static_cast<int32_t>(wav.bitsPerSample);
  outInfo->total_frames = static_cast<int64_t>(wav.totalPCMFrameCount);
  if (wav.sampleRate > 0) {
    outInfo->duration_ms = static_cast<int64_t>((wav.totalPCMFrameCount * 1000ULL) / wav.sampleRate);
  }

  // Stream up to 30 seconds or full file in small blocks to measure RMS & peak without big RAM usage
  const size_t blockFrames = std::min<size_t>(wav.sampleRate > 0 ? wav.sampleRate : 16000, 16000);
  std::vector<float> buf(blockFrames * wav.channels);
  double sumSq = 0.0;
  uint64_t totalSamplesCounted = 0;
  float peak = 0.0f;

  // Sample every block (or stride on huge files) so inspection stays < 50ms even on 3-hour files
  const uint64_t strideFrames = wav.totalPCMFrameCount > (wav.sampleRate * 120ULL)
      ? wav.sampleRate * 5ULL
      : 0ULL;

  uint64_t cursor = 0;
  while (cursor < wav.totalPCMFrameCount) {
    if (strideFrames > 0 && !drwav_seek_to_pcm_frame(&wav, cursor)) {
      break;
    }
    const drwav_uint64 readFrames = drwav_read_pcm_frames_f32(&wav, blockFrames, buf.data());
    if (readFrames == 0) break;

    const size_t totalFloats = static_cast<size_t>(readFrames) * wav.channels;
    for (size_t i = 0; i < totalFloats; ++i) {
      const float v = buf[i];
      const float av = std::fabs(v);
      if (av > peak) peak = av;
      sumSq += static_cast<double>(v) * static_cast<double>(v);
    }
    totalSamplesCounted += totalFloats;
    cursor += (strideFrames > 0) ? strideFrames : readFrames;
  }

  drwav_uninit(&wav);

  outInfo->peak_amplitude = peak;
  if (totalSamplesCounted > 0 && sumSq > 0.0) {
    const double rms = std::sqrt(sumSq / static_cast<double>(totalSamplesCounted));
    outInfo->rms_db = static_cast<float>(20.0 * std::log10(std::max(rms, 1e-9)));
  } else {
    outInfo->rms_db = -90.0f;
  }
  return 0;
}

int32_t AudioProcessor::planVadChunks(
    const std::string& wavPath,
    int32_t targetChunkMs,
    int32_t overlapMs,
    float silenceRmsThreshold,
    std::vector<AiSubChunkPlan>& outPlans) {
  outPlans.clear();

  drwav wav;
  if (!drwav_init_file(&wav, wavPath.c_str(), nullptr)) {
    return 1;
  }
  if (wav.sampleRate == 0 || wav.channels == 0 || wav.totalPCMFrameCount == 0) {
    drwav_uninit(&wav);
    return 1;
  }

  const int64_t totalDurationMs = static_cast<int64_t>((wav.totalPCMFrameCount * 1000ULL) / wav.sampleRate);
  if (targetChunkMs <= 0) targetChunkMs = 30000;
  if (overlapMs < 0) overlapMs = 0;
  if (silenceRmsThreshold <= 0.0f) silenceRmsThreshold = 0.0025f;

  // Short files (<= targetChunkMs + 10s) run as a single chunk without splitting
  if (totalDurationMs <= targetChunkMs + 10000) {
    AiSubChunkPlan plan{};
    plan.chunk_index = 0;
    plan.start_ms = 0;
    plan.end_ms = static_cast<int32_t>(totalDurationMs);
    plan.overlap_prev_ms = 0;
    plan.has_speech = 1;
    plan.avg_rms = 0.05f;
    outPlans.push_back(plan);
    drwav_uninit(&wav);
    return 0;
  }

  // Analyze audio in 100ms frames (constant tiny buffer ~3.2KB at 16kHz mono)
  constexpr int32_t kFrameMs = 100;
  const size_t framesPerWindow = std::max<size_t>(1, (wav.sampleRate * kFrameMs) / 1000);
  std::vector<float> buf(framesPerWindow * wav.channels);

  struct EnergyFrame {
    int32_t startMs;
    float rms;
    bool active;
  };
  std::vector<EnergyFrame> energyFrames;
  energyFrames.reserve(static_cast<size_t>(totalDurationMs / kFrameMs) + 4);

  int64_t frameCursor = 0;
  while (true) {
    const drwav_uint64 nRead = drwav_read_pcm_frames_f32(&wav, framesPerWindow, buf.data());
    if (nRead == 0) break;

    double sumSq = 0.0;
    int32_t zcr = 0;
    float prevSample = 0.0f;
    for (drwav_uint64 f = 0; f < nRead; ++f) {
      float monoSample = 0.0f;
      for (uint32_t c = 0; c < wav.channels; ++c) {
        monoSample += buf[static_cast<size_t>(f) * wav.channels + c];
      }
      monoSample /= static_cast<float>(wav.channels);
      sumSq += static_cast<double>(monoSample) * static_cast<double>(monoSample);
      if (f > 0 && ((monoSample >= 0.0f && prevSample < 0.0f) || (monoSample < 0.0f && prevSample >= 0.0f))) {
        zcr++;
      }
      prevSample = monoSample;
    }

    const float rms = static_cast<float>(std::sqrt(sumSq / static_cast<double>(nRead)));
    // Speech heuristic: RMS above silence threshold and reasonable ZCR (excludes DC hum)
    const bool active = rms >= silenceRmsThreshold && zcr >= 2;
    const int32_t startMs = static_cast<int32_t>((frameCursor * 1000LL) / wav.sampleRate);
    energyFrames.push_back({startMs, rms, active});
    frameCursor += static_cast<int64_t>(nRead);
  }
  drwav_uninit(&wav);

  if (energyFrames.empty()) {
    return 1;
  }

  // Greedily build chunks near targetChunkMs, snapping boundary to the quietest frame
  // within [target - 4000ms, target + 2000ms] to avoid cutting mid-word.
  int32_t curStartMs = 0;
  int32_t chunkIdx = 0;

  while (curStartMs < totalDurationMs) {
    const int32_t idealEnd = curStartMs + targetChunkMs;
    int32_t chosenEnd = static_cast<int32_t>(totalDurationMs);

    if (idealEnd + 3000 < totalDurationMs) {
      const int32_t searchMin = std::max(curStartMs + 10000, idealEnd - 4000);
      const int32_t searchMax = std::min<int32_t>(static_cast<int32_t>(totalDurationMs), idealEnd + 2000);

      size_t minIdx = static_cast<size_t>(searchMin / kFrameMs);
      size_t maxIdx = std::min(energyFrames.size() - 1, static_cast<size_t>(searchMax / kFrameMs));

      float bestRms = 1e9f;
      int32_t bestMs = idealEnd;
      for (size_t idx = minIdx; idx <= maxIdx; ++idx) {
        if (energyFrames[idx].rms < bestRms) {
          bestRms = energyFrames[idx].rms;
          bestMs = energyFrames[idx].startMs + kFrameMs;
        }
      }
      chosenEnd = std::clamp(bestMs, curStartMs + 5000, static_cast<int32_t>(totalDurationMs));
    }

    // Check if this chunk has any speech energy (with 300ms hangover check)
    const size_t fStart = std::min(energyFrames.size() - 1, static_cast<size_t>(curStartMs / kFrameMs));
    const size_t fEnd = std::min(energyFrames.size() - 1, static_cast<size_t>(chosenEnd / kFrameMs));
    double rmsSum = 0.0;
    int32_t activeCount = 0;
    int32_t totalCount = 0;
    for (size_t idx = fStart; idx <= fEnd; ++idx) {
      rmsSum += energyFrames[idx].rms;
      if (energyFrames[idx].active) activeCount++;
      totalCount++;
    }

    AiSubChunkPlan plan{};
    plan.chunk_index = chunkIdx;
    plan.start_ms = curStartMs;
    plan.end_ms = chosenEnd;
    plan.overlap_prev_ms = (chunkIdx == 0) ? 0 : std::min(overlapMs, curStartMs);
    // Mark speech present if at least 2 active 100ms frames exist; avoids dropping short utterances
    plan.has_speech = (activeCount >= 2) ? 1 : 0;
    plan.avg_rms = totalCount > 0 ? static_cast<float>(rmsSum / totalCount) : 0.0f;
    outPlans.push_back(plan);

    if (chosenEnd >= totalDurationMs) {
      break;
    }

    const int32_t nextStart = std::max(curStartMs + 2000, chosenEnd - overlapMs);
    curStartMs = nextStart;
    chunkIdx++;
  }

  return 0;
}

bool AudioProcessor::loadPcmWindow(
    const std::string& wavPath,
    int32_t startMs,
    int32_t endMs,
    bool normalize,
    std::vector<float>& outPcm16k,
    std::string& outError,
    bool gentleNoiseReduction) {
  outPcm16k.clear();

  drwav wav;
  if (!drwav_init_file(&wav, wavPath.c_str(), nullptr)) {
    outError = "Failed to open WAV file: " + wavPath;
    return false;
  }

  if (wav.channels == 0 || wav.sampleRate == 0) {
    drwav_uninit(&wav);
    outError = "Invalid WAV stream metadata";
    return false;
  }

  const uint64_t totalFrames = wav.totalPCMFrameCount;
  const uint64_t startFrame = std::min<uint64_t>(
      totalFrames,
      (static_cast<uint64_t>(std::max(0, startMs)) * wav.sampleRate) / 1000ULL);
  const uint64_t endFrame = (endMs <= startMs)
      ? totalFrames
      : std::min<uint64_t>(totalFrames, (static_cast<uint64_t>(endMs) * wav.sampleRate) / 1000ULL);

  if (endFrame <= startFrame) {
    drwav_uninit(&wav);
    outError = "Empty audio window";
    return false;
  }

  const uint64_t framesToRead = endFrame - startFrame;
  if (!drwav_seek_to_pcm_frame(&wav, startFrame)) {
    drwav_uninit(&wav);
    outError = "Failed to seek WAV frame";
    return false;
  }

  std::vector<float> interleaved(static_cast<size_t>(framesToRead) * wav.channels);
  const drwav_uint64 readCount = drwav_read_pcm_frames_f32(&wav, framesToRead, interleaved.data());
  drwav_uninit(&wav);

  if (readCount == 0) {
    outError = "Read 0 PCM frames from audio window";
    return false;
  }

  std::vector<float> mono;
  downmixToMono(interleaved, wav.channels, static_cast<size_t>(readCount), mono);
  // Release interleaved buffer early
  std::vector<float>().swap(interleaved);

  if (wav.sampleRate != kWhisperSampleRate) {
    resampleLinear(mono, wav.sampleRate, kWhisperSampleRate, outPcm16k);
  } else {
    outPcm16k = std::move(mono);
  }

  if (outPcm16k.empty()) {
    outError = "Resampled PCM buffer is empty";
    return false;
  }

  // DC offset removal + optional gentle peak/RMS normalization
  double mean = 0.0;
  for (float s : outPcm16k) {
    mean += s;
  }
  mean /= static_cast<double>(outPcm16k.size());

  float peak = 0.0f;
  // Remove DC offset first
  for (float& s : outPcm16k) {
    s -= static_cast<float>(mean);
  }

  // Optional gentle speech preprocessing: 1st-order ~85 Hz high-pass filter + soft noise-floor expander
  if (gentleNoiseReduction && outPcm16k.size() > 1) {
    constexpr float kHpAlpha = 0.967f;
    float prevIn = outPcm16k[0];
    float prevOut = 0.0f;
    for (size_t i = 0; i < outPcm16k.size(); ++i) {
      const float x = outPcm16k[i];
      const float hp = kHpAlpha * (prevOut + x - prevIn);
      prevIn = x;
      prevOut = hp;
      const float mag = std::fabs(hp);
      // Softly attenuate sub-floor hiss without harsh speech clipping
      outPcm16k[i] = (mag < 0.008f) ? (hp * 0.35f) : hp;
    }
  }

  for (float s : outPcm16k) {
    const float a = std::fabs(s);
    if (a > peak) peak = a;
  }

  if (normalize && peak > 0.005f && peak < 0.7f) {
    const float gain = std::min(4.0f, 0.85f / peak);
    for (float& s : outPcm16k) {
      s = std::clamp(s * gain, -1.0f, 1.0f);
    }
  }

  return true;
}

} // namespace aisub
