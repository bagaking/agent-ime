use std::ffi::{CStr, CString};

#[test]
fn ffi_loads_queries_and_expands_templates() {
    let path = CString::new("../../examples/templates.json").expect("path should not contain nul");
    let engine = agent_ime_ffi::agent_ime_engine_load_from_file(path.as_ptr());
    assert!(!engine.is_null());

    let input = CString::new("revie").expect("input should not contain nul");
    let candidates = agent_ime_ffi::agent_ime_query_candidates_json(engine, input.as_ptr());
    assert!(!candidates.is_null());
    let candidates_json = unsafe { CStr::from_ptr(candidates) }
        .to_str()
        .expect("candidate json should be utf-8")
        .to_string();
    assert!(candidates_json.contains("\"template_id\":\"review\""));
    agent_ime_ffi::agent_ime_string_free(candidates);

    let template_id = CString::new("review").expect("id should not contain nul");
    let expanded = agent_ime_ffi::agent_ime_expand_template(engine, template_id.as_ptr());
    assert!(!expanded.is_null());
    let expanded_text = unsafe { CStr::from_ptr(expanded) }
        .to_str()
        .expect("expanded text should be utf-8")
        .to_string();
    assert!(expanded_text.contains("parallel review"));
    agent_ime_ffi::agent_ime_string_free(expanded);

    agent_ime_ffi::agent_ime_engine_free(engine);
}
