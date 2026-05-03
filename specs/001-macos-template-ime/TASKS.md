# TASKS: macOS Template IME

Created: 2026-05-03

## Commit Plan

The commit sequence should form the learning path:

1. core domain model
2. matching and ranking tests
3. template expansion
4. config loading
5. FFI surface
6. Swift InputMethodKit host skeleton
7. IME candidate and commit integration
8. packaging scripts

## T1: Rust Workspace And Core Model

Create a Rust workspace with `agent_ime_core`.

Acceptance:

- `cargo test` passes
- `Template`, `TemplateId`, `TemplateBody`, `Candidate`, and `Engine` exist
- no macOS APIs are used in core

Suggested commit message:

```text
Introduce the Rust template engine model
```

## T2: Candidate Matching And Ranking

Implement exact and prefix matching for triggers and aliases.

Acceptance:

- exact trigger beats prefix match
- alias match works
- prefix input `revie` can return template `review`
- ordering is deterministic
- tests cover tie-breakers

Suggested commit message:

```text
Add deterministic candidate matching for template triggers
```

## T3: Template Expansion

Implement static and ordered-part expansion.

Acceptance:

- a candidate can expand to final committed text
- multi-part template output preserves order
- expansion has unit tests

Suggested commit message:

```text
Expand selected templates into committed text
```

## T4: Configuration Loading

Load templates from JSON.

Acceptance:

- example config loads
- invalid config returns structured errors
- core tests do not depend on the user's home directory

Suggested commit message:

```text
Load template definitions from JSON config
```

## T5: FFI Boundary

Add `agent_ime_ffi` with a narrow C ABI.

Acceptance:

- Swift-callable functions are declared with stable C-compatible types
- returned strings have a matching free function
- FFI tests cover create/query/expand/free where practical

Suggested commit message:

```text
Expose the template engine through a narrow C ABI
```

## T6: macOS InputMethodKit Host Skeleton

Create the Swift host app/bundle structure.

Acceptance:

- host sources compile locally
- Info.plist contains input method metadata
- Swift bridge can link or prepare to link the Rust library

Suggested commit message:

```text
Add the macOS InputMethodKit host skeleton
```

## T7: IME Composition, Candidates, And Commit

Connect InputMethodKit composition events to Rust candidate query and expansion.

Acceptance:

- typing composition text queries Rust
- candidate selection expands the template
- committed text is inserted into the client application
- manual validation notes are updated

Suggested commit message:

```text
Connect macOS composition events to template candidates
```

## T8: Release Packaging

Add scripts and documentation for development install and release packaging.

Acceptance:

- local development install path is documented
- clean build script exists
- release package script has signing/notarization placeholders
- rollback/uninstall steps are documented

Suggested commit message:

```text
Document and script the macOS IME release package
```

