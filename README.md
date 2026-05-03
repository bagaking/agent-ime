# agent-ime

`agent-ime` is a macOS input method for configurable subcommand templates and smart candidate expansion.

The first product target is a full macOS IME:

- users type triggers such as `review` or `revie`
- the IME offers configured template candidates
- committing a candidate expands it into a composed prompt or instruction
- templates are available across applications through the system input method

Voice input is intentionally deferred.

## Architecture

The project uses a Rust core plus a native macOS host:

- Rust owns template storage, trigger matching, candidate generation, and expansion.
- Swift owns InputMethodKit integration and macOS app lifecycle.
- Release packaging is tracked as a first-class target, not an afterthought.

## Specs

Read:

- [specs/CONSTITUTION.md](specs/CONSTITUTION.md)
- [specs/001-macos-template-ime/PRODUCT.md](specs/001-macos-template-ime/PRODUCT.md)
- [specs/001-macos-template-ime/TECH.md](specs/001-macos-template-ime/TECH.md)
- [specs/001-macos-template-ime/TASKS.md](specs/001-macos-template-ime/TASKS.md)
- [specs/001-macos-template-ime/VALIDATION.md](specs/001-macos-template-ime/VALIDATION.md)

## Development

```bash
cargo test
```

macOS host build scripts will be added as the InputMethodKit shell becomes concrete.

