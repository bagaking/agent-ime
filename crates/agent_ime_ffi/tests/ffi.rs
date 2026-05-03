use std::ffi::{CStr, CString};
use std::fs;

#[derive(serde::Deserialize)]
struct CandidatePayload {
    template_id: String,
    match_kind: String,
}

#[derive(serde::Deserialize)]
struct UsagePayload {
    entries: Vec<UsageEntryPayload>,
}

#[derive(serde::Deserialize)]
struct UsageEntryPayload {
    template_id: String,
    uses: u64,
    last_used_unix_seconds: u64,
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

#[test]
fn ffi_records_usage_without_storing_input_text() {
    let temp_dir = tempfile::tempdir().expect("temp dir should be created");
    let usage_path = temp_dir.path().join("usage.json");
    let template_path =
        CString::new("../../examples/templates.json").expect("path should not contain nul");
    let usage_path = CString::new(usage_path.to_string_lossy().as_bytes())
        .expect("usage path should not contain nul");
    let engine = unsafe {
        agent_ime_ffi::agent_ime_engine_load_from_files(template_path.as_ptr(), usage_path.as_ptr())
    };
    assert!(!engine.is_null());

    let template_id = CString::new("review_zh").expect("id should not contain nul");
    assert!(unsafe {
        agent_ime_ffi::agent_ime_record_template_usage(engine, template_id.as_ptr())
    });
    assert!(unsafe {
        agent_ime_ffi::agent_ime_record_template_usage(engine, template_id.as_ptr())
    });

    let usage_json = fs::read_to_string(usage_path.to_str().expect("utf-8 path"))
        .expect("usage cache should be saved");
    let usage = serde_json::from_str::<UsagePayload>(&usage_json).expect("valid usage payload");
    assert_eq!(usage.entries.len(), 1);
    assert_eq!(usage.entries[0].template_id, "review_zh");
    assert_eq!(usage.entries[0].uses, 2);
    assert!(usage.entries[0].last_used_unix_seconds > 0);
    assert!(!usage_json.contains("评审"));
    assert!(!usage_json.contains("pingshen"));

    unsafe {
        agent_ime_ffi::agent_ime_engine_free(engine);
    }
}

#[test]
fn ffi_does_not_overwrite_malformed_usage_cache() {
    let temp_dir = tempfile::tempdir().expect("temp dir should be created");
    let usage_path = temp_dir.path().join("usage.json");
    fs::write(&usage_path, "{not json").expect("malformed usage cache should be written");

    let template_path =
        CString::new("../../examples/templates.json").expect("path should not contain nul");
    let usage_path_c = CString::new(usage_path.to_string_lossy().as_bytes())
        .expect("usage path should not contain nul");
    let engine = unsafe {
        agent_ime_ffi::agent_ime_engine_load_from_files(
            template_path.as_ptr(),
            usage_path_c.as_ptr(),
        )
    };
    assert!(!engine.is_null());

    let template_id = CString::new("review_zh").expect("id should not contain nul");
    assert!(!unsafe {
        agent_ime_ffi::agent_ime_record_template_usage(engine, template_id.as_ptr())
    });
    let usage_json = fs::read_to_string(&usage_path).expect("usage cache should still exist");
    assert_eq!(usage_json, "{not json");

    unsafe {
        agent_ime_ffi::agent_ime_engine_free(engine);
    }
}
