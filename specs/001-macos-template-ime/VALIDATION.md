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
- press PageUp/PageDown while composing and verify the candidate panel stays
  visible while the candidate list pages
- with the default settings, press `[`/`]` and `-`/`=` while composing and verify
  they are inserted as ordinary composition text rather than treated as paging
  commands
- set `"left_right_paging_enabled": true`, restart AgentIME, then press
  `[`/`]` and `-`/`=` while composing and verify enabled paging shortcuts page
  candidates without committing text
- press Left/Right while composing and verify the composition cursor moves
  within the preedit text and does not page candidates by default
- verify pressing Backspace after candidates appear removes one composition
  character before the cursor, keeps panel-owned preedit active, and does not
  commit partial text into the host app
- type `cs`, press Backspace once, and verify the composition stays active as
  `c` instead of being deleted twice or committed to the host app
- create `~/Library/Application Support/AgentIME/settings.json` with
  `"visible_candidate_limit": 5`, restart AgentIME, and verify the candidate
  list pages after five selectable candidates
- set `"candidate_layout_density": "comfortable"`, restart AgentIME, and verify
  the candidate panel switches to the taller layout
- open the settings window and verify labels fit without clipping, especially
  the compatibility paging shortcut control
- set `"prompt_candidates_enabled": false`, restart AgentIME, and verify
  template candidates are hidden while normal Rime candidates still appear
- set `"usage_history_enabled": false`, restart AgentIME, commit a template,
  and verify no usage-history ranking or recording occurs
- set `"diagnostics_enabled": true`, restart AgentIME, reproduce one special-key
  route, and verify the menu can copy redacted diagnostics without raw
  composition text, committed text, candidate text, surrounding host context, or
  absolute local paths
- verify candidate window height follows the number of visible candidates
  without a large empty tail
- verify candidate window appears near the active text insertion point, not at
  screen center
- verify normal Chinese candidate rows do not show a redundant `[拼音]` tag
- press plain space with Rime candidates visible and verify the highlighted
  `space` candidate is committed
- press Esc while composing and verify the composition is cancelled without
  changing the underlying app selection or text
- verify Backspace, Esc, Enter, and Left/Right behave the same in hosts that
  dispatch through `handle(_:client:)` and hosts that dispatch through
  `didCommand(by:client:)`
- type `pingshen` again, select one normal Chinese candidate, and verify Chinese
  text is committed
- type `pingshen`, press Backspace several times, and verify panel-owned preedit
  and the candidate window remain active until the composition becomes empty
- type `pingshen`, move the composition cursor left twice, insert `g` in the
  middle, and verify the full composition updates while the panel remains
  visible
- with the cursor in the middle of a composition, press Backspace and verify only
  the character before the cursor is removed while the panel remains visible
- with the cursor in the middle of a composition, press Delete/Forward Delete
  and verify only the character after the cursor is removed while the panel
  remains visible
- press arrow keys while composing and verify they move selection/cursor or pass
  through without adding arrow/function-key characters to composition text
- verify plain Left/Right, Shift+Left/Right, and Command/Option/Control + Arrow
  as separate cases; record whether each route is handled through
  `handle(_:client:)`, `inputText(_:key:modifiers:client:)`, or
  `didCommand(by:client:)`
- commit candidate
- verify expanded prompt text appears in TextEdit
- commit one Chinese candidate twice and verify `usage.json` contains only
  template id, use count, and timestamp
- test TextEdit, one browser input field, one terminal input field, one Electron
  app input field, and password/login/Secure Input contexts
- uninstall or rollback cleanly

## Release Checks

Required before public distribution:

- app is signed
- package is notarized or notarization status is explicitly documented
- package installs to expected location
- user templates are not overwritten on update
- rollback instructions work

## Current Verified Commands

As of the IME foundation state-machine pass:

```bash
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test
./scripts/build-macos-host.sh
./scripts/verify-app-bundle.sh target/macos/AgentIME.app
./scripts/package-dev.sh --skip-build
git diff --check
```

These commands pass locally. Manual IME validation and signed notarized release
validation are still pending.

## Key Handling Contracts

Intended foundation behavior:

- Backspace edits composition before the cursor and is consumed while composition
  is non-empty.
- Esc cancels composition without mutating host text or selection.
- Enter commits the raw composition text.
- Space commits the highlighted/default candidate; without candidates it commits
  raw composition plus a space.
- PageUp/PageDown page candidates.
- Bracket/equal paging shortcuts (`[`/`]`, `-`/`=`) page candidates when enabled.
- Left/Right move the composition cursor by default; candidate paging should use
  PageUp/PageDown or bracket/equal shortcuts.

Backspace, Esc, Enter, and arrow-key fixes must be validated through both
`handle(_:client:)` and `didCommand(by:client:)`, because macOS hosts can
dispatch the same physical key through either path.

## Privacy-Aware Diagnostics Evidence

When reproducing IME routing bugs, collect only state and route evidence:

- app category or bundle id outside password/login contexts and outside Secure
  Input
- Secure Input boolean
- IMK entry point used for each special key
- normalized key name and modifier flags
- composition active/empty state, cursor index, and composition length
- candidate count, page index, selected index, and visible limit
- relevant settings snapshot, excluding secrets

Do not collect raw composition text, committed text, candidate body text,
Prompt template body text, clipboard content, selected host text, surrounding
host context, API keys, passwords, Secure Input content, or absolute local
paths.

Minimum diagnostic replay before closing a key-routing bug:

- TextEdit, browser, terminal, Electron, and password/login/Secure Input cases
  are covered when the bug touches key routing or composition lifecycle.
- Backspace, Esc, Enter, Space, PageUp/PageDown, plain Left/Right, and modified
  Left/Right evidence recorded.
- Record the route observed for each host and key. If a host never emits one of
  `handle(_:client:)`, `inputText(_:key:modifiers:client:)`, or
  `didCommand(by:client:)`, mark that route as not observed instead of claiming
  it passed.
- Settings-window smoke check recorded after changing visible labels or layout.
- Result states state whether the key was consumed by AgentIME or passed through
  to the host.
- Password/login diagnostics are collected only after the validator confirms the
  host is reporting Secure Event Input; otherwise diagnostics remain disabled in
  those contexts. Secure Input diagnostics show only `secure_input=true`, route,
  and result.
- Copying diagnostics writes the redacted report to the general pasteboard.
- Diagnostics disabled again after the reproduction unless active follow-up
  debugging still needs the in-memory route log.
