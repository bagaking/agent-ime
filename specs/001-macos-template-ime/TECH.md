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
      -> Rime adapter for normal Chinese candidates
```

## Why This Shape

macOS input methods are integrated through Apple's InputMethodKit. Rust is not the natural host language for that lifecycle. Swift is the pragmatic shell for the OS integration, while Rust remains the core product and learning surface.

## Crates And Modules

Planned Rust workspace:

```text
crates/
  agent_ime_core/      # pure Rust engine
  agent_ime_ffi/       # C ABI wrapper for Swift and Rime bridge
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
- query mixed candidates for composition text
- select Rime candidates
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

## Rime Integration

AgentIME uses librime for normal Chinese conversion. The bundled Rime data is
stored under:

```text
macos/AgentIME/Resources/rime/
```

The first schema is `luna_pinyin_simp`. Rime user data and generated build files
live under:

```text
~/Library/Application Support/AgentIME/Rime/
```

The Rust FFI crate owns the Rime lifecycle through a small native shim. Swift
does not call Rime directly. The mixed candidate API returns tagged candidates:

- `original`
- `rime`
- `template`

The build links against Homebrew librime at compile time, then copies librime
and its dylib closure into `Contents/Frameworks` and rewrites install names to
`@rpath/...`. OpenCC data is bundled under `Contents/Resources/opencc`.

## macOS IME Notes

InputMethodKit provides the system integration surface for custom macOS input methods. The host must expose the expected bundle metadata and input controller classes.

The IMK host keeps prompt templates as optional phrase candidates. Pinyin-like
input with Rime candidates shows Rime candidates first so plain space commits
the first normal Chinese candidate. Non-pinyin English trigger input shows the
original composition first so plain space commits original text plus a space.
Template candidates are never expanded by plain space; explicit candidate
selection can expand template candidates.

The candidate window is custom-drawn instead of using `IMKCandidates` so its
height can follow the visible candidate count. It should anchor from
`IMKTextInput` geometry, preferring `attributesForCharacterIndex` line
rectangles and falling back to `firstRectForCharacterRange`; screen-center
fallback is only for clients that do not expose usable geometry.

Backspace should keep the active composition alive until it becomes empty. If
Rime or template lookup temporarily returns no candidates for a partial
composition, the host restores an original-text candidate rather than committing
or cancelling the session.

Rime query gating should admit both full pinyin and common initial-letter
abbreviations such as `wm` and `ps`. Candidate count is a setting candidate:
the current default is a conservative inline limit in the FFI layer, while a
future settings model should move that value out of code.

Settings should be modeled as product configuration, separate from template
content and usage history. Prompt/template visibility, memory/intent-cache
enablement, retention, and context sensing should be explicit settings because
they affect trust and privacy.

Release packaging must account for macOS signing and notarization for distribution outside local development.

## Source References Checked

- Apple InputMethodKit documentation: https://developer.apple.com/documentation/inputmethodkit
- Apple notarization documentation: https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution
- Apple code signing documentation: https://developer.apple.com/documentation/security/code-signing-services
