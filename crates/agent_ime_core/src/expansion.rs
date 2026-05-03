use crate::{TemplateBody, TemplatePart};

pub const DEFAULT_PREVIEW_LIMIT: usize = 80;

pub fn expand_body(body: &TemplateBody) -> String {
    match body {
        TemplateBody::Text(text) => text.clone(),
        TemplateBody::Parts(parts) => parts.iter().map(expand_part).collect(),
    }
}

pub fn expand_part(part: &TemplatePart) -> String {
    match part {
        TemplatePart::Text { value } => value.clone(),
    }
}

pub fn preview_body(body: &TemplateBody) -> String {
    preview_body_with_limit(body, DEFAULT_PREVIEW_LIMIT)
}

pub fn preview_body_with_limit(body: &TemplateBody, limit: usize) -> String {
    let expanded = expand_body(body);
    if expanded.chars().count() <= limit {
        return expanded;
    }

    let mut preview = expanded.chars().take(limit).collect::<String>();
    preview.push_str("...");
    preview
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn expands_composed_parts_in_order() {
        let body = TemplateBody::Parts(vec![
            TemplatePart::text("first"),
            TemplatePart::text(" second"),
            TemplatePart::text("\nthird"),
        ]);

        assert_eq!(expand_body(&body), "first second\nthird");
    }

    #[test]
    fn preview_truncates_by_chars() {
        let body = TemplateBody::Text("abcdef".to_string());

        assert_eq!(preview_body_with_limit(&body, 3), "abc...");
    }
}
