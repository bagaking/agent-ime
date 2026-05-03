use std::collections::HashMap;
use std::fs;
use std::path::Path;

use serde::{Deserialize, Serialize};
use thiserror::Error;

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
        match self {
            Self::Text(text) => text.clone(),
            Self::Parts(parts) => parts.iter().map(TemplatePart::expand).collect(),
        }
    }

    pub fn preview(&self) -> String {
        const PREVIEW_LIMIT: usize = 80;

        let expanded = self.expand();
        if expanded.chars().count() <= PREVIEW_LIMIT {
            return expanded;
        }

        let mut preview = expanded.chars().take(PREVIEW_LIMIT).collect::<String>();
        preview.push_str("...");
        preview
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

    fn expand(&self) -> String {
        match self {
            Self::Text { value } => value.clone(),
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

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub enum MatchKind {
    ExactTrigger,
    ExactAlias,
    PrefixTrigger,
    PrefixAlias,
}

impl MatchKind {
    fn score(self) -> i64 {
        match self {
            Self::ExactTrigger => 400,
            Self::ExactAlias => 300,
            Self::PrefixTrigger => 200,
            Self::PrefixAlias => 100,
        }
    }
}

#[derive(Debug, Clone)]
pub struct Engine {
    templates: Vec<Template>,
    templates_by_id: HashMap<TemplateId, usize>,
}

impl Engine {
    pub fn new(templates: Vec<Template>) -> Result<Self, EngineError> {
        let mut templates_by_id = HashMap::new();

        for (index, template) in templates.iter().enumerate() {
            if template.id.as_str().trim().is_empty() {
                return Err(EngineError::InvalidTemplate {
                    id: template.id.clone(),
                    reason: "template id cannot be empty".to_string(),
                });
            }

            if template.trigger.trim().is_empty() {
                return Err(EngineError::InvalidTemplate {
                    id: template.id.clone(),
                    reason: "template trigger cannot be empty".to_string(),
                });
            }

            if templates_by_id.insert(template.id.clone(), index).is_some() {
                return Err(EngineError::DuplicateTemplateId(template.id.clone()));
            }
        }

        Ok(Self {
            templates,
            templates_by_id,
        })
    }

    pub fn from_json_file(path: impl AsRef<Path>) -> Result<Self, EngineError> {
        let bytes = fs::read(path)?;
        let config: TemplateConfig = serde_json::from_slice(&bytes)?;
        Self::new(config.templates)
    }

    pub fn candidates(&self, input: &str) -> Vec<Candidate> {
        let query = input.trim();
        if query.is_empty() {
            return Vec::new();
        }

        let query = query.to_lowercase();
        let mut candidates = self
            .templates
            .iter()
            .filter_map(|template| candidate_for_template(template, &query))
            .collect::<Vec<_>>();

        candidates.sort_by(candidate_order);
        candidates
    }

    pub fn expand(&self, template_id: &TemplateId) -> Result<String, EngineError> {
        let Some(index) = self.templates_by_id.get(template_id) else {
            return Err(EngineError::UnknownTemplateId(template_id.clone()));
        };

        Ok(self.templates[*index].body.expand())
    }

    pub fn templates(&self) -> &[Template] {
        &self.templates
    }
}

fn candidate_for_template(template: &Template, query: &str) -> Option<Candidate> {
    let trigger = template.trigger.to_lowercase();

    let match_kind = if trigger == query {
        Some(MatchKind::ExactTrigger)
    } else if template
        .aliases
        .iter()
        .any(|alias| alias.to_lowercase() == query)
    {
        Some(MatchKind::ExactAlias)
    } else if trigger.starts_with(query) {
        Some(MatchKind::PrefixTrigger)
    } else if template
        .aliases
        .iter()
        .any(|alias| alias.to_lowercase().starts_with(query))
    {
        Some(MatchKind::PrefixAlias)
    } else {
        None
    }?;

    let score = match_kind.score() - template.trigger.chars().count() as i64;

    Some(Candidate {
        template_id: template.id.clone(),
        title: template.title.clone(),
        trigger: template.trigger.clone(),
        preview: template.body.preview(),
        score,
        match_kind,
    })
}

fn candidate_order(left: &Candidate, right: &Candidate) -> std::cmp::Ordering {
    right
        .score
        .cmp(&left.score)
        .then_with(|| {
            left.trigger
                .chars()
                .count()
                .cmp(&right.trigger.chars().count())
        })
        .then_with(|| left.title.cmp(&right.title))
        .then_with(|| left.template_id.as_str().cmp(right.template_id.as_str()))
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TemplateConfig {
    pub templates: Vec<Template>,
}

#[derive(Debug, Error)]
pub enum EngineError {
    #[error("failed to read template config: {0}")]
    ReadConfig(#[from] std::io::Error),
    #[error("failed to parse template config: {0}")]
    ParseConfig(#[from] serde_json::Error),
    #[error("duplicate template id `{0}`")]
    DuplicateTemplateId(TemplateId),
    #[error("invalid template `{id}`: {reason}")]
    InvalidTemplate { id: TemplateId, reason: String },
    #[error("unknown template id `{0}`")]
    UnknownTemplateId(TemplateId),
}

impl std::fmt::Display for TemplateId {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        formatter.write_str(self.as_str())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn engine() -> Engine {
        Engine::new(vec![
            Template {
                id: TemplateId::new("review"),
                title: "Review".to_string(),
                trigger: "review".to_string(),
                aliases: vec!["rev".to_string()],
                body: TemplateBody::Parts(vec![
                    TemplatePart::text("Run a quiet parallel review.\n"),
                    TemplatePart::text("Submit the result according to the configured rule."),
                ]),
                description: Some("Parallel review prompt".to_string()),
                tags: vec!["review".to_string()],
            },
            Template {
                id: TemplateId::new("rewrite"),
                title: "Rewrite".to_string(),
                trigger: "rewrite".to_string(),
                aliases: vec![],
                body: TemplateBody::Text("Rewrite this text clearly.".to_string()),
                description: None,
                tags: vec![],
            },
        ])
        .expect("test engine should be valid")
    }

    #[test]
    fn exact_trigger_match_beats_prefix_match() {
        let candidates = engine().candidates("review");

        assert_eq!(candidates[0].template_id, TemplateId::new("review"));
        assert_eq!(candidates[0].match_kind, MatchKind::ExactTrigger);
    }

    #[test]
    fn prefix_input_returns_review_template() {
        let candidates = engine().candidates("revie");

        assert_eq!(candidates[0].template_id, TemplateId::new("review"));
        assert_eq!(candidates[0].match_kind, MatchKind::PrefixTrigger);
    }

    #[test]
    fn alias_match_is_supported() {
        let candidates = engine().candidates("rev");

        assert_eq!(candidates[0].template_id, TemplateId::new("review"));
        assert_eq!(candidates[0].match_kind, MatchKind::ExactAlias);
    }

    #[test]
    fn expands_ordered_template_parts() {
        let expanded = engine()
            .expand(&TemplateId::new("review"))
            .expect("review template should expand");

        assert_eq!(
            expanded,
            "Run a quiet parallel review.\nSubmit the result according to the configured rule."
        );
    }

    #[test]
    fn rejects_duplicate_template_ids() {
        let template = Template {
            id: TemplateId::new("duplicate"),
            title: "Duplicate".to_string(),
            trigger: "dup".to_string(),
            aliases: vec![],
            body: TemplateBody::Text("one".to_string()),
            description: None,
            tags: vec![],
        };

        let error = Engine::new(vec![template.clone(), template]).expect_err("ids should clash");

        assert!(
            matches!(error, EngineError::DuplicateTemplateId(id) if id == TemplateId::new("duplicate"))
        );
    }
}
