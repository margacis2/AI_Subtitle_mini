#ifndef AI_SUB_RUST_H
#define AI_SUB_RUST_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

int32_t rust_sched_init(void);
int32_t rust_sched_enqueue(const char* id, const char* project_id, int32_t priority, int32_t total_chunks, int32_t model_size_mb, int64_t created_ms);
int32_t rust_sched_remove(const char* id);
int32_t rust_sched_reorder(const char* id, int32_t new_priority);
char* rust_sched_next_job(int32_t max_concurrency);
int32_t rust_sched_mark_finished(const char* id);
int32_t rust_sched_pause(const char* id);
int32_t rust_sched_resume(const char* id);
int32_t rust_sched_cancel(const char* id);
int32_t rust_sched_get_control_state(const char* id);
char* rust_sched_report_chunk(const char* id, int32_t completed_chunks, int64_t chunk_elapsed_ms, int64_t chunk_audio_ms);
char* rust_sched_recommend_policy(int32_t profile_code, int32_t thermal_status, int32_t battery_pct, int32_t is_charging, int32_t available_ram_mb, int32_t cpu_cores);
int64_t rust_sched_retry_backoff_ms(int32_t retry_count);
char* rust_sched_project_id(const char* id);
int32_t rust_sched_record_retry(const char* id);
int32_t rust_sched_can_allocate_model(int32_t model_size_mb, int32_t available_ram_mb);
char* rust_sched_stats_json(void);
int32_t rust_sched_verify_sha256(const char* file_path, const char* expected_hex);
void rust_sched_free_string(char* ptr);

#ifdef __cplusplus
}
#endif

#endif // AI_SUB_RUST_H
