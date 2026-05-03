use agent_ime_core::{Engine, TemplateId};

#[test]
fn loads_example_config() {
    let engine = Engine::from_json_file("../../examples/templates.json")
        .expect("example templates should load");

    let candidates = engine.candidates("revie");
    assert_eq!(candidates[0].template_id, TemplateId::new("review"));

    let expanded = engine
        .expand(&TemplateId::new("review"))
        .expect("review template should expand");
    assert!(expanded.contains("parallel review"));
}
