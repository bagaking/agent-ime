# agent-ime

`agent-ime` is a macOS input method for configurable subcommand templates and smart candidate expansion.

The first product target is a full macOS IME:

- users type triggers such as `review`, `revie`, `评审`, or `pingshen`
- the IME offers normal Rime Chinese candidates and configured template candidates
- committing a candidate expands it into a composed prompt or instruction
- templates are available across applications through the system input method

Voice input is intentionally deferred.

## Architecture

The project uses a Rust core plus a native macOS host:

- Rust owns template storage, trigger matching, candidate generation, and expansion.
- librime owns normal Chinese conversion for the first pinyin path.
- Swift owns InputMethodKit integration and macOS app lifecycle.
- Release packaging is tracked as a first-class target, not an afterthought.

## Specs

Read:

- [specs/CONSTITUTION.md](specs/CONSTITUTION.md)
- [specs/001-macos-template-ime/PRODUCT.md](specs/001-macos-template-ime/PRODUCT.md)
- [specs/001-macos-template-ime/TECH.md](specs/001-macos-template-ime/TECH.md)
- [specs/001-macos-template-ime/TASKS.md](specs/001-macos-template-ime/TASKS.md)
- [specs/001-macos-template-ime/VALIDATION.md](specs/001-macos-template-ime/VALIDATION.md)
- [docs/adr/0001-rust-core-swift-inputmethodkit-host.md](docs/adr/0001-rust-core-swift-inputmethodkit-host.md)
- [docs/config.md](docs/config.md)

## Development

```bash
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test
./scripts/build-macos-host.sh
./scripts/verify-app-bundle.sh target/macos/AgentIME.app
./scripts/package-dev.sh --skip-build
./scripts/package-release.sh --dry-run --skip-build
```

The built app is:

```text
target/macos/AgentIME.app
```

The default macOS build and release policy is `arm64`. Override deliberately
with `AGENT_IME_ARCH=x86_64` for development builds or
`AGENT_IME_RELEASE_ARCH=x86_64` for release packaging after installing the
matching Rust target.

The macOS host build renders app and input-menu icons from SVG sources, so
`rsvg-convert`, `iconutil`, and `tiffutil` must be available.
It links against Homebrew `librime` at build time:

```bash
brew install librime
```

The build copies librime and its runtime dylib closure into the app bundle, so
the installed input method does not depend on `/opt/homebrew` at launch time.

Local development install:

```bash
./scripts/install-dev.sh --dry-run
./scripts/install-dev.sh
```

User templates are loaded from:

```text
~/Library/Application Support/AgentIME/templates.json
```

If that file does not exist, the app falls back to the bundled example templates.
Chinese triggers and pinyin aliases are supported by the same template config.
Normal pinyin-to-Chinese candidates are provided by bundled Rime schema data
under `macos/AgentIME/Resources/rime`; OpenCC runtime data is bundled into the
built app.
Committed template ids are recorded in `usage.json` to lightly boost repeated
intent choices without storing typed text or application content.
Candidate density, compatibility paging shortcuts, prompt visibility, usage
history, and redacted diagnostics are loaded from
`~/Library/Application Support/AgentIME/settings.json`, with bundled defaults
from `examples/settings.json`. Fresh defaults keep Left/Right for composition
cursor movement and use PageUp/PageDown for candidate paging; existing user
settings can preserve the older Left/Right paging behavior until changed.
Release details are in [docs/release.md](docs/release.md).

## Current Gaps

- Manual IME validation is still required across TextEdit, browser, terminal,
  Electron, and password/login/Secure Input contexts.
- Signed release packaging requires Apple Developer signing identities and a notarytool profile.
- Context-aware recommendations and voice input are intentionally deferred.
