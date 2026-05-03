# Release Notes For AgentIME

Created: 2026-05-03

## Current Release State

The project can currently build:

- Rust core tests
- Rust FFI tests
- a minimal macOS `AgentIME.app` host skeleton

The host is not yet a polished installable public release. The next release work is to connect the Swift bridge to the Rust static library, then validate InputMethodKit registration on macOS.

## Development Build

```bash
cargo test
./scripts/build-macos-host.sh
```

Output:

```text
target/macos/AgentIME.app
```

## Local Installation Target

macOS input methods are commonly installed under:

```text
~/Library/Input Methods/
```

Development install will copy:

```text
target/macos/AgentIME.app
```

to:

```text
~/Library/Input Methods/AgentIME.app
```

Then the user enables the input method in macOS input source settings.

## Public Release Requirements

Before a stable release package:

- Rust bridge is linked into the host app
- template config is loaded from Application Support
- candidate selection is validated in at least TextEdit and one non-Apple app
- package is signed
- package is notarized for distribution outside local development
- install and rollback are documented
- updates preserve user templates

## Signing And Notarization

Apple distribution outside local development requires code signing and, for normal public distribution, notarization.

The release script should eventually accept:

```text
DEVELOPER_ID_APPLICATION
DEVELOPER_ID_INSTALLER
NOTARYTOOL_PROFILE
```

Local development can use unsigned or ad-hoc signed builds while the IME behavior is still under active development.

