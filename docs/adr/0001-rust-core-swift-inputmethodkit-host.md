# ADR 0001: Rust Core With Swift InputMethodKit Host

Date: 2026-05-03

## Status

Accepted.

## Context

AgentIME is a macOS input method for cross-application subcommand template expansion. The product must be a real macOS IME, not a CLI-only learning prototype.

InputMethodKit is the native macOS integration surface. The template engine should remain testable and reusable without macOS APIs.

## Decision

Use:

- Swift for the macOS InputMethodKit host and app lifecycle
- Rust for template configuration, validation, matching, ranking, and expansion
- a narrow C ABI between Swift and Rust

## Consequences

- Rust core can be tested with `cargo test`.
- Swift host can remain thin and focused on composition/candidate lifecycle.
- Release packaging must build and link the Rust static library before compiling the host app.
- Runtime bugs can appear at the InputMethodKit boundary, so local macOS validation remains required.
