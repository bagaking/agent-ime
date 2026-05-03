# PRODUCT: macOS Template IME

Created: 2026-05-03

## Goal

Build a complete macOS input method that lets users configure and use subcommand templates across applications.

Example:

```text
typed: revie
candidate: review
commit: <expanded review prompt configured by the user>
```

The IME should feel like a command-aware input method, not a terminal-only helper.

## Primary User

A user who repeatedly types structured prompts, commands, reviews, or workflow instructions across different macOS apps.

## Core Behaviors

### Template Triggering

Users can define templates with:

- id
- title
- trigger
- aliases
- body
- optional description
- optional tags

When the user types a trigger or prefix, the IME surfaces matching candidates.

### Smart Candidate Suggestions

The IME should suggest candidates for:

- exact trigger match, such as `review`
- prefix match, such as `revie`
- alias match

Fuzzy matching can be added after exact/prefix matching is reliable.

Template suggestions must behave like user-defined phrase candidates, not like
the only input path. The original typed text remains a candidate and normal text
entry must remain possible even when a template trigger also matches. Plain
space commits the original text plus a space unless the user has explicitly
selected a template candidate.

### Composed Commit

Submitting a candidate expands the template body into final committed text.

The body must support composition from multiple parts, for example:

```text
Run a quiet parallel review.
After review, submit according to <configured rule>.
```

Exact wording is user-configurable data, not product hard-code.

### Cross-Application Use

The IME must work through macOS text input so the same templates can be used in multiple applications.

### Configuration

The first implementation may use a local JSON or TOML config file.

A GUI editor can come later. The engine should not depend on the editor.

## Non-Goals For First Release

- voice input
- cloud sync
- context-aware recommendations
- template marketplace
- multi-platform IME support
- polished configuration GUI
- full Chinese or pinyin conversion engine

## Future Capabilities

- context providers that inspect focused app, selected text, or surrounding text where allowed
- smarter ranking based on usage
- template variables
- template composition graphs
- voice input as another source of text or command intent
- integration with a real conversion engine, such as Rime, if AgentIME should
  replace rather than complement a normal Chinese input method

## Acceptance Criteria

The first release candidate is acceptable when:

- macOS recognizes the app as an input method
- the IME can be selected from the system input source menu
- typing a configured trigger offers at least one candidate
- selecting a candidate commits expanded template text into the focused app
- typing a configured trigger followed by plain space commits the original text
  and does not accidentally expand the template
- template matching and expansion have deterministic Rust tests
- a release package can be built reproducibly
- installation and rollback are documented
