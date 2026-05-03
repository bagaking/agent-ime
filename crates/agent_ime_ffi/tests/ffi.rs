use std::ffi::{CStr, CString};

#[derive(serde::Deserialize)]
struct CandidatePayload {
    template_id: String,
    match_kind: String,
}

#[test]
fn ffi_loads_queries_and_expands_templates() {
    let path = CString::new("../../examples/templates.json").expect("path should not contain nul");
    let engine = unsafe { agent_ime_ffi::agent_ime_engine_load_from_file(path.as_ptr()) };
    assert!(!engine.is_null());

    let input = CString::new("revie").expect("input should not contain nul");
    let candidates =
        unsafe { agent_ime_ffi::agent_ime_query_candidates_json(engine, input.as_ptr()) };
    assert!(!candidates.is_null());
    let candidates_json = unsafe { CStr::from_ptr(candidates) }
        .to_str()
        .expect("candidate json should be utf-8")
        .to_string();
    let decoded =
        serde_json::from_str::<Vec<CandidatePayload>>(&candidates_json).expect("valid candidates");
    assert_eq!(decoded[0].template_id, "review");
    assert_eq!(decoded[0].match_kind, "prefix_trigger");
    unsafe {
        agent_ime_ffi::agent_ime_string_free(candidates);
    }

    let template_id = CString::new("review").expect("id should not contain nul");
    let expanded =
        unsafe { agent_ime_ffi::agent_ime_expand_template(engine, template_id.as_ptr()) };
    assert!(!expanded.is_null());
    let expanded_text = unsafe { CStr::from_ptr(expanded) }
        .to_str()
        .expect("expanded text should be utf-8")
        .to_string();
    assert!(expanded_text.contains("parallel review"));
    unsafe {
        agent_ime_ffi::agent_ime_string_free(expanded);
    }

    unsafe {
        agent_ime_ffi::agent_ime_engine_free(engine);
    }
}

#[test]
fn ffi_reports_load_errors() {
    let path = CString::new("/no/such/templates.json").expect("path should not contain nul");
    let engine = unsafe { agent_ime_ffi::agent_ime_engine_load_from_file(path.as_ptr()) };
    assert!(engine.is_null());

    let error = agent_ime_ffi::agent_ime_last_error_message();
    assert!(!error.is_null());
    let error_text = unsafe { CStr::from_ptr(error) }
        .to_str()
        .expect("error should be utf-8")
        .to_string();
    assert!(error_text.contains("failed to read template config"));
    unsafe {
        agent_ime_ffi::agent_ime_string_free(error);
    }
}
