mod scheduler;
mod sha256;

use std::ffi::{CStr, CString};
use std::os::raw::{c_char, c_int};
use std::path::Path;
use std::sync::{Mutex, OnceLock};

use scheduler::{can_allocate_model, recommend_policy, retry_backoff_ms, ControlState, SchedulerState};
use sha256::sha256_file_hex;

static SCHEDULER: OnceLock<Mutex<SchedulerState>> = OnceLock::new();

fn state() -> &'static Mutex<SchedulerState> {
    SCHEDULER.get_or_init(|| Mutex::new(SchedulerState::default()))
}

unsafe fn cstr_to_string(ptr: *const c_char) -> Option<String> {
    if ptr.is_null() {
        return None;
    }
    CStr::from_ptr(ptr).to_str().ok().map(|s| s.to_owned())
}

fn into_c_string(s: String) -> *mut c_char {
    CString::new(s)
        .map(|cs| cs.into_raw())
        .unwrap_or(std::ptr::null_mut())
}

#[no_mangle]
pub extern "C" fn rust_sched_init() -> c_int {
    let _ = state();
    0
}

#[no_mangle]
pub extern "C" fn rust_sched_enqueue(
    id: *const c_char,
    project_id: *const c_char,
    priority: i32,
    total_chunks: i32,
    model_size_mb: i32,
    created_ms: i64,
) -> c_int {
    let Some(id_str) = (unsafe { cstr_to_string(id) }) else {
        return 1;
    };
    let proj_str = unsafe { cstr_to_string(project_id) }.unwrap_or_default();
    if let Ok(mut guard) = state().lock() {
        guard.enqueue(id_str, proj_str, priority, total_chunks, model_size_mb, created_ms);
        0
    } else {
        2
    }
}

#[no_mangle]
pub extern "C" fn rust_sched_remove(id: *const c_char) -> c_int {
    let Some(id_str) = (unsafe { cstr_to_string(id) }) else {
        return 1;
    };
    if let Ok(mut guard) = state().lock() {
        if guard.remove(&id_str) { 0 } else { 1 }
    } else {
        2
    }
}

#[no_mangle]
pub extern "C" fn rust_sched_reorder(id: *const c_char, new_priority: i32) -> c_int {
    let Some(id_str) = (unsafe { cstr_to_string(id) }) else {
        return 1;
    };
    if let Ok(mut guard) = state().lock() {
        if guard.reorder(&id_str, new_priority) { 0 } else { 1 }
    } else {
        2
    }
}

#[no_mangle]
pub extern "C" fn rust_sched_next_job(max_concurrency: i32) -> *mut c_char {
    if let Ok(mut guard) = state().lock() {
        if let Some(id) = guard.next_job(max_concurrency) {
            return into_c_string(id);
        }
    }
    std::ptr::null_mut()
}

#[no_mangle]
pub extern "C" fn rust_sched_mark_finished(id: *const c_char) -> c_int {
    let Some(id_str) = (unsafe { cstr_to_string(id) }) else {
        return 1;
    };
    if let Ok(mut guard) = state().lock() {
        guard.mark_finished(&id_str);
        0
    } else {
        2
    }
}

#[no_mangle]
pub extern "C" fn rust_sched_pause(id: *const c_char) -> c_int {
    let Some(id_str) = (unsafe { cstr_to_string(id) }) else {
        return 1;
    };
    if let Ok(mut guard) = state().lock() {
        if guard.set_control(&id_str, ControlState::Paused) { 0 } else { 1 }
    } else {
        2
    }
}

#[no_mangle]
pub extern "C" fn rust_sched_resume(id: *const c_char) -> c_int {
    let Some(id_str) = (unsafe { cstr_to_string(id) }) else {
        return 1;
    };
    if let Ok(mut guard) = state().lock() {
        if guard.set_control(&id_str, ControlState::Running) { 0 } else { 1 }
    } else {
        2
    }
}

#[no_mangle]
pub extern "C" fn rust_sched_cancel(id: *const c_char) -> c_int {
    let Some(id_str) = (unsafe { cstr_to_string(id) }) else {
        return 1;
    };
    if let Ok(mut guard) = state().lock() {
        if guard.set_control(&id_str, ControlState::Cancelled) { 0 } else { 1 }
    } else {
        2
    }
}

#[no_mangle]
pub extern "C" fn rust_sched_get_control_state(id: *const c_char) -> i32 {
    let Some(id_str) = (unsafe { cstr_to_string(id) }) else {
        return -1;
    };
    if let Ok(guard) = state().lock() {
        guard.get_control(&id_str)
    } else {
        -1
    }
}

#[no_mangle]
pub extern "C" fn rust_sched_report_chunk(
    id: *const c_char,
    completed_chunks: i32,
    chunk_elapsed_ms: i64,
    chunk_audio_ms: i64,
) -> *mut c_char {
    let Some(id_str) = (unsafe { cstr_to_string(id) }) else {
        return std::ptr::null_mut();
    };
    if let Ok(mut guard) = state().lock() {
        if let Some(rep) = guard.report_chunk(&id_str, completed_chunks, chunk_elapsed_ms, chunk_audio_ms) {
            let json = format!(
                "{{\"progress\":{:.6},\"eta_ms\":{},\"rtf\":{:.4},\"remaining_chunks\":{}}}",
                rep.progress, rep.eta_ms, rep.rtf, rep.remaining_chunks
            );
            return into_c_string(json);
        }
    }
    std::ptr::null_mut()
}

#[no_mangle]
pub extern "C" fn rust_sched_recommend_policy(
    profile_code: i32,
    thermal_status: i32,
    battery_pct: i32,
    is_charging: i32,
    available_ram_mb: i32,
    cpu_cores: i32,
) -> *mut c_char {
    let pol = recommend_policy(
        profile_code,
        thermal_status,
        battery_pct,
        is_charging != 0,
        available_ram_mb,
        cpu_cores,
    );
    let json = format!(
        "{{\"threads\":{},\"chunk_ms\":{},\"max_concurrency\":{},\"throttled\":{},\"reason\":\"{}\"}}",
        pol.threads, pol.chunk_ms, pol.max_concurrency, pol.throttled, pol.reason
    );
    into_c_string(json)
}

#[no_mangle]
pub extern "C" fn rust_sched_retry_backoff_ms(retry_count: i32) -> i64 {
    retry_backoff_ms(retry_count)
}

#[no_mangle]
pub extern "C" fn rust_sched_project_id(id: *const c_char) -> *mut c_char {
    let Some(id_str) = (unsafe { cstr_to_string(id) }) else {
        return std::ptr::null_mut();
    };
    if let Ok(guard) = state().lock() {
        if let Some(pid) = guard.project_id(&id_str) {
            return into_c_string(pid.to_string());
        }
    }
    std::ptr::null_mut()
}

#[no_mangle]
pub extern "C" fn rust_sched_record_retry(id: *const c_char) -> i32 {
    let Some(id_str) = (unsafe { cstr_to_string(id) }) else {
        return -1;
    };
    if let Ok(mut guard) = state().lock() {
        guard.record_retry(&id_str)
    } else {
        -1
    }
}

#[no_mangle]
pub extern "C" fn rust_sched_can_allocate_model(model_size_mb: i32, available_ram_mb: i32) -> i32 {
    if can_allocate_model(model_size_mb, available_ram_mb) {
        1
    } else {
        0
    }
}

#[no_mangle]
pub extern "C" fn rust_sched_stats_json() -> *mut c_char {
    if let Ok(guard) = state().lock() {
        let json = format!(
            "{{\"active\":{},\"queued\":{},\"paused\":{}}}",
            guard.active_count(),
            guard.queued_count(),
            guard.paused_count()
        );
        into_c_string(json)
    } else {
        into_c_string("{\"active\":0,\"queued\":0,\"paused\":0}".to_string())
    }
}

/// Returns:
///  0 = hash matches expected_hex
///  1 = hash mismatch
///  2 = file/IO error or invalid arguments
#[no_mangle]
pub extern "C" fn rust_sched_verify_sha256(
    file_path: *const c_char,
    expected_hex: *const c_char,
) -> c_int {
    let Some(path_str) = (unsafe { cstr_to_string(file_path) }) else {
        return 2;
    };
    let Some(expected) = (unsafe { cstr_to_string(expected_hex) }) else {
        return 2;
    };
    match sha256_file_hex(Path::new(&path_str)) {
        Ok(actual) => {
            if actual.eq_ignore_ascii_case(expected.trim()) {
                0
            } else {
                1
            }
        }
        Err(_) => 2,
    }
}

#[no_mangle]
pub extern "C" fn rust_sched_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        unsafe {
            let _ = CString::from_raw(ptr);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::scheduler::{
        can_allocate_model, recommend_policy, retry_backoff_ms, ControlState, SchedulerState,
    };
    use super::sha256::{sha256_file_hex, Sha256};
    use std::io::Write;

    #[test]
    fn test_priority_and_concurrency() {
        let mut sched = SchedulerState::default();
        sched.enqueue("j1".into(), "p1".into(), 100, 4, 150, 1000);
        sched.enqueue("j2".into(), "p2".into(), 10, 4, 150, 2000);
        assert_eq!(sched.next_job(1).as_deref(), Some("j2"));
        assert_eq!(sched.next_job(1), None);
        sched.mark_finished("j2");
        assert_eq!(sched.next_job(1).as_deref(), Some("j1"));
    }

    #[test]
    fn test_pause_resume_cancel() {
        let mut sched = SchedulerState::default();
        sched.enqueue("j1".into(), "p1".into(), 50, 3, 140, 100);
        assert_eq!(sched.get_control("j1"), ControlState::Running as i32);
        assert!(sched.set_control("j1", ControlState::Paused));
        assert_eq!(sched.get_control("j1"), ControlState::Paused as i32);
        assert_eq!(sched.next_job(1), None);
        assert!(sched.set_control("j1", ControlState::Running));
        assert_eq!(sched.next_job(1).as_deref(), Some("j1"));
        assert!(sched.set_control("j1", ControlState::Cancelled));
        assert_eq!(sched.get_control("j1"), ControlState::Cancelled as i32);
    }

    #[test]
    fn test_chunk_ema_eta_and_rtf() {
        let mut sched = SchedulerState::default();
        sched.enqueue("j1".into(), "p1".into(), 50, 4, 140, 100);
        let r1 = sched.report_chunk("j1", 1, 10_000, 30_000).unwrap();
        assert!((r1.progress - 0.25).abs() < 1e-6);
        assert_eq!(r1.eta_ms, 30_000);
        assert!((r1.rtf - (1.0 / 3.0)).abs() < 1e-4);

        let r2 = sched.report_chunk("j1", 2, 12_000, 30_000).unwrap();
        assert!((r2.progress - 0.5).abs() < 1e-6);
        assert_eq!(r2.remaining_chunks, 2);
        assert!(r2.eta_ms > 20_000 && r2.eta_ms < 24_000);
    }

    #[test]
    fn test_thermal_policy_throttling() {
        let severe = recommend_policy(3, 3, 80, false, 6000, 8);
        assert!(severe.throttled);
        assert!(severe.threads <= 2);
        assert_eq!(severe.max_concurrency, 1);

        let cool_perf = recommend_policy(3, 0, 90, true, 8192, 8);
        assert!(!cool_perf.throttled);
        assert_eq!(cool_perf.max_concurrency, 2);
        assert!(cool_perf.threads >= 4);
    }

    #[test]
    fn test_sha256_vectors_and_file() {
        let mut h = Sha256::new();
        h.update(b"abc");
        let digest = h.finalize();
        let hex: String = digest.iter().map(|b| format!("{:02x}", b)).collect();
        assert_eq!(
            hex,
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        );

        let tmp = std::env::temp_dir().join("ai_sub_rust_sha256_test.bin");
        {
            let mut f = std::fs::File::create(&tmp).unwrap();
            f.write_all(b"abc").unwrap();
        }
        let fhex = sha256_file_hex(&tmp).unwrap();
        let _ = std::fs::remove_file(&tmp);
        assert_eq!(fhex, hex);
        assert_eq!(retry_backoff_ms(0), 1000);
        assert_eq!(retry_backoff_ms(10), 30_000);
    }

    #[test]
    fn test_retry_tracking_and_memory_guard() {
        let mut sched = SchedulerState::default();
        sched.enqueue("j9".into(), "proj9".into(), 10, 5, 500, 123);
        assert_eq!(sched.project_id("j9"), Some("proj9"));
        assert_eq!(sched.record_retry("j9"), 1);
        assert_eq!(sched.record_retry("j9"), 2);
        assert_eq!(sched.record_retry("missing"), -1);

        assert!(can_allocate_model(150, 1024));
        assert!(!can_allocate_model(1500, 1024));
    }
}
