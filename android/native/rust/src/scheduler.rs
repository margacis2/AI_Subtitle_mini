use std::collections::HashMap;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(i32)]
pub enum ControlState {
    Running = 0,
    Paused = 1,
    Cancelled = 2,
}

#[derive(Debug, Clone)]
pub struct JobEntry {
    pub id: String,
    pub project_id: String,
    pub priority: i32,
    pub total_chunks: i32,
    pub completed_chunks: i32,
    pub model_size_mb: i32,
    pub created_ms: i64,
    pub active: bool,
    pub control: ControlState,
    pub ema_chunk_ms: f64,
    pub total_elapsed_ms: i64,
    pub total_audio_ms: i64,
    pub retry_count: i32,
}

#[derive(Debug, Clone)]
pub struct ChunkReport {
    pub progress: f64,
    pub eta_ms: i64,
    pub rtf: f64,
    pub remaining_chunks: i32,
}

#[derive(Debug, Clone)]
pub struct PolicyRecommendation {
    pub threads: i32,
    pub chunk_ms: i32,
    pub max_concurrency: i32,
    pub throttled: bool,
    pub reason: &'static str,
}

#[derive(Default)]
pub struct SchedulerState {
    jobs: HashMap<String, JobEntry>,
}

impl SchedulerState {
    pub fn enqueue(
        &mut self,
        id: String,
        project_id: String,
        priority: i32,
        total_chunks: i32,
        model_size_mb: i32,
        created_ms: i64,
    ) {
        if let Some(existing) = self.jobs.get_mut(&id) {
            existing.priority = priority;
            existing.total_chunks = total_chunks.max(1);
            existing.model_size_mb = model_size_mb.max(1);
            existing.control = ControlState::Running;
            return;
        }
        self.jobs.insert(
            id.clone(),
            JobEntry {
                id,
                project_id,
                priority,
                total_chunks: total_chunks.max(1),
                completed_chunks: 0,
                model_size_mb: model_size_mb.max(1),
                created_ms,
                active: false,
                control: ControlState::Running,
                ema_chunk_ms: 0.0,
                total_elapsed_ms: 0,
                total_audio_ms: 0,
                retry_count: 0,
            },
        );
    }

    pub fn remove(&mut self, id: &str) -> bool {
        self.jobs.remove(id).is_some()
    }

    pub fn reorder(&mut self, id: &str, new_priority: i32) -> bool {
        if let Some(job) = self.jobs.get_mut(id) {
            job.priority = new_priority;
            true
        } else {
            false
        }
    }

    pub fn set_control(&mut self, id: &str, state: ControlState) -> bool {
        if let Some(job) = self.jobs.get_mut(id) {
            job.control = state;
            if state != ControlState::Running {
                job.active = false;
            }
            true
        } else {
            false
        }
    }

    pub fn get_control(&self, id: &str) -> i32 {
        self.jobs
            .get(id)
            .map(|j| j.control as i32)
            .unwrap_or(-1)
    }

    pub fn next_job(&mut self, max_concurrency: i32) -> Option<String> {
        let active_count = self.jobs.values().filter(|j| j.active).count() as i32;
        if active_count >= max_concurrency.max(1) {
            return None;
        }

        let mut candidates: Vec<&JobEntry> = self
            .jobs
            .values()
            .filter(|j| !j.active && j.control == ControlState::Running)
            .collect();

        candidates.sort_by(|a, b| {
            a.priority
                .cmp(&b.priority)
                .then_with(|| a.created_ms.cmp(&b.created_ms))
        });

        let picked_id = candidates.first()?.id.clone();
        if let Some(job) = self.jobs.get_mut(&picked_id) {
            job.active = true;
        }
        Some(picked_id)
    }

    pub fn mark_finished(&mut self, id: &str) {
        self.jobs.remove(id);
    }

    pub fn report_chunk(
        &mut self,
        id: &str,
        completed_chunks: i32,
        chunk_elapsed_ms: i64,
        chunk_audio_ms: i64,
    ) -> Option<ChunkReport> {
        let job = self.jobs.get_mut(id)?;
        job.completed_chunks = completed_chunks.clamp(0, job.total_chunks);
        job.total_elapsed_ms += chunk_elapsed_ms.max(0);
        job.total_audio_ms += chunk_audio_ms.max(0);

        if chunk_elapsed_ms > 0 {
            let c = chunk_elapsed_ms as f64;
            job.ema_chunk_ms = if job.ema_chunk_ms <= 0.0 {
                c
            } else {
                0.35 * c + 0.65 * job.ema_chunk_ms
            };
        }

        let remaining = (job.total_chunks - job.completed_chunks).max(0);
        let eta_ms = if job.ema_chunk_ms > 0.0 {
            (job.ema_chunk_ms * remaining as f64).round() as i64
        } else {
            0
        };
        let rtf = if job.total_audio_ms > 0 {
            job.total_elapsed_ms as f64 / job.total_audio_ms as f64
        } else {
            0.0
        };
        let progress = (job.completed_chunks as f64 / job.total_chunks.max(1) as f64).clamp(0.0, 1.0);

        Some(ChunkReport {
            progress,
            eta_ms,
            rtf,
            remaining_chunks: remaining,
        })
    }

    pub fn active_count(&self) -> usize {
        self.jobs.values().filter(|j| j.active).count()
    }

    pub fn queued_count(&self) -> usize {
        self.jobs
            .values()
            .filter(|j| !j.active && j.control == ControlState::Running)
            .count()
    }

    pub fn paused_count(&self) -> usize {
        self.jobs
            .values()
            .filter(|j| j.control == ControlState::Paused)
            .count()
    }

    pub fn record_retry(&mut self, id: &str) -> i32 {
        if let Some(job) = self.jobs.get_mut(id) {
            job.retry_count += 1;
            job.active = false;
            job.control = ControlState::Running;
            job.retry_count
        } else {
            -1
        }
    }

    pub fn project_id(&self, id: &str) -> Option<&str> {
        self.jobs.get(id).map(|j| j.project_id.as_str())
    }
}

pub fn can_allocate_model(model_size_mb: i32, available_ram_mb: i32) -> bool {
    if available_ram_mb <= 0 || model_size_mb <= 0 {
        return true;
    }
    let estimated_need_mb = (model_size_mb as i64 * 135) / 100 + 128;
    estimated_need_mb <= available_ram_mb as i64
}

pub fn recommend_policy(
    profile_code: i32,
    thermal_status: i32,
    battery_pct: i32,
    is_charging: bool,
    available_ram_mb: i32,
    cpu_cores: i32,
) -> PolicyRecommendation {
    let cores = cpu_cores.clamp(1, 16);

    // Base profile selection:
    // 0 = auto, 1 = batterySaver, 2 = balanced, 3 = performance
    let effective_profile = if profile_code == 0 {
        if !is_charging && (0..=20).contains(&battery_pct) {
            1
        } else if thermal_status >= 3 {
            1
        } else {
            2
        }
    } else {
        profile_code.clamp(1, 3)
    };

    let (mut threads, mut chunk_ms, mut concurrency) = match effective_profile {
        1 => ((cores / 4).max(2).min(3), 20_000, 1),
        3 => (((cores * 3) / 4).max(4).min(6), 30_000, if available_ram_mb >= 6144 { 2 } else { 1 }),
        _ => ((cores / 2).max(2).min(4), 30_000, 1),
    };

    let mut throttled = false;
    let mut reason = "Operating within nominal thermal and memory bounds";

    // Thermal governance overrides (Android PowerManager THERMAL_STATUS_*)
    // 3 = SEVERE, 4+ = CRITICAL / EMERGENCY / SHUTDOWN
    if thermal_status >= 4 {
        threads = 2.min(cores);
        chunk_ms = 15_000;
        concurrency = 1;
        throttled = true;
        reason = "Critical thermal status detected; clamping threads and chunk window";
    } else if thermal_status == 3 {
        threads = threads.min(2).max(1);
        chunk_ms = 20_000;
        concurrency = 1;
        throttled = true;
        reason = "Severe thermal status detected; reducing CPU workload";
    } else if thermal_status == 2 && effective_profile == 3 {
        threads = threads.min(4);
        concurrency = 1;
        throttled = true;
        reason = "Moderate thermal load; capping concurrency to 1";
    } else if available_ram_mb > 0 && available_ram_mb < 1500 {
        threads = threads.min(2).max(1);
        chunk_ms = 20_000;
        concurrency = 1;
        throttled = true;
        reason = "Low available RAM (<1.5 GB); enforcing sequential 20s chunks";
    } else if !is_charging && (0..=15).contains(&battery_pct) {
        threads = threads.min(2).max(1);
        concurrency = 1;
        throttled = true;
        reason = "Low battery (<=15% on battery); conserving power";
    }

    PolicyRecommendation {
        threads,
        chunk_ms,
        max_concurrency: concurrency,
        throttled,
        reason,
    }
}

pub fn retry_backoff_ms(retry_count: i32) -> i64 {
    let shift = retry_count.clamp(0, 6) as u32;
    let ms = 1000i64.saturating_mul(1i64 << shift);
    ms.min(30_000)
}
