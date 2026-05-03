use thiserror::Error;

use crate::TemplateId;

#[derive(Debug, Error)]
pub enum EngineError {
    #[error("failed to read template config: {0}")]
    ReadConfig(#[from] std::io::Error),
    #[error("failed to parse template config: {0}")]
    ParseConfig(#[from] serde_json::Error),
    #[error("failed to read or write usage cache: {0}")]
    UsageIo(std::io::Error),
    #[error("failed to serialize usage cache: {0}")]
    SerializeUsage(serde_json::Error),
    #[error("duplicate template id `{0}`")]
    DuplicateTemplateId(TemplateId),
    #[error("invalid template `{id}`: {reason}")]
    InvalidTemplate { id: TemplateId, reason: String },
    #[error("unknown template id `{0}`")]
    UnknownTemplateId(TemplateId),
}
