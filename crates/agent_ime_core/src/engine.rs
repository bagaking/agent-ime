use std::collections::HashMap;
use std::path::Path;

use crate::usage::UsageCache;
use crate::{
    Candidate, EngineError, Template, TemplateConfig, TemplateId, expansion, matching, validation,
};

#[derive(Debug, Clone)]
pub struct Engine {
    templates: Vec<Template>,
    templates_by_id: HashMap<TemplateId, usize>,
}

impl Engine {
    pub fn new(templates: Vec<Template>) -> Result<Self, EngineError> {
        validation::validate_templates(&templates)?;

        let templates_by_id = templates
            .iter()
            .enumerate()
            .map(|(index, template)| (template.id.clone(), index))
            .collect();

        Ok(Self {
            templates,
            templates_by_id,
        })
    }

    pub fn from_config(config: TemplateConfig) -> Result<Self, EngineError> {
        Self::new(config.templates)
    }

    pub fn from_json_file(path: impl AsRef<Path>) -> Result<Self, EngineError> {
        Self::from_config(TemplateConfig::from_json_file(path)?)
    }

    pub fn from_json_slice(bytes: &[u8]) -> Result<Self, EngineError> {
        Self::from_config(TemplateConfig::from_json_slice(bytes)?)
    }

    pub fn candidates(&self, input: &str) -> Vec<Candidate> {
        matching::candidates_for_templates(&self.templates, input)
    }

    pub fn candidates_with_usage(&self, input: &str, usage_cache: &UsageCache) -> Vec<Candidate> {
        let mut candidates = self.candidates(input);
        usage_cache.apply_boosts(&mut candidates);
        matching::rank_candidates(&mut candidates);
        candidates
    }

    pub fn expand(&self, template_id: &TemplateId) -> Result<String, EngineError> {
        let Some(template) = self.template(template_id) else {
            return Err(EngineError::UnknownTemplateId(template_id.clone()));
        };

        Ok(expansion::expand_body(&template.body))
    }

    pub fn template(&self, template_id: &TemplateId) -> Option<&Template> {
        self.templates_by_id
            .get(template_id)
            .map(|index| &self.templates[*index])
    }

    pub fn templates(&self) -> &[Template] {
        &self.templates
    }
}
