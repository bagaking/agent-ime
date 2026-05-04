use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::path::Path;

#[derive(Debug, Clone, PartialEq, Eq, serde::Serialize)]
pub struct RimeCandidateWire {
    pub text: String,
    pub comment: String,
    pub index: usize,
    pub input: String,
}

#[derive(Debug, Clone, PartialEq, Eq, serde::Serialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum InputCandidateWire {
    Original {
        text: String,
    },
    Rime {
        text: String,
        comment: String,
        index: usize,
        input: String,
    },
    English {
        text: String,
    },
    Template {
        template_id: String,
        title: String,
        trigger: String,
        preview: String,
        score: i64,
        match_kind: agent_ime_core::MatchKindWire,
    },
}

pub struct RimeEngine {
    inner: *mut NativeRimeEngine,
}

impl RimeEngine {
    pub fn new(
        shared_data_dir: impl AsRef<Path>,
        user_data_dir: impl AsRef<Path>,
        schema_id: &str,
    ) -> Result<Self, String> {
        let shared_data_dir = path_to_c_string(shared_data_dir)?;
        let user_data_dir = path_to_c_string(user_data_dir)?;
        let schema_id = CString::new(schema_id).map_err(|_| "schema id contained NUL byte")?;
        let mut error = ErrorBuffer::default();
        let inner = unsafe {
            agent_ime_rime_engine_create(
                shared_data_dir.as_ptr(),
                user_data_dir.as_ptr(),
                schema_id.as_ptr(),
                error.as_mut_ptr(),
                error.len(),
            )
        };

        if inner.is_null() {
            return Err(error.message("rime engine creation failed"));
        }

        Ok(Self { inner })
    }

    pub fn candidates(
        &mut self,
        input: &str,
        limit: usize,
    ) -> Result<Vec<RimeCandidateWire>, String> {
        if input.trim().is_empty() {
            return Ok(Vec::new());
        }

        let query = input.to_string();
        let input = CString::new(input).map_err(|_| "rime input contained NUL byte")?;
        let mut error = ErrorBuffer::default();
        let raw = unsafe {
            agent_ime_rime_engine_candidates(
                self.inner,
                input.as_ptr(),
                limit,
                error.as_mut_ptr(),
                error.len(),
            )
        };

        if raw.candidates.is_null() && raw.count > 0 {
            return Err(error.message("rime candidate query failed"));
        }
        if !raw.ok {
            return Err(error.message("rime candidate query failed"));
        }

        let candidates = unsafe { native_candidates_to_vec(raw, &query) };
        unsafe {
            agent_ime_rime_candidate_list_free(raw);
        }
        Ok(candidates)
    }

    pub fn select(&mut self, input: &str, index: usize) -> Result<String, String> {
        let input = CString::new(input).map_err(|_| "rime input contained NUL byte")?;
        let mut error = ErrorBuffer::default();
        let raw = unsafe {
            agent_ime_rime_engine_select(
                self.inner,
                input.as_ptr(),
                index,
                error.as_mut_ptr(),
                error.len(),
            )
        };

        if raw.is_null() {
            return Err(error.message("rime candidate selection failed"));
        }

        let value = unsafe { CStr::from_ptr(raw) }
            .to_string_lossy()
            .into_owned();
        unsafe {
            agent_ime_rime_string_free(raw);
        }
        Ok(value)
    }
}

impl From<&agent_ime_core::Candidate> for InputCandidateWire {
    fn from(candidate: &agent_ime_core::Candidate) -> Self {
        Self::Template {
            template_id: candidate.template_id.as_str().to_string(),
            title: candidate.title.clone(),
            trigger: candidate.trigger.clone(),
            preview: candidate.preview.clone(),
            score: candidate.score,
            match_kind: candidate.match_kind.into(),
        }
    }
}

impl Drop for RimeEngine {
    fn drop(&mut self) {
        unsafe {
            agent_ime_rime_engine_free(self.inner);
        }
    }
}

unsafe impl Send for RimeEngine {}

#[repr(C)]
struct NativeRimeEngine {
    _private: [u8; 0],
}

#[repr(C)]
#[derive(Clone, Copy)]
struct NativeRimeCandidate {
    text: *mut c_char,
    comment: *mut c_char,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct NativeRimeCandidateList {
    count: usize,
    candidates: *mut NativeRimeCandidate,
    ok: bool,
}

unsafe extern "C" {
    fn agent_ime_rime_engine_create(
        shared_data_dir: *const c_char,
        user_data_dir: *const c_char,
        schema_id: *const c_char,
        error: *mut c_char,
        error_len: usize,
    ) -> *mut NativeRimeEngine;
    fn agent_ime_rime_engine_free(engine: *mut NativeRimeEngine);
    fn agent_ime_rime_engine_candidates(
        engine: *mut NativeRimeEngine,
        input: *const c_char,
        limit: usize,
        error: *mut c_char,
        error_len: usize,
    ) -> NativeRimeCandidateList;
    fn agent_ime_rime_engine_select(
        engine: *mut NativeRimeEngine,
        input: *const c_char,
        index: usize,
        error: *mut c_char,
        error_len: usize,
    ) -> *mut c_char;
    fn agent_ime_rime_candidate_list_free(list: NativeRimeCandidateList);
    fn agent_ime_rime_string_free(value: *mut c_char);
}

unsafe fn native_candidates_to_vec(
    raw: NativeRimeCandidateList,
    input: &str,
) -> Vec<RimeCandidateWire> {
    if raw.candidates.is_null() || raw.count == 0 {
        return Vec::new();
    }

    (0..raw.count)
        .map(|index| {
            let candidate = unsafe { *raw.candidates.add(index) };
            RimeCandidateWire {
                text: string_from_nullable(candidate.text),
                comment: string_from_nullable(candidate.comment),
                index,
                input: input.to_string(),
            }
        })
        .collect()
}

fn string_from_nullable(value: *const c_char) -> String {
    if value.is_null() {
        return String::new();
    }

    unsafe { CStr::from_ptr(value) }
        .to_string_lossy()
        .into_owned()
}

fn path_to_c_string(path: impl AsRef<Path>) -> Result<CString, String> {
    CString::new(path.as_ref().to_string_lossy().as_bytes())
        .map_err(|_| format!("path contained NUL byte: {}", path.as_ref().display()))
}

struct ErrorBuffer([u8; 512]);

impl Default for ErrorBuffer {
    fn default() -> Self {
        Self([0; 512])
    }
}

impl ErrorBuffer {
    fn as_mut_ptr(&mut self) -> *mut c_char {
        self.0.as_mut_ptr().cast()
    }

    fn len(&self) -> usize {
        self.0.len()
    }

    fn message(&self, fallback: &str) -> String {
        let nul = self
            .0
            .iter()
            .position(|byte| *byte == 0)
            .unwrap_or(self.0.len());
        if nul == 0 {
            return fallback.to_string();
        }

        String::from_utf8_lossy(&self.0[..nul]).into_owned()
    }
}
