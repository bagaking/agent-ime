# AgentIME Implementation Team Plan

Created: 2026-05-03

## Goal

Move AgentIME from skeleton to a working macOS InputMethodKit implementation with:

- reusable Rust template core
- real Swift-to-Rust bridge
- more complete InputMethodKit session behavior
- practical local install and release packaging path
- multi-angle review before final completion

## Parallel Ownership

| Worker | Scope | Write Ownership |
|--------|-------|-----------------|
| A | Rust core engine | `crates/agent_ime_core/**`, `examples/**` |
| B | FFI and Swift bridge | `crates/agent_ime_ffi/**`, `macos/AgentIME/Sources/RustBridge.swift`, Rust-linking in `scripts/build-macos-host.sh` |
| C | InputMethodKit host behavior | `macos/AgentIME/Sources/InputController.swift`, `AppDelegate.swift`, `main.swift`, `Info.plist` |
| D | Install/release pipeline | `scripts/**`, `docs/**` excluding Rust-link internals where possible |
| Main | Integration and review orchestration | cross-slice fixes, tests, final commits |

## Integration Order

1. Core API from Worker A.
2. FFI and RustBridge from Worker B.
3. InputController integration from Worker C.
4. Install/release scripts from Worker D.
5. Full validation.
6. Multi-angle review.
7. Review fixes.
8. Commit sequence.

## Review Dimensions

Each review pass should cover:

- correctness
- architecture fit
- robustness
- complexity
- self-explanation
- craft/polish
- clarity of user/developer workflow
- release risk

## Quality Gates

Required commands before final:

```bash
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test
./scripts/build-macos-host.sh
./scripts/package-release.sh --dry-run
```

Manual IME validation is expected once local install works:

```text
install -> enable AgentIME -> TextEdit -> type revie -> candidate -> commit expanded template
```
