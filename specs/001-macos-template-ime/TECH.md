# TECH: macOS Template IME

Created: 2026-05-03

## Architecture Decision

Use a native macOS host with a Rust core.

```text
macOS InputMethodKit host (Swift)
  -> FFI boundary
  -> Rust core engine
      -> template repository
      -> matcher
      -> candidate ranker
      -> expansion engine
```

## Why This Shape

macOS input methods are integrated through Apple's InputMethodKit. Rust is not the natural host language for that lifecycle. Swift is the pragmatic shell for the OS integration, while Rust remains the core product and learning surface.

## Crates And Modules

Planned Rust workspace:

```text
crates/
  agent_ime_core/      # pure Rust engine
  agent_ime_ffi/       # C ABI wrapper for Swift
```

Planned macOS host:

```text
macos/
  AgentIME/
    Sources/
      AppDelegate.swift
      InputController.swift
      RustBridge.swift
    Resources/
      Info.plist
```

## Core Rust Types

```rust
pub struct Template {
    pub id: TemplateId,
    pub title: String,
    pub trigger: String,
    pub aliases: Vec<String>,
    pub body: TemplateBody,
    pub description: Option<String>,
    pub tags: Vec<String>,
}

pub struct Candidate {
    pub template_id: TemplateId,
    pub title: String,
    pub trigger: String,
    pub preview: String,
    pub score: i64,
}

pub struct Engine {
    templates: TemplateRepository,
}
```

## Matching Rules For First Slice

Ordering:

1. exact trigger match
2. exact alias match
3. trigger prefix match
4. alias prefix match

Tie-breakers:

1. higher score
2. shorter trigger
3. title alphabetical order

Fuzzy matching is deferred until prefix matching is stable.

## Template Expansion

First slice supports static text and simple ordered parts.

Future variables should fit without changing the candidate API:

```rust
pub enum TemplatePart {
    Text(String),
}
```

Later:

```rust
pub enum TemplatePart {
    Text(String),
    Variable { name: String, default: Option<String> },
    IncludeTemplate { id: TemplateId },
}
```

## FFI Boundary

The Swift host should call a small C ABI:

- create engine
- load templates from config path
- query candidates for composition text
- expand selected candidate
- free returned strings

The FFI should be intentionally narrow. Swift should not duplicate ranking or expansion logic.

## Configuration

Use a repo-provided example config for tests and development.

Recommended runtime location:

```text
~/Library/Application Support/AgentIME/templates.json
```

The first release can load bundled defaults if user config does not exist.

## macOS IME Notes

InputMethodKit provides the system integration surface for custom macOS input methods. The host must expose the expected bundle metadata and input controller classes.

Release packaging must account for macOS signing and notarization for distribution outside local development.

## Source References Checked

- Apple InputMethodKit documentation: https://developer.apple.com/documentation/inputmethodkit
- Apple notarization documentation: https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution
- Apple code signing documentation: https://developer.apple.com/documentation/security/code-signing-services

