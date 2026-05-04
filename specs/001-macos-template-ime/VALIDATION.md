# VALIDATION: macOS Template IME

Created: 2026-05-03

## Automated Checks

```bash
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test
./scripts/build-macos-host.sh
./scripts/verify-app-bundle.sh target/macos/AgentIME.app
./scripts/package-dev.sh --skip-build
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
- verify the installed bundle exposes a visible `ComponentInputModeDict` mode
- verify macOS Text Input Services indexes AgentIME and its Template input mode
- verify AgentIME is present in the current user's enabled input source list
- select AgentIME from the input menu
- type `revie` in TextEdit
- verify original text appears in a fixed composition bar above numbered
  candidates
- press Enter and verify TextEdit receives `revie`
- press plain space and verify TextEdit receives `revie `, not the expanded
  review prompt
- type `revie` again, explicitly select the review template candidate, and
  verify expanded prompt text appears in TextEdit
- type `评审`, `pingshen`, or `ps`
- verify the Chinese review template candidate appears
- type `pingshen`
- verify normal Chinese candidates from Rime appear before original text and the
  prompt candidate
- type `cesh`
- verify `测试` or another plausible Chinese Rime candidate appears before the
  user completes `ceshi`
- type `wom` and `zhex`
- verify `我们` and `这些` appear before the final syllable is fully typed
- type `review`
- verify a selectable English candidate appears, and verify plain space still
  commits `review ` instead of expanding the prompt
- type abbreviated pinyin such as `wm`
- verify normal Chinese candidates from Rime appear
- verify original text does not consume a candidate number
- press left and right arrows while composing and verify the candidate panel
  stays visible while the candidate list pages
- verify pressing Backspace after candidates appear removes one composition
  character, keeps marked text active, and does not commit partial text into the
  host app
- type `cs`, press Backspace once, and verify the composition stays active as
  `c` instead of being deleted twice or committed to the host app
- create `~/Library/Application Support/AgentIME/settings.json` with
  `"visible_candidate_limit": 5`, restart AgentIME, and verify the candidate
  list pages after five selectable candidates
- set `"candidate_layout_density": "comfortable"`, restart AgentIME, and verify
  the candidate panel switches to the taller layout
- set `"prompt_candidates_enabled": false`, restart AgentIME, and verify
  template candidates are hidden while normal Rime candidates still appear
- set `"usage_history_enabled": false`, restart AgentIME, commit a template,
  and verify no usage-history ranking or recording occurs
- verify candidate window height follows the number of visible candidates
  without a large empty tail
- verify candidate window appears near the active text insertion point, not at
  screen center
- verify normal Chinese candidate rows do not show a redundant `[拼音]` tag
- press plain space with Rime candidates visible and verify the highlighted
  `space` candidate is committed
- press Esc while composing and verify the composition is cancelled without
  changing the underlying app selection or text
- type `pingshen` again, select one normal Chinese candidate, and verify Chinese
  text is committed
- type `pingshen`, press delete several times, and verify the marked text and
  candidate window remain active until the composition becomes empty
- press arrow keys while composing and verify they move selection or pass
  through without adding arrow/function-key characters to the marked text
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
./scripts/verify-app-bundle.sh target/macos/AgentIME.app
./scripts/package-release.sh --dry-run --skip-build
```

These commands pass locally. Manual IME validation and signed notarized release
validation are still pending.
