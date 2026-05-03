use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::ptr;

use agent_ime_core::{Engine, TemplateId};

pub struct AgentImeEngine {
    inner: Engine,
}

#[unsafe(no_mangle)]
pub extern "C" fn agent_ime_engine_load_from_file(path: *const c_char) -> *mut AgentImeEngine {
    let Some(path) = string_from_c(path) else {
        return ptr::null_mut();
    };

    match Engine::from_json_file(path) {
        Ok(inner) => Box::into_raw(Box::new(AgentImeEngine { inner })),
        Err(_) => ptr::null_mut(),
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn agent_ime_engine_free(engine: *mut AgentImeEngine) {
    if engine.is_null() {
        return;
    }

    unsafe {
        drop(Box::from_raw(engine));
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn agent_ime_query_candidates_json(
    engine: *const AgentImeEngine,
    input: *const c_char,
) -> *mut c_char {
    let Some(engine) = engine_from_ptr(engine) else {
        return ptr::null_mut();
    };
    let Some(input) = string_from_c(input) else {
        return ptr::null_mut();
    };

    let candidates = engine.inner.candidates(&input);
    let json = match serde_json::to_string(
        &candidates
            .iter()
            .map(|candidate| CandidateDto {
                template_id: candidate.template_id.as_str().to_string(),
                title: candidate.title.clone(),
                trigger: candidate.trigger.clone(),
                preview: candidate.preview.clone(),
                score: candidate.score,
            })
            .collect::<Vec<_>>(),
    ) {
        Ok(json) => json,
        Err(_) => return ptr::null_mut(),
    };

    string_to_c(json)
}

#[unsafe(no_mangle)]
pub extern "C" fn agent_ime_expand_template(
    engine: *const AgentImeEngine,
    template_id: *const c_char,
) -> *mut c_char {
    let Some(engine) = engine_from_ptr(engine) else {
        return ptr::null_mut();
    };
    let Some(template_id) = string_from_c(template_id) else {
        return ptr::null_mut();
    };

    match engine.inner.expand(&TemplateId::new(template_id)) {
        Ok(expanded) => string_to_c(expanded),
        Err(_) => ptr::null_mut(),
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn agent_ime_string_free(value: *mut c_char) {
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

#[derive(serde::Serialize)]
struct CandidateDto {
    template_id: String,
    title: String,
    trigger: String,
    preview: String,
    score: i64,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn null_inputs_are_safe() {
        assert!(agent_ime_engine_load_from_file(ptr::null()).is_null());
        assert!(agent_ime_query_candidates_json(ptr::null(), ptr::null()).is_null());
        assert!(agent_ime_expand_template(ptr::null(), ptr::null()).is_null());
        agent_ime_engine_free(ptr::null_mut());
        agent_ime_string_free(ptr::null_mut());
    }
}
