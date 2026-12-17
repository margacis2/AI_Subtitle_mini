#ifndef AI_SUB_ENGINE_H
#define AI_SUB_ENGINE_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#if defined(_WIN32)
#define AI_SUB_EXPORT __declspec(dllexport)
#else
#define AI_SUB_EXPORT __attribute__((visibility("default")))
#endif

typedef struct AiSubCapabilities {
  int32_t cpu_cores;
  int32_t has_neon;
  int32_t has_fp16;
  int32_t has_vulkan;
  int32_t has_opencl;
  char arch_name[32];
  char system_info[256];
} AiSubCapabilities;

typedef struct AiSubAudioInfo {
  int32_t valid;
  int32_t sample_rate;
  int32_t channels;
  int32_t bits_per_sample;
  int64_t total_frames;
  int64_t duration_ms;
  float peak_amplitude;
  float rms_db;
} AiSubAudioInfo;

typedef struct AiSubChunkPlan {
  int32_t chunk_index;
  int32_t start_ms;
  int32_t end_ms;
  int32_t overlap_prev_ms;
  int32_t has_speech;
  float avg_rms;
} AiSubChunkPlan;

typedef void (*AiSubProgressCb)(int32_t progress_pct, void* user_data);

AI_SUB_EXPORT const char* ai_sub_engine_version(void);

AI_SUB_EXPORT int32_t ai_sub_probe_capabilities(AiSubCapabilities* out_caps);

/**
 * Loads a GGML/GGUF whisper model into the persistent native cache.
 * Returns:
 *   0 = success
 *   1 = invalid argument / file not found
 *   2 = insufficient RAM (file_size * 1.6 exceeds safe budget)
 *   3 = whisper_init_from_file failed
 * If out_load_ms != NULL, stores load time in milliseconds.
 */
AI_SUB_EXPORT int32_t ai_sub_load_model(
    const char* model_path,
    uint64_t available_ram_bytes,
    int64_t* out_load_ms);

AI_SUB_EXPORT void ai_sub_unload_model(void);

AI_SUB_EXPORT int32_t ai_sub_is_model_loaded(const char* model_path);

/**
 * Inspects a WAV file without loading the full PCM payload into RAM.
 * Returns 0 on success, non-zero on error.
 */
AI_SUB_EXPORT int32_t ai_sub_wav_inspect(
    const char* wav_path,
    AiSubAudioInfo* out_info);

/**
 * Plans VAD-aware chunks near [target_chunk_ms] with [overlap_ms] overlap.
 * Scans the WAV file via streaming buffers (constant small RAM usage).
 * Caller must release *out_chunks via ai_sub_free_chunk_plan().
 */
AI_SUB_EXPORT int32_t ai_sub_vad_plan_chunks(
    const char* wav_path,
    int32_t target_chunk_ms,
    int32_t overlap_ms,
    float silence_rms_threshold,
    AiSubChunkPlan** out_chunks,
    int32_t* out_count);

AI_SUB_EXPORT void ai_sub_free_chunk_plan(AiSubChunkPlan* chunks);

/**
 * Transcribes a [start_ms, end_ms] window from wav_path using the currently
 * loaded model (or loads model_path if not yet loaded).
 * Streams only the window frames into memory, resamples to 16kHz mono if needed,
 * and returns a heap-allocated JSON string via *out_json.
 * Caller must free *out_json with ai_sub_free_string().
 *
 * Returns:
 *   0 = success
 *   1 = invalid args / audio error
 *   2 = model not loaded / load failed
 *   3 = cancelled by caller
 *   4 = whisper_full failed
 */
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
    char** out_json);

/**
 * Extended window transcription supporting optional gentle noise reduction,
 * token/word-level timestamps, and anti-hallucination suppression filters.
 */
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
    char** out_json);

AI_SUB_EXPORT void ai_sub_request_cancel(void);
AI_SUB_EXPORT void ai_sub_reset_cancel(void);
AI_SUB_EXPORT void ai_sub_free_string(char* ptr);

/**
 * High-speed native argmax over the last timestep of a [1, seq_len, vocab_size]
 * float32 logits tensor, suppressing pad_id and unk_id.
 * Avoids copying millions of floats into Dart lists during ONNX decoding.
 */
AI_SUB_EXPORT int32_t ai_sub_argmax_last_logits(
    const float* logits,
    int32_t seq_len,
    int32_t vocab_size,
    int32_t pad_id,
    int32_t unk_id);

#ifdef __cplusplus
}
#endif

#endif // AI_SUB_ENGINE_H
