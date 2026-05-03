# VALIDATION: macOS Template IME

Created: 2026-05-03

## Automated Checks

```bash
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test
./scripts/build-macos-host.sh
./scripts/package-release.sh --dry-run
```

## Core Engine Checks

Required unit tests:

- exact trigger match
- prefix trigger match
- alias match
- deterministic ranking
- multi-part template expansion
- invalid config handling

## Manual macOS Checks

Required before release:

- install input method locally
- enable it in macOS input source settings
- select AgentIME from the input menu
- type `revie` in TextEdit
- verify `review` candidate appears
- type `评审`, `pingshen`, or `ps`
- verify the Chinese review candidate appears
- commit candidate
- verify expanded prompt text appears in TextEdit
- commit one Chinese candidate twice and verify `usage.json` contains only
  template id, use count, and timestamp
- test at least one non-Apple app
- uninstall or rollback cleanly

## Release Checks

Required before public distribution:

- app is signed
- package is notarized or notarization status is explicitly documented
- package installs to expected location
- user templates are not overwritten on update
- rollback instructions work

## Current Verified Commands

As of 2026-05-03:

```bash
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test
./scripts/build-macos-host.sh
./scripts/package-release.sh --dry-run --skip-build
```

These commands pass locally. Manual IME validation and signed notarized release
validation are still pending.
