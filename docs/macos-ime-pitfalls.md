---
title: macOS IME Pitfalls
sop:
  - Before changing `InputController`, read `docs/macos-ime-pitfalls.md` and verify the changed behavior against the listed IMK lifecycle traps.
  - Treat password, login, and Secure Event Input contexts as pass-through contexts unless a manual macOS test proves composition is safe there.
  - Any Backspace, Esc, Enter, or arrow-key fix must state whether the key is handled through `handle(_:client:)`, `didCommand(by:client:)`, or both.
---

# macOS IME Pitfalls

This page records project-level pitfalls found while building AgentIME as a real
macOS InputMethodKit input method.

## Secure Input And Login Windows

Observed behavior:

- At login or password-style fields, AgentIME can be selectable but candidate UI
  may not appear.
- Marked text behavior can become surprising: a user may need to commit one
  letter at a time, or see duplicated characters after pressing Return.

Working rule:

- Do not assume normal InputMethodKit composition works in login, password, or
  Secure Event Input contexts.
- When Secure Event Input is active, the input method should avoid custom
  composition and candidate UI, and should pass ordinary text through to the host
  as plain input.
- Login reliability is more important than template or pinyin behavior. The user
  must be able to type a password without depending on AgentIME state.

Implementation notes:

- Swift can query `IsSecureEventInputEnabled()` from `Carbon.HIToolbox`.
- Secure-input pass-through should happen before appending to `composition`.
- If composition already exists when a secure context is detected, clear the
  custom candidate panel and commit or discard deliberately; do not leave a
  hidden composition that requires Return to progress.

Validation:

- Enable AgentIME, focus a password field, and type ASCII text. Text should pass
  through without opening the candidate panel.
- On the login window, AgentIME must not trap the user in a one-letter
  composition loop.
- Normal apps should still support pinyin, prompt templates, Backspace editing,
  arrows, Space, Enter, and Esc after leaving secure input.

## Backspace Can Leave Composition Unexpectedly

Observed behavior:

- Typing `cs` can show Chinese candidates such as `测试`.
- Pressing Backspace may hide the candidate panel or leave the candidate editing
  state instead of showing a shorter composition such as `c`.

Working rule:

- Backspace during composition must be consumed by the input method.
- A non-empty composition after deletion must remain in AgentIME state and keep
  the custom panel visible, even when there are no selectable candidates.
- The composition bar is the fallback UI. It should not depend on Rime returning
  candidates.

Implementation notes:

- InputMethodKit can dispatch special keys through `handle(_:client:)`,
  `inputText(_:key:modifiers:client:)`, and `didCommand(by:client:)` depending
  on the host app.
- A Backspace fix must not blindly delete in every callback path. If two
  callbacks can observe the same physical key, one path should consume the other
  or both should route through a single state transition.
- Prefer panel-owned preedit over host-owned marked text for hosts that commit
  stale marked text during Backspace. The composition bar then becomes the
  visible preedit surface, and the host receives text only on explicit commit.
- If the candidate query returns no selectable results, call the composition-bar
  fallback instead of hiding the panel.

Validation:

- Type `cs`, press Backspace once, and verify the active composition becomes
  `c`, not an empty state and not committed host text.
- Type a longer pinyin string, press Backspace several times, and verify each
  press removes exactly one user-perceived character while composition remains
  active until empty.
- Press Backspace when composition is empty and verify the host app handles it.

## Candidate Panel Is Not The Composition State

Observed behavior:

- Candidate UI can disappear even though `composition` still has text.
- A hidden candidate panel can make the user think the input method has exited,
  even if marked text still exists in the host.

Working rule:

- `composition` is the source of truth for active input state.
- `currentCandidates` is only a candidate source cache.
- `currentCandidateDisplayItems` is only the visible selectable list.
- The panel should show a composition bar whenever `composition` is non-empty,
  even if the selectable list is empty.
- Host marked text is optional. If inline marked text causes stale partial input
  to be committed by the host, disable inline marked text and keep the preedit in
  the custom panel.

Implementation notes:

- Do not gate panel visibility only on selectable candidates.
- Original text belongs in the fixed composition bar and Enter behavior, not as a
  numbered selectable candidate.
- In panel-owned preedit mode, Backspace edits only `composition`; it must not
  call `setMarkedText` as part of normal deletion.
- Space should commit the default Rime candidate when one exists; the UI should
  make this visible with a `space` badge.

Validation:

- Type a one-letter input that has no useful candidate. The panel should still
  show the composition bar.
- Type an English prompt trigger. Original text should remain visible as
  composition; English and prompt candidates may appear as selectable rows.

## Arrow, Esc, Enter, And Space Need Explicit Contracts

Working rule:

- Left and Right move the panel-owned composition cursor by default.
- Left and Right page candidates only when the compatibility paging shortcut
  setting is enabled.
- PageUp and PageDown page candidates while composing.
- Up and Down move candidate selection while composing.
- Esc cancels composition without mutating the host field.
- Enter commits the raw composition text.
- Space commits the default Rime candidate when available, otherwise raw
  composition plus a space.

Implementation notes:

- Special keys must be handled before generic text composition.
- Function-key Unicode scalars must not be appended to `composition`.
- Host app behavior differs, so validate TextEdit, one browser input field, one
  terminal input field, one Electron app input field, and
  password/login/Secure Input contexts before treating an IMK change as stable.

Validation:

- Record whether each special key was handled through `handle(_:client:)`,
  `inputText(_:key:modifiers:client:)`, or `didCommand(by:client:)`.
- Validate plain Left/Right and Shift+Left/Right separately from
  Command/Option/Control + Arrow. Modified arrows can be dispatched as selector
  commands or host navigation shortcuts, so a fix for plain arrows does not
  prove modified arrows are safe.
- When a modified arrow is not explicitly supported by AgentIME, verify it is
  either passed through to the host or deliberately consumed with documented
  behavior. It must not append function-key characters to composition text.

## Diagnostics Must Be Privacy-Aware

Working rule:

- Diagnostics are for key-routing and state-transition evidence, not text
  capture.
- Diagnostic logging should be off by default and easy to disable.
- Disabling diagnostics should clear the in-memory buffer.
- Secure Input, password fields, login windows, clipboard content, selected
  text, and surrounding host text must never be logged.
- Automatic storage-time redaction is guaranteed only when macOS reports Secure
  Event Input. Password and login contexts must be validated as Secure Input
  before diagnostics are collected there; otherwise keep diagnostics disabled.

Allowed diagnostic evidence:

- normalized host category or bundle id outside password/login contexts and
  outside Secure Input
- Secure Input boolean
- IMK route name
- normalized key name and modifier flags
- composition active/empty state, cursor index, and composition length
- candidate count, selected index, page index, and visible limit
- relevant non-secret settings snapshot

Forbidden diagnostic evidence:

- raw composition text
- committed text
- candidate body text
- Prompt template body text
- clipboard or selected host content
- API keys, secrets, or absolute local filesystem paths
