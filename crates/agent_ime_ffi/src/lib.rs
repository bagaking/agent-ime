use std::cell::RefCell;
use std::ffi::{CStr, CString};
use std::fs::OpenOptions;
use std::io;
use std::os::raw::c_char;
use std::path::Path;
use std::ptr;

use agent_ime_core::{CandidateWire, Engine, TemplateId, UsageCache};
use fs2::FileExt;

pub struct AgentImeEngine {
    inner: Engine,
    usage_path: Option<String>,
}

thread_local! {
    static LAST_ERROR: RefCell<Option<String>> = const { RefCell::new(None) };
}

/// # Safety
///
/// `path` must be a valid, NUL-terminated UTF-8 C string for the duration of
/// this call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn agent_ime_engine_load_from_file(
    path: *const c_char,
) -> *mut AgentImeEngine {
    unsafe { agent_ime_engine_load_from_files(path, ptr::null()) }
}

/// # Safety
///
/// `template_path` must be a valid, NUL-terminated UTF-8 C string for the
/// duration of this call. `usage_path` may be null, or it must be a valid,
/// NUL-terminated UTF-8 C string for the duration of this call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn agent_ime_engine_load_from_files(
    template_path: *const c_char,
    usage_path: *const c_char,
) -> *mut AgentImeEngine {
    let Some(template_path) = string_from_c(template_path) else {
        set_last_error("template config path was null or invalid UTF-8");
        return ptr::null_mut();
    };
    let usage_path = if usage_path.is_null() {
        None
    } else {
        let Some(path) = string_from_c(usage_path) else {
            set_last_error("usage cache path was invalid UTF-8");
            return ptr::null_mut();
        };
        Some(path)
    };

    match Engine::from_json_file(template_path) {
        Ok(inner) => {
            clear_last_error();
            Box::into_raw(Box::new(AgentImeEngine { inner, usage_path }))
        }
        Err(error) => {
            set_last_error(error.to_string());
            ptr::null_mut()
        }
    }
}

/// # Safety
///
/// `engine` must be null or a pointer previously returned by
/// `agent_ime_engine_load_from_file` that has not already been freed.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn agent_ime_engine_free(engine: *mut AgentImeEngine) {
    if engine.is_null() {
        return;
    }

    unsafe {
        drop(Box::from_raw(engine));
    }
}

/// # Safety
///
/// `engine` must be a valid engine pointer returned by this library. `input`
/// must be a valid, NUL-terminated UTF-8 C string for the duration of this call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn agent_ime_query_candidates_json(
    engine: *const AgentImeEngine,
    input: *const c_char,
) -> *mut c_char {
    let Some(engine) = engine_from_ptr(engine) else {
        set_last_error("engine pointer was null");
        return ptr::null_mut();
    };
    let Some(input) = string_from_c(input) else {
        set_last_error("candidate query input was null or invalid UTF-8");
        return ptr::null_mut();
    };

    let candidates = engine.candidates(&input);
    let wire_candidates = candidates
        .iter()
        .map(CandidateWire::from)
        .collect::<Vec<_>>();
    let json = match serde_json::to_string(&wire_candidates) {
        Ok(json) => json,
        Err(error) => {
            set_last_error(error.to_string());
            return ptr::null_mut();
        }
    };

    clear_last_error();
    string_to_c(json)
}

/// # Safety
///
/// `engine` must be a valid engine pointer returned by this library.
/// `template_id` must be a valid, NUL-terminated UTF-8 C string for the
/// duration of this call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn agent_ime_record_template_usage(
    engine: *const AgentImeEngine,
    template_id: *const c_char,
) -> bool {
    let Some(engine) = engine_from_ptr(engine) else {
        set_last_error("engine pointer was null");
        return false;
    };
    let Some(template_id) = string_from_c(template_id) else {
        set_last_error("template id was null or invalid UTF-8");
        return false;
    };

    if engine
        .inner
        .template(&TemplateId::new(&template_id))
        .is_none()
    {
        set_last_error(format!("unknown template id `{template_id}`"));
        return false;
    }

    let Some(usage_path) = &engine.usage_path else {
        clear_last_error();
        return true;
    };

    match record_usage_locked(usage_path, &TemplateId::new(template_id)) {
        Ok(()) => {
            clear_last_error();
            true
        }
        Err(error) => {
            set_last_error(error.to_string());
            false
        }
    }
}

/// # Safety
///
/// `engine` must be a valid engine pointer returned by this library.
/// `template_id` must be a valid, NUL-terminated UTF-8 C string for the
/// duration of this call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn agent_ime_expand_template(
    engine: *const AgentImeEngine,
    template_id: *const c_char,
) -> *mut c_char {
    let Some(engine) = engine_from_ptr(engine) else {
        set_last_error("engine pointer was null");
        return ptr::null_mut();
    };
    let Some(template_id) = string_from_c(template_id) else {
        set_last_error("template id was null or invalid UTF-8");
        return ptr::null_mut();
    };

    match engine.inner.expand(&TemplateId::new(template_id)) {
        Ok(expanded) => {
            clear_last_error();
            string_to_c(expanded)
        }
        Err(error) => {
            set_last_error(error.to_string());
            ptr::null_mut()
        }
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn agent_ime_last_error_message() -> *mut c_char {
    LAST_ERROR.with(|last_error| match last_error.borrow().as_ref() {
        Some(message) => string_to_c(message.clone()),
        None => ptr::null_mut(),
    })
}

/// # Safety
///
/// `value` must be null or a string pointer returned by this library that has
/// not already been freed.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn agent_ime_string_free(value: *mut c_char) {
    if value.is_null() {
        return;
    }

    unsafe {
        drop(CString::from_raw(value));
    }
}

fn engine_from_ptr<'a>(engine: *const AgentImeEngine) -> Option<&'a AgentImeEngine> {
    if engine.is_null() {
        return None;
    }

    Some(unsafe { &*engine })
}

fn string_from_c(value: *const c_char) -> Option<String> {
    if value.is_null() {
        return None;
    }

    unsafe { CStr::from_ptr(value) }
        .to_str()
        .ok()
        .map(ToOwned::to_owned)
}

fn string_to_c(value: String) -> *mut c_char {
    match CString::new(value) {
        Ok(value) => value.into_raw(),
        Err(_) => ptr::null_mut(),
    }
}

fn set_last_error(message: impl Into<String>) {
    LAST_ERROR.with(|last_error| {
        *last_error.borrow_mut() = Some(message.into());
    });
}

fn clear_last_error() {
    LAST_ERROR.with(|last_error| {
        *last_error.borrow_mut() = None;
    });
}

impl AgentImeEngine {
    fn candidates(&self, input: &str) -> Vec<agent_ime_core::Candidate> {
        let Some(usage_path) = &self.usage_path else {
            return self.inner.candidates(input);
        };

        let usage_cache = load_usage_cache_for_query(usage_path);
        self.inner.candidates_with_usage(input, &usage_cache)
    }
}

fn load_usage_cache_for_query(path: &str) -> UsageCache {
    // Candidate ranking treats a missing or malformed usage cache as no history.
    // The write path uses load_usage_cache_for_record so corruption is not overwritten.
    UsageCache::from_json_file(path).unwrap_or_default()
}

fn record_usage_locked(
    path: &str,
    template_id: &TemplateId,
) -> Result<(), agent_ime_core::EngineError> {
    let lock = UsageCacheLock::acquire(path)?;
    let mut usage_cache = load_usage_cache_for_record(path)?;
    usage_cache.record(template_id);
    let result = usage_cache.save_json_file(path);
    drop(lock);
    result
}

fn load_usage_cache_for_record(path: &str) -> Result<UsageCache, agent_ime_core::EngineError> {
    match UsageCache::from_json_file(path) {
        Ok(cache) => Ok(cache),
        Err(agent_ime_core::EngineError::ReadConfig(error))
            if error.kind() == io::ErrorKind::NotFound =>
        {
            Ok(UsageCache::default())
        }
        Err(error) => Err(error),
    }
}

struct UsageCacheLock {
    file: std::fs::File,
}

impl UsageCacheLock {
    fn acquire(usage_path: &str) -> std::io::Result<Self> {
        let lock_path = Path::new(usage_path).with_extension("json.lock");
        if let Some(parent) = lock_path.parent() {
            std::fs::create_dir_all(parent)?;
        }
        let file = OpenOptions::new()
            .read(true)
            .write(true)
            .create(true)
            .truncate(false)
            .open(lock_path)?;
        file.lock_exclusive()?;
        Ok(Self { file })
    }
}

impl Drop for UsageCacheLock {
    fn drop(&mut self) {
        let _ = FileExt::unlock(&self.file);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn null_inputs_are_safe() {
        unsafe {
            assert!(agent_ime_engine_load_from_file(ptr::null()).is_null());
            assert!(agent_ime_query_candidates_json(ptr::null(), ptr::null()).is_null());
            assert!(agent_ime_expand_template(ptr::null(), ptr::null()).is_null());
            agent_ime_engine_free(ptr::null_mut());
            agent_ime_string_free(ptr::null_mut());
        }
    }
}
