# SOP

This page is generated from optional frontmatter in shared knowledge pages.
Do not hand-edit it directly.

## Update Rules
- Refresh this page with `sh "$BAGAKIT_LIVING_KNOWLEDGE_SKILL_DIR/scripts/bagakit-living-knowledge.sh" index --root .`.
- Add or update route guidance in page frontmatter under `sop:` and optional `directives:`.
- Keep items short, concrete, and scoped to the source page.

## Sources
- shared root: `docs`
- system root: `docs`

## SOP Items

### AgentIME Engineering Handoff
Source: `docs/engineering-handoff.md`
- Before adding AI or prompt-ranking behavior, finish the IME foundation pass described in `docs/engineering-handoff.md`.
- Treat prompt templates and AI results as candidate sources layered on top of normal IME behavior, not as replacements for normal typing.
- Any change to Backspace, Esc, Enter, Space, or arrow keys must be validated against `docs/macos-ime-pitfalls.md`.

### macOS IME Pitfalls
Source: `docs/macos-ime-pitfalls.md`
- Before changing `InputController`, read `docs/macos-ime-pitfalls.md` and verify the changed behavior against the listed IMK lifecycle traps.
- Treat password, login, and Secure Event Input contexts as pass-through contexts unless a manual macOS test proves composition is safe there.
- Any Backspace, Esc, Enter, or arrow-key fix must state whether the key is handled through `handle(_:client:)`, `didCommand(by:client:)`, or both.

### Maintaining Reusable Items
Source: `docs/norms-maintaining-reusable-items.md`
- When one pattern, checklist, or example becomes a stable project default, add or update the matching reusable-items catalog entry in the same change.
- When reusable-items route guidance changes, refresh `docs/must-sop.md` by running `sh "$BAGAKIT_LIVING_KNOWLEDGE_SKILL_DIR/scripts/bagakit-living-knowledge.sh" index --root .`.

### Reusable Items - Knowledge
Source: `docs/notes-reusable-items-knowledge.md`
- Update this catalog when one note, index, or query pattern becomes worth reusing across tasks.
- Keep source-of-truth links current and remove duplicate entries.
