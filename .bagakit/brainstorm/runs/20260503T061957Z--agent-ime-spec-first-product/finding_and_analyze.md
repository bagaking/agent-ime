# Finding and Analyze: agent-ime-spec-first-product

- Status: complete

## Inputs Linked to Source
- Key source snippets:
  - User wants "完整的 macOS输入法".
  - Voice input is deferred.
  - Core feature is cross-application configurable subcommand templates, smart candidate suggestions, and composed template commit.
  - Learning should happen through clear implementation commits.
  - Final target is a stable, reliable, elegant release package.
- Evidence quality note:
  - Product direction is directly from user answers on 2026-05-03.
  - macOS platform notes were checked against Apple InputMethodKit and Apple signing/notarization documentation.

## Frontier Context
- Recent frontier signal 1:
  - macOS custom input methods use Apple's InputMethodKit surface.
- Recent frontier signal 2:
  - macOS public distribution outside local development needs a signing and notarization path.
- Optional frontier signal 3:
  - Rust is well-suited for the deterministic template engine, matching, expansion, persistence, and tests; Swift is the pragmatic host for InputMethodKit lifecycle.
- Known failure case or anti-pattern:
  - Building a CLI tutorial first would be easier, but would not validate macOS IME lifecycle or release packaging.
- Why this frontier context changes the option space:
  - The architecture must include a macOS host early while isolating core logic in Rust.

## Extracted Findings
| Finding | Evidence | Confidence (1-5) | Notes |
|---------|----------|------------------|-------|
| First target is a full macOS IME | User answer Q-001 | 5 | CLI-only path rejected by implication. |
| Voice is deferred | User answer Q-002 | 5 | Keep architecture extensible but do not implement voice now. |
| Core value is template-triggered intelligent input | User answer Q-002 | 5 | `review`/`revie` example drives matcher design. |
| Release package matters | User answer Q-004 | 5 | Packaging docs/scripts should start early. |

## Option Set (3-7)
| Option | Summary | Expected Impact | Complexity | Risks |
|--------|---------|-----------------|------------|-------|
| A | Rust core plus Swift InputMethodKit host | Full macOS IME while keeping product logic testable | Medium | FFI and IME runtime validation |
| B | All-Swift IME first, Rust later | Fastest native host path | Medium | Weak Rust learning/core portability |
| C | CLI or desktop prototype first | Fastest prototype | Low | Product-misaligned; delays IME risks |

## Decision Matrix
| Option | Impact(1-5) | Effort(1-5) | Risk(1-5) | Confidence(1-5) | Score |
|--------|-------------|-------------|-----------|------------------|-------|
| A | 5 | 4 | 3 | 4 | 2 |
| B | 3 | 3 | 3 | 3 | 0 |
| C | 2 | 2 | 4 | 2 | -2 |

## Recommended Direction
- Primary: Rust core plus Swift InputMethodKit host.
- Fallback: all-Swift host only if FFI blocks progress.
- Why:
  - This is the only path that satisfies complete macOS IME, testable smart-template engine, release package direction, and commit-based Rust learning.

## Open Questions
- Signing identity and notarization credentials are deferred until release packaging.
- Candidate window polish is deferred until Swift-to-Rust bridge integration works.

## Source Trace and Memory Safety
- Question cards: Q-001 through Q-005.
- Raw discussion entry refs: Entry 001, Entry 002.
- Canonical entity names:
  - `agent-ime`
  - macOS InputMethodKit host
  - Rust template engine
  - subcommand template
  - smart candidate
  - composed template commit
- Time anchors or absolute dates:
  - 2026-05-03

## Completion Gate
- [x] Frontier Context contains recent signals and at least one failure case or anti-pattern.
- [x] At least 3 materially different options were compared.
- [x] Primary and fallback choices are explicit.
- [x] Source trace and memory-safety notes are explicit for key entities and time-bound claims.
- [x] Stage status updated before moving to handoff.

