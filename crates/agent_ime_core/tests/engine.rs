use agent_ime_core::{
    Engine, EngineError, MatchKind, Template, TemplateBody, TemplateConfig, TemplateId,
    TemplatePart,
};

fn template(
    id: &str,
    title: &str,
    trigger: &str,
    aliases: &[&str],
    body: TemplateBody,
) -> Template {
    Template {
        id: TemplateId::new(id),
        title: title.to_string(),
        trigger: trigger.to_string(),
        aliases: aliases.iter().map(|alias| alias.to_string()).collect(),
        body,
        description: None,
        tags: Vec::new(),
    }
}

fn engine() -> Engine {
    Engine::new(vec![
        template(
            "review",
            "Review",
            "review",
            &["rev", "critique"],
            TemplateBody::Parts(vec![
                TemplatePart::text("Run a quiet parallel review.\n"),
                TemplatePart::text("Submit the result according to the configured rule."),
            ]),
        ),
        template(
            "rewrite",
            "Rewrite",
            "rewrite",
            &["rew"],
            TemplateBody::Text("Rewrite this text clearly.".to_string()),
        ),
    ])
    .expect("test engine should be valid")
}

#[test]
fn exact_prefix_and_alias_matching_are_deterministic() {
    let engine = engine();

    let exact = engine.candidates("review");
    assert_eq!(exact[0].template_id, TemplateId::new("review"));
    assert_eq!(exact[0].match_kind, MatchKind::ExactTrigger);

    let prefix = engine.candidates("revie");
    assert_eq!(prefix[0].template_id, TemplateId::new("review"));
    assert_eq!(prefix[0].match_kind, MatchKind::PrefixTrigger);

    let exact_alias = engine.candidates("critique");
    assert_eq!(exact_alias[0].template_id, TemplateId::new("review"));
    assert_eq!(exact_alias[0].match_kind, MatchKind::ExactAlias);

    let prefix_alias = engine.candidates("crit");
    assert_eq!(prefix_alias[0].template_id, TemplateId::new("review"));
    assert_eq!(prefix_alias[0].match_kind, MatchKind::PrefixAlias);
}

#[test]
fn exact_trigger_beats_exact_alias() {
    let engine = Engine::new(vec![
        template(
            "rev",
            "Rev",
            "rev",
            &[],
            TemplateBody::Text("Exact trigger".to_string()),
        ),
        template(
            "review",
            "Review",
            "review",
            &["rev"],
            TemplateBody::Text("Exact alias".to_string()),
        ),
    ])
    .expect("test engine should be valid");

    let candidates = engine.candidates("rev");

    assert_eq!(
        candidates
            .iter()
            .map(|candidate| (&candidate.template_id, candidate.match_kind))
            .collect::<Vec<_>>(),
        vec![
            (&TemplateId::new("rev"), MatchKind::ExactTrigger),
            (&TemplateId::new("review"), MatchKind::ExactAlias),
        ]
    );
}

#[test]
fn composed_template_parts_expand_in_order() {
    let expanded = engine()
        .expand(&TemplateId::new("review"))
        .expect("review template should expand");

    assert_eq!(
        expanded,
        "Run a quiet parallel review.\nSubmit the result according to the configured rule."
    );
}

#[test]
fn config_validation_rejects_duplicate_template_ids() {
    let duplicate = template(
        "duplicate",
        "Duplicate",
        "dup",
        &[],
        TemplateBody::Text("Duplicate body".to_string()),
    );

    let error = Engine::new(vec![duplicate.clone(), duplicate]).expect_err("ids should clash");

    assert!(
        matches!(error, EngineError::DuplicateTemplateId(id) if id == TemplateId::new("duplicate"))
    );
}

#[test]
fn config_validation_rejects_blank_alias() {
    let config = TemplateConfig {
        templates: vec![template(
            "review",
            "Review",
            "review",
            &["   "],
            TemplateBody::Text("Review body".to_string()),
        )],
    };

    let error = config.validate().expect_err("blank alias should fail");

    assert!(
        matches!(error, EngineError::InvalidTemplate { id, reason } if id == TemplateId::new("review") && reason.contains("alias"))
    );
}

#[test]
fn config_loading_rejects_empty_body() {
    let error = TemplateConfig::from_json_slice(
        br#"{
            "templates": [
                {
                    "id": "review",
                    "title": "Review",
                    "trigger": "review",
                    "body": ""
                }
            ]
        }"#,
    )
    .expect_err("empty body should fail");

    assert!(
        matches!(error, EngineError::InvalidTemplate { id, reason } if id == TemplateId::new("review") && reason.contains("body"))
    );
}

#[test]
fn config_loading_rejects_nul_in_body() {
    let error = TemplateConfig::from_json_slice(
        br#"{
            "templates": [
                {
                    "id": "review",
                    "title": "Review",
                    "trigger": "review",
                    "body": "bad\u0000body"
                }
            ]
        }"#,
    )
    .expect_err("nul body should fail");

    assert!(
        matches!(error, EngineError::InvalidTemplate { id, reason } if id == TemplateId::new("review") && reason.contains("NUL"))
    );
}
