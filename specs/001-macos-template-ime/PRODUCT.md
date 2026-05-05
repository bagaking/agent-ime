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

AgentIME must first behave like a reliable general-purpose input method. Prompt
templates, BYOK model settings, and AI-assisted recommendations are additive
layers on top of the IME foundation, not replacements for normal text entry,
candidate editing, paging, punctuation, and per-user configuration.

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
the only input path. The original typed text remains visible in a fixed
composition bar and normal text entry must remain possible even when a template
trigger also matches. Pressing Enter commits the original typed text directly;
the original text does not need its own numbered candidate. Plain space must
never expand a template candidate; template expansion requires explicit
candidate selection.

### Chinese Input

AgentIME should provide normal Chinese input through a proven conversion engine,
not through a hand-rolled pinyin implementation. The first integrated engine is
Rime with the bundled `luna_pinyin_simp` schema.

When the user types pinyin, the candidate list should mix:

- normal Rime Chinese candidates
- original typed text
- matching prompt/template candidates

Incomplete pinyin prefixes such as `cesh` and abbreviated pinyin input such as
`wm` and `ps` should offer plausible Chinese candidates using Rime rather than
a separate hand-rolled converter.

For pinyin-like input with Rime candidates, the first Rime candidate is the
default space commit target. For non-pinyin English trigger input, the original
typed text remains the default space commit target. Selecting a Rime candidate
commits Chinese text. Selecting a template candidate expands the configured
prompt.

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

Settings should eventually cover behavior that affects trust, privacy, or
candidate density:

- maximum visible Chinese candidates
- compact or comfortable candidate layout density
- candidate paging key bindings
- prompt/template candidate visibility and ordering
- template source location and reload behavior
- memory and intent-cache enablement
- memory retention scope and clear-cache controls
- context sensing enablement, with per-source disclosure before use

The default mode remains conservative: normal text input works first, prompt
and memory features appear as explicit candidates, and committing a prompt
requires choosing that candidate.

The current file-based settings surface lives at:

```text
~/Library/Application Support/AgentIME/settings.json
```

It controls visible candidate count, layout density, compatibility paging
shortcuts, prompt candidate visibility, usage-history enablement, and redacted
diagnostics. The installer bundles a default `settings.json` for first launch.
Fresh defaults keep Left/Right for composition cursor movement and use
PageUp/PageDown for candidate paging; existing user settings can preserve older
Left/Right paging behavior until changed.

The input method menu should expose `AgentIME 设置...` so these behavior
settings can be changed without manually editing JSON. When diagnostics are
enabled, the menu can copy or clear a redacted route/state report for manual IMK
validation.

## Non-Goals For First Release

- voice input
- cloud sync
- context-aware recommendations
- template marketplace
- multi-platform IME support
- polished configuration GUI

## Future Capabilities

- a full input-method foundation pass covering punctuation modes, candidate
  paging, candidate deletion, user dictionary import/export, schema switching,
  simplified/traditional toggles, ASCII mode, hotkeys, and per-app behavior
  before AI features become default
- context providers that inspect focused app, selected text, or surrounding text where allowed
- smarter ranking based on usage
- template variables
- template composition graphs
- BYOK provider settings for OpenAI-compatible and local model endpoints
- AI candidate generation and intent caching, gated behind explicit user
  configuration and privacy disclosure
- voice input as another source of text or command intent
- richer Rime controls, including paging, schema switching, punctuation modes,
  and user dictionary management

## Acceptance Criteria

The first release candidate is acceptable when:

- macOS recognizes the app as an input method
- the IME can be selected from the system input source menu
- typing a configured trigger offers at least one candidate
- typing any composition shows a fixed original-text bar that can be committed
  with Enter
- selecting a candidate commits expanded template text into the focused app
- typing a configured English trigger followed by plain space commits the
  original text and does not accidentally expand the template
- typing pinyin followed by plain space commits the first Rime Chinese
  candidate when Rime has candidates
- typing an incomplete pinyin prefix such as `cesh` offers `测试` or another
  plausible Rime Chinese candidate
- typing an English word such as `review` includes a selectable English
  candidate while plain space still commits `review `
- typing `pingshen` offers normal Chinese candidates from Rime and the
  `review_zh` template candidate in the same candidate list
- typing abbreviated pinyin such as `wm` offers normal Chinese candidates
- template matching and expansion have deterministic Rust tests
- a release package can be built reproducibly
- installation and rollback are documented
