use std::collections::HashSet;

use crate::normalization::normalize_command;
use crate::{EngineError, Template, TemplateBody, TemplateId};

pub(crate) fn validate_templates(templates: &[Template]) -> Result<(), EngineError> {
    let mut ids = HashSet::new();

    for template in templates {
        validate_template(template)?;

        if !ids.insert(template.id.clone()) {
            return Err(EngineError::DuplicateTemplateId(template.id.clone()));
        }
    }

    Ok(())
}

fn validate_template(template: &Template) -> Result<(), EngineError> {
    validate_required_field(&template.id, "template id", template.id.as_str())?;
    validate_required_field(&template.id, "template title", &template.title)?;
    validate_required_field(&template.id, "template trigger", &template.trigger)?;
    if let Some(description) = &template.description {
        validate_no_nul(&template.id, "template description", description)?;
    }
    for tag in &template.tags {
        validate_no_nul(&template.id, "template tag", tag)?;
    }
    validate_aliases(template)?;
    validate_body(template)?;
    Ok(())
}

fn validate_aliases(template: &Template) -> Result<(), EngineError> {
    let mut aliases = HashSet::new();

    for alias in &template.aliases {
        validate_required_field(&template.id, "template alias", alias)?;

        let normalized = normalize_command(alias);
        if !aliases.insert(normalized) {
            return Err(invalid_template(
                &template.id,
                format!("duplicate alias `{alias}`"),
            ));
        }
    }

    Ok(())
}

fn validate_body(template: &Template) -> Result<(), EngineError> {
    if matches!(&template.body, TemplateBody::Parts(parts) if parts.is_empty()) {
        return Err(invalid_template(
            &template.id,
            "template body parts cannot be empty",
        ));
    }

    if template.body.expand().trim().is_empty() {
        return Err(invalid_template(
            &template.id,
            "template body cannot be empty",
        ));
    }

    validate_no_nul(&template.id, "template body", &template.body.expand())?;

    Ok(())
}

fn validate_required_field(
    id: &TemplateId,
    field_name: &str,
    value: &str,
) -> Result<(), EngineError> {
    if value.trim().is_empty() {
        return Err(invalid_template(
            id,
            format!("{field_name} cannot be empty"),
        ));
    }

    if value != value.trim() {
        return Err(invalid_template(
            id,
            format!("{field_name} cannot have surrounding whitespace"),
        ));
    }

    if value.contains('\0') {
        return Err(invalid_template(
            id,
            format!("{field_name} cannot contain NUL bytes"),
        ));
    }

    Ok(())
}

fn validate_no_nul(id: &TemplateId, field_name: &str, value: &str) -> Result<(), EngineError> {
    if value.contains('\0') {
        return Err(invalid_template(
            id,
            format!("{field_name} cannot contain NUL bytes"),
        ));
    }

    Ok(())
}

fn invalid_template(id: &TemplateId, reason: impl Into<String>) -> EngineError {
    EngineError::InvalidTemplate {
        id: id.clone(),
        reason: reason.into(),
    }
}
