use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(transparent)]
pub struct TemplateId(String);

impl TemplateId {
    pub fn new(id: impl Into<String>) -> Self {
        Self(id.into())
    }

    pub fn as_str(&self) -> &str {
        &self.0
    }
}

impl std::fmt::Display for TemplateId {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        formatter.write_str(self.as_str())
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Template {
    pub id: TemplateId,
    pub title: String,
    pub trigger: String,
    #[serde(default)]
    pub aliases: Vec<String>,
    pub body: TemplateBody,
    #[serde(default)]
    pub description: Option<String>,
    #[serde(default)]
    pub tags: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(untagged)]
pub enum TemplateBody {
    Text(String),
    Parts(Vec<TemplatePart>),
}

impl TemplateBody {
    pub fn expand(&self) -> String {
        crate::expansion::expand_body(self)
    }

    pub fn preview(&self) -> String {
        crate::expansion::preview_body(self)
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum TemplatePart {
    Text { value: String },
}

impl TemplatePart {
    pub fn text(value: impl Into<String>) -> Self {
        Self::Text {
            value: value.into(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Candidate {
    pub template_id: TemplateId,
    pub title: String,
    pub trigger: String,
    pub preview: String,
    pub score: i64,
    pub match_kind: MatchKind,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CandidateWire {
    pub template_id: String,
    pub title: String,
    pub trigger: String,
    pub preview: String,
    pub score: i64,
    pub match_kind: MatchKindWire,
}

impl From<&Candidate> for CandidateWire {
    fn from(candidate: &Candidate) -> Self {
        Self {
            template_id: candidate.template_id.as_str().to_string(),
            title: candidate.title.clone(),
            trigger: candidate.trigger.clone(),
            preview: candidate.preview.clone(),
            score: candidate.score,
            match_kind: candidate.match_kind.into(),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub enum MatchKind {
    ExactTrigger,
    ExactAlias,
    PrefixTrigger,
    PrefixAlias,
}

impl MatchKind {
    pub(crate) fn base_score(self) -> i64 {
        match self {
            Self::ExactTrigger => 400,
            Self::ExactAlias => 300,
            Self::PrefixTrigger => 200,
            Self::PrefixAlias => 100,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum MatchKindWire {
    ExactTrigger,
    ExactAlias,
    PrefixTrigger,
    PrefixAlias,
}

impl From<MatchKind> for MatchKindWire {
    fn from(kind: MatchKind) -> Self {
        match kind {
            MatchKind::ExactTrigger => Self::ExactTrigger,
            MatchKind::ExactAlias => Self::ExactAlias,
            MatchKind::PrefixTrigger => Self::PrefixTrigger,
            MatchKind::PrefixAlias => Self::PrefixAlias,
        }
    }
}
