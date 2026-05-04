use std::ffi::{CStr, CString};
use std::sync::OnceLock;

#[derive(Debug, serde::Deserialize)]
struct RimeCandidatePayload {
    text: String,
}

#[derive(Debug, serde::Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
enum InputCandidatePayload {
    Original {
        text: String,
    },
    Rime {
        text: String,
        index: usize,
        input: String,
    },
    English {
        text: String,
    },
    Template {
        template_id: String,
    },
}

#[test]
fn rime_smoke_returns_chinese_candidates_for_pinyin() {
    let shared_data_dir =
        CString::new("../../macos/AgentIME/Resources/rime").expect("path should not contain nul");
    let user_data_dir = rime_user_data_dir();
    let schema_id = CString::new("luna_pinyin_simp").expect("schema should not contain nul");
    let input = CString::new("pingshen").expect("input should not contain nul");

    let raw = unsafe {
        agent_ime_ffi::agent_ime_rime_smoke_candidates_json(
            shared_data_dir.as_ptr(),
            user_data_dir.as_ptr(),
            schema_id.as_ptr(),
            input.as_ptr(),
        )
    };
    assert!(!raw.is_null(), "{}", last_error());
    let json = unsafe { CStr::from_ptr(raw) }
        .to_str()
        .expect("candidate json should be utf-8")
        .to_string();
    unsafe {
        agent_ime_ffi::agent_ime_string_free(raw);
    }

    let candidates =
        serde_json::from_str::<Vec<RimeCandidatePayload>>(&json).expect("valid candidates");
    assert!(
        candidates
            .iter()
            .any(|candidate| candidate.text.contains("评审")
                || candidate.text.contains("凭神")
                || candidate.text.contains("平身")
                || candidate.text.contains("评身")),
        "expected pingshen to return plausible Chinese candidates, got {json}"
    );
}

#[test]
fn input_candidates_prefetch_multiple_rime_pages() {
    let temp_dir = tempfile::tempdir().expect("temp dir should be created");
    let template_path =
        CString::new("../../examples/templates.json").expect("path should not contain nul");
    let usage_path = CString::new(
        temp_dir
            .path()
            .join("usage.json")
            .to_string_lossy()
            .as_bytes(),
    )
    .expect("path should not contain nul");
    let shared_data_dir =
        CString::new("../../macos/AgentIME/Resources/rime").expect("path should not contain nul");
    let rime_user_dir = rime_user_data_dir();
    let engine = unsafe {
        agent_ime_ffi::agent_ime_engine_load_from_all(
            template_path.as_ptr(),
            usage_path.as_ptr(),
            shared_data_dir.as_ptr(),
            rime_user_dir.as_ptr(),
        )
    };
    assert!(!engine.is_null(), "{}", last_error());

    let input = CString::new("pingshen").expect("input should not contain nul");
    let raw =
        unsafe { agent_ime_ffi::agent_ime_query_input_candidates_json(engine, input.as_ptr()) };
    assert!(!raw.is_null(), "{}", last_error());
    let json = unsafe { CStr::from_ptr(raw) }
        .to_str()
        .expect("candidate json should be utf-8")
        .to_string();
    unsafe {
        agent_ime_ffi::agent_ime_string_free(raw);
        agent_ime_ffi::agent_ime_engine_free(engine);
    }

    let candidates =
        serde_json::from_str::<Vec<InputCandidatePayload>>(&json).expect("valid candidates");
    let rime_candidates = candidates
        .iter()
        .filter(|candidate| matches!(candidate, InputCandidatePayload::Rime { text, .. } if !text.is_empty()))
        .count();
    assert!(
        rime_candidates > 9,
        "expected more than one visible page of Rime candidates, got {rime_candidates}: {json}"
    );
}

#[test]
fn input_candidates_mix_original_rime_and_template_candidates() {
    let temp_dir = tempfile::tempdir().expect("temp dir should be created");
    let template_path =
        CString::new("../../examples/templates.json").expect("path should not contain nul");
    let usage_path = CString::new(
        temp_dir
            .path()
            .join("usage.json")
            .to_string_lossy()
            .as_bytes(),
    )
    .expect("path should not contain nul");
    let shared_data_dir =
        CString::new("../../macos/AgentIME/Resources/rime").expect("path should not contain nul");
    let rime_user_dir = rime_user_data_dir();
    let engine = unsafe {
        agent_ime_ffi::agent_ime_engine_load_from_all(
            template_path.as_ptr(),
            usage_path.as_ptr(),
            shared_data_dir.as_ptr(),
            rime_user_dir.as_ptr(),
        )
    };
    assert!(!engine.is_null(), "{}", last_error());

    let input = CString::new("pingshen").expect("input should not contain nul");
    let raw =
        unsafe { agent_ime_ffi::agent_ime_query_input_candidates_json(engine, input.as_ptr()) };
    assert!(!raw.is_null(), "{}", last_error());
    let json = unsafe { CStr::from_ptr(raw) }
        .to_str()
        .expect("candidate json should be utf-8")
        .to_string();
    unsafe {
        agent_ime_ffi::agent_ime_string_free(raw);
    }

    let candidates =
        serde_json::from_str::<Vec<InputCandidatePayload>>(&json).expect("valid candidates");
    assert!(
        candidates
            .iter()
            .any(|candidate| matches!(candidate, InputCandidatePayload::Rime { text, .. } if !text.is_empty())),
        "{json}"
    );
    assert!(
        matches!(candidates.first(), Some(InputCandidatePayload::Rime { text, .. }) if !text.is_empty()),
        "{json}"
    );
    assert!(
        candidates
            .iter()
            .any(|candidate| matches!(candidate, InputCandidatePayload::Original { text } if text == "pingshen")),
        "{json}"
    );
    assert!(
        candidates.iter().any(
            |candidate| matches!(candidate, InputCandidatePayload::Template { template_id } if template_id == "review_zh")
        ),
        "{json}"
    );

    let rime_index = candidates
        .iter()
        .find_map(|candidate| match candidate {
            InputCandidatePayload::Rime { index, .. } => Some(*index),
            _ => None,
        })
        .expect("rime candidate should exist");
    let raw_commit = unsafe {
        agent_ime_ffi::agent_ime_select_rime_candidate(engine, input.as_ptr(), rime_index)
    };
    assert!(!raw_commit.is_null(), "{}", last_error());
    let commit = unsafe { CStr::from_ptr(raw_commit) }
        .to_str()
        .expect("commit should be utf-8")
        .to_string();
    unsafe {
        agent_ime_ffi::agent_ime_string_free(raw_commit);
        agent_ime_ffi::agent_ime_engine_free(engine);
    }
    assert!(!commit.is_empty());
    assert_ne!(commit, "pingshen");
}

#[test]
fn input_candidates_support_pinyin_abbreviation() {
    let temp_dir = tempfile::tempdir().expect("temp dir should be created");
    let template_path =
        CString::new("../../examples/templates.json").expect("path should not contain nul");
    let usage_path = CString::new(
        temp_dir
            .path()
            .join("usage.json")
            .to_string_lossy()
            .as_bytes(),
    )
    .expect("path should not contain nul");
    let shared_data_dir =
        CString::new("../../macos/AgentIME/Resources/rime").expect("path should not contain nul");
    let rime_user_dir = rime_user_data_dir();
    let engine = unsafe {
        agent_ime_ffi::agent_ime_engine_load_from_all(
            template_path.as_ptr(),
            usage_path.as_ptr(),
            shared_data_dir.as_ptr(),
            rime_user_dir.as_ptr(),
        )
    };
    assert!(!engine.is_null(), "{}", last_error());

    let input = CString::new("wm").expect("input should not contain nul");
    let raw =
        unsafe { agent_ime_ffi::agent_ime_query_input_candidates_json(engine, input.as_ptr()) };
    assert!(!raw.is_null(), "{}", last_error());
    let json = unsafe { CStr::from_ptr(raw) }
        .to_str()
        .expect("candidate json should be utf-8")
        .to_string();
    unsafe {
        agent_ime_ffi::agent_ime_string_free(raw);
        agent_ime_ffi::agent_ime_engine_free(engine);
    }

    let candidates =
        serde_json::from_str::<Vec<InputCandidatePayload>>(&json).expect("valid candidates");
    assert!(
        candidates
            .iter()
            .any(|candidate| matches!(candidate, InputCandidatePayload::Rime { text, .. } if !text.is_empty())),
        "{json}"
    );
    assert!(
        candidates
            .iter()
            .any(|candidate| matches!(candidate, InputCandidatePayload::Original { text } if text == "wm")),
        "{json}"
    );
}

#[test]
fn english_template_trigger_keeps_original_first() {
    let temp_dir = tempfile::tempdir().expect("temp dir should be created");
    let template_path =
        CString::new("../../examples/templates.json").expect("path should not contain nul");
    let usage_path = CString::new(
        temp_dir
            .path()
            .join("usage.json")
            .to_string_lossy()
            .as_bytes(),
    )
    .expect("path should not contain nul");
    let shared_data_dir =
        CString::new("../../macos/AgentIME/Resources/rime").expect("path should not contain nul");
    let rime_user_dir = rime_user_data_dir();
    let engine = unsafe {
        agent_ime_ffi::agent_ime_engine_load_from_all(
            template_path.as_ptr(),
            usage_path.as_ptr(),
            shared_data_dir.as_ptr(),
            rime_user_dir.as_ptr(),
        )
    };
    assert!(!engine.is_null(), "{}", last_error());

    let input = CString::new("review").expect("input should not contain nul");
    let raw =
        unsafe { agent_ime_ffi::agent_ime_query_input_candidates_json(engine, input.as_ptr()) };
    assert!(!raw.is_null(), "{}", last_error());
    let json = unsafe { CStr::from_ptr(raw) }
        .to_str()
        .expect("candidate json should be utf-8")
        .to_string();
    unsafe {
        agent_ime_ffi::agent_ime_string_free(raw);
        agent_ime_ffi::agent_ime_engine_free(engine);
    }

    let candidates =
        serde_json::from_str::<Vec<InputCandidatePayload>>(&json).expect("valid candidates");
    assert!(
        matches!(candidates.first(), Some(InputCandidatePayload::Original { text }) if text == "review"),
        "{json}"
    );
    assert!(
        candidates
            .iter()
            .any(|candidate| matches!(candidate, InputCandidatePayload::English { text } if text == "review")),
        "{json}"
    );
    assert!(
        candidates.iter().any(
            |candidate| matches!(candidate, InputCandidatePayload::Template { template_id } if template_id == "review")
        ),
        "{json}"
    );
}

#[test]
fn input_candidates_predict_incomplete_pinyin_prefix() {
    let temp_dir = tempfile::tempdir().expect("temp dir should be created");
    let template_path =
        CString::new("../../examples/templates.json").expect("path should not contain nul");
    let usage_path = CString::new(
        temp_dir
            .path()
            .join("usage.json")
            .to_string_lossy()
            .as_bytes(),
    )
    .expect("path should not contain nul");
    let shared_data_dir =
        CString::new("../../macos/AgentIME/Resources/rime").expect("path should not contain nul");
    let rime_user_dir = rime_user_data_dir();
    let engine = unsafe {
        agent_ime_ffi::agent_ime_engine_load_from_all(
            template_path.as_ptr(),
            usage_path.as_ptr(),
            shared_data_dir.as_ptr(),
            rime_user_dir.as_ptr(),
        )
    };
    assert!(!engine.is_null(), "{}", last_error());

    let input = CString::new("cesh").expect("input should not contain nul");
    let raw =
        unsafe { agent_ime_ffi::agent_ime_query_input_candidates_json(engine, input.as_ptr()) };
    assert!(!raw.is_null(), "{}", last_error());
    let json = unsafe { CStr::from_ptr(raw) }
        .to_str()
        .expect("candidate json should be utf-8")
        .to_string();
    unsafe {
        agent_ime_ffi::agent_ime_string_free(raw);
    }

    let candidates =
        serde_json::from_str::<Vec<InputCandidatePayload>>(&json).expect("valid candidates");
    let (query_input, rime_index) = candidates
        .iter()
        .find_map(|candidate| match candidate {
            InputCandidatePayload::Rime { text, index, input } if text.contains("测试") => {
                Some((input.clone(), *index))
            }
            _ => None,
        })
        .unwrap_or_else(|| panic!("expected cesh to predict 测试, got {json}"));
    assert!(
        matches!(query_input.as_str(), "cesh" | "ceshi"),
        "unexpected Rime query input: {query_input}"
    );

    let query_input = CString::new(query_input).expect("query input should not contain nul");
    let raw_commit = unsafe {
        agent_ime_ffi::agent_ime_select_rime_candidate(engine, query_input.as_ptr(), rime_index)
    };
    assert!(!raw_commit.is_null(), "{}", last_error());
    let commit = unsafe { CStr::from_ptr(raw_commit) }
        .to_str()
        .expect("commit should be utf-8")
        .to_string();
    unsafe {
        agent_ime_ffi::agent_ime_string_free(raw_commit);
        agent_ime_ffi::agent_ime_engine_free(engine);
    }
    assert!(
        commit.contains("测试"),
        "expected 测试 commit, got {commit}"
    );
}

#[test]
fn input_candidates_predict_single_letter_pinyin_tail() {
    assert_predicted_rime_candidate("wom", "我们");
    assert_predicted_rime_candidate("zhex", "这些");
}

fn assert_predicted_rime_candidate(input: &str, expected_text: &str) {
    let temp_dir = tempfile::tempdir().expect("temp dir should be created");
    let template_path =
        CString::new("../../examples/templates.json").expect("path should not contain nul");
    let usage_path = CString::new(
        temp_dir
            .path()
            .join("usage.json")
            .to_string_lossy()
            .as_bytes(),
    )
    .expect("path should not contain nul");
    let shared_data_dir =
        CString::new("../../macos/AgentIME/Resources/rime").expect("path should not contain nul");
    let rime_user_dir = rime_user_data_dir();
    let engine = unsafe {
        agent_ime_ffi::agent_ime_engine_load_from_all(
            template_path.as_ptr(),
            usage_path.as_ptr(),
            shared_data_dir.as_ptr(),
            rime_user_dir.as_ptr(),
        )
    };
    assert!(!engine.is_null(), "{}", last_error());

    let input = CString::new(input).expect("input should not contain nul");
    let raw =
        unsafe { agent_ime_ffi::agent_ime_query_input_candidates_json(engine, input.as_ptr()) };
    assert!(!raw.is_null(), "{}", last_error());
    let json = unsafe { CStr::from_ptr(raw) }
        .to_str()
        .expect("candidate json should be utf-8")
        .to_string();
    unsafe {
        agent_ime_ffi::agent_ime_string_free(raw);
        agent_ime_ffi::agent_ime_engine_free(engine);
    }

    let candidates =
        serde_json::from_str::<Vec<InputCandidatePayload>>(&json).expect("valid candidates");
    assert!(
        candidates
            .iter()
            .any(|candidate| matches!(candidate, InputCandidatePayload::Rime { text, .. } if text.contains(expected_text))),
        "expected {expected_text} candidate, got {json}"
    );
}

fn last_error() -> String {
    let raw = agent_ime_ffi::agent_ime_last_error_message();
    if raw.is_null() {
        return "no error".to_string();
    }

    let message = unsafe { CStr::from_ptr(raw) }
        .to_string_lossy()
        .into_owned();
    unsafe {
        agent_ime_ffi::agent_ime_string_free(raw);
    }
    message
}

fn rime_user_data_dir() -> &'static CString {
    static RIME_USER_DATA_DIR: OnceLock<CString> = OnceLock::new();
    RIME_USER_DATA_DIR.get_or_init(|| {
        let temp_dir = tempfile::Builder::new()
            .prefix("agent-ime-rime-")
            .tempdir()
            .expect("temp dir should be created")
            .keep();
        CString::new(temp_dir.to_string_lossy().as_bytes()).expect("path should not contain nul")
    })
}
