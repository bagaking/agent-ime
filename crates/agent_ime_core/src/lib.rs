pub mod config;
pub mod engine;
pub mod error;
pub mod expansion;
pub mod matching;
pub mod model;
mod normalization;
pub mod usage;
mod validation;

pub use config::TemplateConfig;
pub use engine::Engine;
pub use error::EngineError;
pub use model::{
    Candidate, CandidateWire, MatchKind, MatchKindWire, Template, TemplateBody, TemplateId,
    TemplatePart,
};
pub use usage::{UsageCache, UsageEntry};
