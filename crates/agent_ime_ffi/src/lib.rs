use std::cell::RefCell;
use std::collections::HashSet;
use std::ffi::{CStr, CString};
use std::fs::OpenOptions;
use std::io;
use std::os::raw::c_char;
use std::path::Path;
use std::ptr;

use agent_ime_core::{CandidateWire, Engine, TemplateId, UsageCache};
use fs2::FileExt;

mod rime;

const RIME_PREFETCH_CANDIDATE_LIMIT: usize = 64;
const RIME_PREFIX_COMPLETION_QUERY_LIMIT: usize = 24;

pub struct AgentImeEngine {
    inner: Engine,
    usage_path: Option<String>,
    rime: Option<rime::RimeEngine>,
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
    unsafe { agent_ime_engine_load_from_all(template_path, usage_path, ptr::null(), ptr::null()) }
}

/// # Safety
///
/// `template_path` must be a valid, NUL-terminated UTF-8 C string for the
/// duration of this call. `usage_path`, `rime_shared_data_dir`, and
/// `rime_user_data_dir` may be null, or they must be valid, NUL-terminated
/// UTF-8 C strings for the duration of this call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn agent_ime_engine_load_from_all(
    template_path: *const c_char,
    usage_path: *const c_char,
    rime_shared_data_dir: *const c_char,
    rime_user_data_dir: *const c_char,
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
    let rime_paths = if rime_shared_data_dir.is_null() || rime_user_data_dir.is_null() {
        None
    } else {
        let Some(shared_data_dir) = string_from_c(rime_shared_data_dir) else {
            set_last_error("rime shared data dir was invalid UTF-8");
            return ptr::null_mut();
        };
        let Some(user_data_dir) = string_from_c(rime_user_data_dir) else {
            set_last_error("rime user data dir was invalid UTF-8");
            return ptr::null_mut();
        };
        Some((shared_data_dir, user_data_dir))
    };

    match Engine::from_json_file(template_path) {
        Ok(inner) => {
            let rime = match rime_paths {
                Some((shared_data_dir, user_data_dir)) => {
                    match rime::RimeEngine::new(shared_data_dir, user_data_dir, "luna_pinyin_simp")
                    {
                        Ok(engine) => Some(engine),
                        Err(error) => {
                            set_last_error(error);
                            return ptr::null_mut();
                        }
                    }
                }
                None => None,
            };
            clear_last_error();
            Box::into_raw(Box::new(AgentImeEngine {
                inner,
                usage_path,
                rime,
            }))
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
/// `shared_data_dir`, `user_data_dir`, `schema_id`, and `input` must be valid,
/// NUL-terminated UTF-8 C strings for the duration of this call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn agent_ime_rime_smoke_candidates_json(
    shared_data_dir: *const c_char,
    user_data_dir: *const c_char,
    schema_id: *const c_char,
    input: *const c_char,
) -> *mut c_char {
    let Some(shared_data_dir) = string_from_c(shared_data_dir) else {
        set_last_error("rime shared data dir was null or invalid UTF-8");
        return ptr::null_mut();
    };
    let Some(user_data_dir) = string_from_c(user_data_dir) else {
        set_last_error("rime user data dir was null or invalid UTF-8");
        return ptr::null_mut();
    };
    let Some(schema_id) = string_from_c(schema_id) else {
        set_last_error("rime schema id was null or invalid UTF-8");
        return ptr::null_mut();
    };
    let Some(input) = string_from_c(input) else {
        set_last_error("rime input was null or invalid UTF-8");
        return ptr::null_mut();
    };

    let mut engine = match rime::RimeEngine::new(shared_data_dir, user_data_dir, &schema_id) {
        Ok(engine) => engine,
        Err(error) => {
            set_last_error(error);
            return ptr::null_mut();
        }
    };
    let candidates = match engine.candidates(&input, 8) {
        Ok(candidates) => candidates,
        Err(error) => {
            set_last_error(error);
            return ptr::null_mut();
        }
    };
    let json = match serde_json::to_string(&candidates) {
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
/// `engine` must be a valid engine pointer returned by this library. `input`
/// must be a valid, NUL-terminated UTF-8 C string for the duration of this call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn agent_ime_query_input_candidates_json(
    engine: *mut AgentImeEngine,
    input: *const c_char,
) -> *mut c_char {
    let Some(engine) = engine_from_mut_ptr(engine) else {
        set_last_error("engine pointer was null");
        return ptr::null_mut();
    };
    let Some(input) = string_from_c(input) else {
        set_last_error("candidate query input was null or invalid UTF-8");
        return ptr::null_mut();
    };

    let candidates = match engine.input_candidates(&input) {
        Ok(candidates) => candidates,
        Err(error) => {
            set_last_error(error);
            return ptr::null_mut();
        }
    };
    let json = match serde_json::to_string(&candidates) {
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
/// `engine` must be a valid engine pointer returned by this library. `input`
/// must be a valid, NUL-terminated UTF-8 C string for the duration of this call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn agent_ime_select_rime_candidate(
    engine: *mut AgentImeEngine,
    input: *const c_char,
    index: usize,
) -> *mut c_char {
    let Some(engine) = engine_from_mut_ptr(engine) else {
        set_last_error("engine pointer was null");
        return ptr::null_mut();
    };
    let Some(input) = string_from_c(input) else {
        set_last_error("rime selection input was null or invalid UTF-8");
        return ptr::null_mut();
    };
    let Some(rime) = &mut engine.rime else {
        set_last_error("rime engine is not enabled");
        return ptr::null_mut();
    };

    match rime.select(&input, index) {
        Ok(text) => {
            clear_last_error();
            string_to_c(text)
        }
        Err(error) => {
            set_last_error(error);
            ptr::null_mut()
        }
    }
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

fn engine_from_mut_ptr<'a>(engine: *mut AgentImeEngine) -> Option<&'a mut AgentImeEngine> {
    if engine.is_null() {
        return None;
    }

    Some(unsafe { &mut *engine })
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

    fn input_candidates(&mut self, input: &str) -> Result<Vec<rime::InputCandidateWire>, String> {
        if input.is_empty() {
            return Ok(Vec::new());
        }

        let mut candidates = Vec::new();

        if let Some(rime) = &mut self.rime {
            if looks_like_pinyin_input(input) {
                candidates.extend(rime_candidates_for_input(rime, input)?);
            }
        }

        candidates.push(rime::InputCandidateWire::Original {
            text: input.to_string(),
        });
        if should_surface_english_candidate(input) {
            candidates.push(rime::InputCandidateWire::English {
                text: input.to_string(),
            });
        }

        candidates.extend(
            self.candidates(input)
                .iter()
                .map(rime::InputCandidateWire::from),
        );
        Ok(candidates)
    }
}

fn rime_candidates_for_input(
    rime: &mut rime::RimeEngine,
    input: &str,
) -> Result<Vec<rime::InputCandidateWire>, String> {
    let mut candidates = rime_wire_candidates(rime, input)?;
    if candidates.is_empty() {
        candidates = pinyin_prefix_completions(input)
            .into_iter()
            .take(RIME_PREFIX_COMPLETION_QUERY_LIMIT)
            .map(|completion| rime_wire_candidates(rime, &completion))
            .collect::<Result<Vec<_>, _>>()?
            .into_iter()
            .flatten()
            .collect();
    }

    let mut seen = HashSet::new();
    candidates.retain(|candidate| match candidate {
        rime::InputCandidateWire::Rime { text, comment, .. } => {
            seen.insert((text.clone(), comment.clone()))
        }
        _ => true,
    });
    candidates.truncate(RIME_PREFETCH_CANDIDATE_LIMIT);
    Ok(candidates)
}

fn rime_wire_candidates(
    rime: &mut rime::RimeEngine,
    input: &str,
) -> Result<Vec<rime::InputCandidateWire>, String> {
    Ok(rime
        .candidates(input, RIME_PREFETCH_CANDIDATE_LIMIT)?
        .into_iter()
        .map(|candidate| rime::InputCandidateWire::Rime {
            text: candidate.text,
            comment: candidate.comment,
            index: candidate.index,
            input: candidate.input,
        })
        .collect())
}

fn should_surface_english_candidate(input: &str) -> bool {
    input
        .chars()
        .any(|character| character.is_ascii_alphabetic())
        && input.chars().all(|character| {
            character.is_ascii_alphanumeric()
                || matches!(character, '\'' | '-' | '_' | '.' | '/' | '+')
        })
}

fn looks_like_pinyin_input(input: &str) -> bool {
    let lower = input.to_ascii_lowercase();
    lower
        .split(|character: char| !character.is_ascii_alphabetic())
        .filter(|segment| segment.len() >= 2)
        .any(|segment| {
            can_segment_as_pinyin(segment)
                || looks_like_pinyin_prefix(segment)
                || looks_like_pinyin_abbreviation(segment)
        })
}

fn pinyin_prefix_completions(input: &str) -> Vec<String> {
    let lower = input.to_ascii_lowercase();
    let completions = lower
        .split(|character: char| !character.is_ascii_alphabetic())
        .filter(|segment| segment.len() >= 2)
        .flat_map(pinyin_prefix_completions_for_segment)
        .collect::<Vec<_>>();
    let mut seen = HashSet::new();
    completions
        .into_iter()
        .filter(|completion| seen.insert(completion.clone()))
        .collect()
}

fn pinyin_prefix_completions_for_segment(segment: &str) -> Vec<String> {
    let mut completions = Vec::new();
    for split in 0..=segment.len() {
        let (head, tail) = segment.split_at(split);
        if tail.is_empty() || !can_segment_as_pinyin(head) {
            continue;
        }

        let mut syllables = pinyin_syllables()
            .iter()
            .copied()
            .filter(|syllable| syllable.starts_with(tail) && *syllable != tail)
            .collect::<Vec<_>>();
        syllables.sort_by_key(|syllable| {
            (
                preferred_syllable_rank(tail, syllable),
                tail.len().abs_diff(syllable.len()),
                syllable.len(),
            )
        });
        completions.extend(
            syllables
                .into_iter()
                .map(|syllable| format!("{head}{syllable}")),
        );
    }
    completions
}

fn looks_like_pinyin_prefix(segment: &str) -> bool {
    !pinyin_prefix_completions_for_segment(segment).is_empty()
}

fn can_segment_as_pinyin(segment: &str) -> bool {
    if segment.is_empty() {
        return true;
    }

    (1..=segment.len().min(6)).any(|end| {
        let (head, tail) = segment.split_at(end);
        is_pinyin_syllable(head) && can_segment_as_pinyin(tail)
    })
}

fn is_pinyin_syllable(value: &str) -> bool {
    pinyin_syllables().contains(&value)
}

fn pinyin_syllables() -> &'static [&'static str] {
    &[
        "a", "ai", "an", "ang", "ao", "ba", "bai", "ban", "bang", "bao", "bei", "ben", "beng",
        "bi", "bian", "biao", "bie", "bin", "bing", "bo", "bu", "ca", "cai", "can", "cang", "cao",
        "ce", "cen", "ceng", "cha", "chai", "chan", "chang", "chao", "che", "chen", "cheng", "chi",
        "chong", "chou", "chu", "chuai", "chuan", "chuang", "chui", "chun", "chuo", "ci", "cong",
        "cou", "cu", "cuan", "cui", "cun", "cuo", "da", "dai", "dan", "dang", "dao", "de", "dei",
        "den", "deng", "di", "dia", "dian", "diao", "die", "ding", "diu", "dong", "dou", "du",
        "duan", "dui", "dun", "duo", "e", "ei", "en", "eng", "er", "fa", "fan", "fang", "fei",
        "fen", "feng", "fo", "fou", "fu", "ga", "gai", "gan", "gang", "gao", "ge", "gei", "gen",
        "geng", "gong", "gou", "gu", "gua", "guai", "guan", "guang", "gui", "gun", "guo", "ha",
        "hai", "han", "hang", "hao", "he", "hei", "hen", "heng", "hong", "hou", "hu", "hua",
        "huai", "huan", "huang", "hui", "hun", "huo", "ji", "jia", "jian", "jiang", "jiao", "jie",
        "jin", "jing", "jiong", "jiu", "ju", "juan", "jue", "jun", "ka", "kai", "kan", "kang",
        "kao", "ke", "kei", "ken", "keng", "kong", "kou", "ku", "kua", "kuai", "kuan", "kuang",
        "kui", "kun", "kuo", "la", "lai", "lan", "lang", "lao", "le", "lei", "leng", "li", "lia",
        "lian", "liang", "liao", "lie", "lin", "ling", "liu", "lo", "long", "lou", "lu", "luan",
        "lue", "lun", "luo", "lv", "m", "ma", "mai", "man", "mang", "mao", "me", "mei", "men",
        "meng", "mi", "mian", "miao", "mie", "min", "ming", "miu", "mo", "mou", "mu", "n", "na",
        "nai", "nan", "nang", "nao", "ne", "nei", "nen", "neng", "ng", "ni", "nian", "niang",
        "niao", "nie", "nin", "ning", "niu", "nong", "nou", "nu", "nuan", "nue", "nuo", "nv", "o",
        "ou", "pa", "pai", "pan", "pang", "pao", "pei", "pen", "peng", "pi", "pian", "piao", "pie",
        "pin", "ping", "po", "pou", "pu", "qi", "qia", "qian", "qiang", "qiao", "qie", "qin",
        "qing", "qiong", "qiu", "qu", "quan", "que", "qun", "ran", "rang", "rao", "re", "ren",
        "reng", "ri", "rong", "rou", "ru", "ruan", "rui", "run", "ruo", "sa", "sai", "san", "sang",
        "sao", "se", "sen", "seng", "sha", "shai", "shan", "shang", "shao", "she", "shei", "shen",
        "sheng", "shi", "shou", "shu", "shua", "shuai", "shuan", "shuang", "shui", "shun", "shuo",
        "si", "song", "sou", "su", "suan", "sui", "sun", "suo", "ta", "tai", "tan", "tang", "tao",
        "te", "teng", "ti", "tian", "tiao", "tie", "ting", "tong", "tou", "tu", "tuan", "tui",
        "tun", "tuo", "wa", "wai", "wan", "wang", "wei", "wen", "weng", "wo", "wu", "xi", "xia",
        "xian", "xiang", "xiao", "xie", "xin", "xing", "xiong", "xiu", "xu", "xuan", "xue", "xun",
        "ya", "yan", "yang", "yao", "ye", "yi", "yin", "ying", "yo", "yong", "you", "yu", "yuan",
        "yue", "yun", "za", "zai", "zan", "zang", "zao", "ze", "zei", "zen", "zeng", "zha", "zhai",
        "zhan", "zhang", "zhao", "zhe", "zhen", "zheng", "zhi", "zhong", "zhou", "zhu", "zhua",
        "zhuai", "zhuan", "zhuang", "zhui", "zhun", "zhuo", "zi", "zong", "zou", "zu", "zuan",
        "zui", "zun", "zuo",
    ]
}

fn preferred_syllable_rank(prefix: &str, syllable: &str) -> usize {
    let preferred = match prefix {
        "b" => &["bu", "ba", "bei", "ban", "bang", "ben", "beng", "bi", "bo"][..],
        "c" => &["ci", "ce", "cong", "cai", "can", "cang", "cao", "cu", "cuo"][..],
        "d" => &["de", "di", "da", "dan", "dang", "dao", "dou", "du", "duo"][..],
        "f" => &["fa", "fang", "fei", "fen", "feng", "fo", "fou", "fu"][..],
        "g" => &["ge", "guo", "gai", "gan", "gang", "gao", "gong", "gu"][..],
        "h" => &["he", "hao", "hai", "han", "hang", "hou", "hu", "huo"][..],
        "j" => &["ji", "jia", "jian", "jiang", "jiao", "jie", "jin", "jing"][..],
        "k" => &["ke", "kai", "kan", "kang", "kao", "kou", "ku", "kuo"][..],
        "l" => &[
            "le", "li", "lia", "lian", "liang", "liao", "lin", "ling", "luo",
        ][..],
        "m" => &[
            "men", "me", "ma", "mai", "man", "mang", "mao", "mei", "ming",
        ][..],
        "n" => &[
            "ni", "na", "nai", "nan", "nang", "nao", "nei", "nen", "neng",
        ][..],
        "p" => &[
            "pin", "ping", "pa", "pai", "pan", "pang", "pao", "pei", "pu",
        ][..],
        "q" => &["qi", "qian", "qiang", "qiao", "qie", "qin", "qing", "qu"][..],
        "r" => &["ren", "re", "ran", "rang", "rao", "ri", "rong", "ru"][..],
        "s" => &["shi", "si", "san", "sang", "sao", "se", "sen", "song", "su"][..],
        "t" => &[
            "ta", "tai", "tan", "tang", "tao", "te", "teng", "ti", "tong",
        ][..],
        "w" => &["wo", "wei", "wan", "wang", "wen", "weng", "wu", "wai"][..],
        "x" => &["xie", "xi", "xia", "xian", "xiang", "xiao", "xin", "xing"][..],
        "y" => &["yi", "you", "ya", "yan", "yang", "yao", "ye", "yin", "ying"][..],
        "z" => &[
            "zhe", "zhi", "zi", "zan", "zang", "zao", "zei", "zen", "zeng",
        ][..],
        "sh" => &[
            "shi", "shu", "shan", "shen", "shang", "sheng", "shuo", "shou", "shui", "sha", "she",
        ][..],
        "zh" => &[
            "zhi", "zhu", "zhe", "zhan", "zhen", "zhang", "zheng", "zhou", "zhong", "zhao",
        ][..],
        "ch" => &[
            "chi", "chu", "che", "chan", "chen", "chang", "cheng", "chou", "chong", "chao",
        ][..],
        _ => &[][..],
    };

    preferred
        .iter()
        .position(|candidate| *candidate == syllable)
        .unwrap_or(usize::MAX / 2)
}

fn looks_like_pinyin_abbreviation(segment: &str) -> bool {
    if !(2..=6).contains(&segment.len()) {
        return false;
    }

    segment.chars().all(|character| {
        matches!(
            character,
            'b' | 'c'
                | 'd'
                | 'f'
                | 'g'
                | 'h'
                | 'j'
                | 'k'
                | 'l'
                | 'm'
                | 'n'
                | 'p'
                | 'q'
                | 'r'
                | 's'
                | 't'
                | 'w'
                | 'x'
                | 'y'
                | 'z'
        )
    })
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
