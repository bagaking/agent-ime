# Release And Installation Notes For AgentIME

Created: 2026-05-03

## Current Release State

The project can currently build:

- Rust core tests
- Rust FFI tests
- a macOS `AgentIME.app` host linked to the Rust static library
- local development install and uninstall scripts for the current user
- a fail-closed signed packaging script for Developer ID releases

The remaining release work is manual: validate InputMethodKit registration and
candidate behavior across applications, then run the signed packaging path with
Apple Developer credentials on a clean macOS user.

The current release architecture policy is explicit: release packages are
`arm64` by default. Set `AGENT_IME_RELEASE_ARCH=x86_64` only when building on a
machine and toolchain that can produce and validate an Intel app. Universal
packages are intentionally deferred until the build script grows a two-arch
`lipo` flow.

## Development Build

```bash
cargo test
./scripts/build-macos-host.sh
./scripts/verify-app-bundle.sh target/macos/AgentIME.app
```

Output:

```text
target/macos/AgentIME.app
```

`build-macos-host.sh` builds `arm64` by default and verifies the resulting app
architecture. Override with:

```bash
AGENT_IME_ARCH=x86_64 ./scripts/build-macos-host.sh
```

The matching Rust target must be installed with `rustup target add`.

The build also renders `macos/AgentIME/Assets/AgentIME.svg` and
`macos/AgentIME/Assets/AgentIMEMenu.svg` into macOS icon resources. It requires
`rsvg-convert`, `iconutil`, `tiffutil`, and `sips` on `PATH`.

The build links against Homebrew `librime` at compile time:

```bash
brew install librime
```

`build-macos-host.sh` then bundles `librime` and its Homebrew dylib closure into
`AgentIME.app/Contents/Frameworks` and rewrites install names to `@rpath/...`.
It also bundles OpenCC data under `AgentIME.app/Contents/Resources/opencc`.
`verify-app-bundle.sh` fails if the final app still references Homebrew dylib
paths.

Rime schema data is bundled under `macos/AgentIME/Resources/rime`. Generated
Rime build and user data are written to:

```text
~/Library/Application Support/AgentIME/Rime/
```

Local development builds may be unsigned while IME behavior is still under active
development. macOS may still require the user to approve the input method in
System Settings before it can be selected.

## Local Development Install

Install for the current macOS user:

```bash
./scripts/install-dev.sh --dry-run
./scripts/install-dev.sh
```

The install script builds `target/macos/AgentIME.app`, backs up any existing
development install, copies the app to the user input methods folder, registers
the bundle with Text Input Services, adds its input mode to the current user's
enabled input source list, and restarts macOS Text Input menu agents:

```text
~/Library/Input Methods/AgentIME.app
```

Use `--skip-build` to install an existing build artifact:

```bash
./scripts/install-dev.sh --skip-build
```

After installing:

```bash
plutil -lint "$HOME/Library/Input Methods/AgentIME.app/Contents/Info.plist"
EXECUTABLE_NAME="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$HOME/Library/Input Methods/AgentIME.app/Contents/Info.plist")"
test -x "$HOME/Library/Input Methods/AgentIME.app/Contents/MacOS/$EXECUTABLE_NAME"
/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$HOME/Library/Input Methods/AgentIME.app/Contents/Info.plist"
swift ./scripts/check-input-source.swift --register "$HOME/Library/Input Methods/AgentIME.app"
```

Then confirm AgentIME in System Settings > Keyboard > Input Sources. If macOS
does not show AgentIME immediately, quit and reopen System Settings after the
install script refreshes Text Input services. Log out and back in only if macOS
keeps an old input source cache or input method process alive.

## Local Development Uninstall And Rollback

Remove the current development install:

```bash
./scripts/uninstall-dev.sh --dry-run
./scripts/uninstall-dev.sh
```

Restore the newest backup created by `install-dev.sh`:

```bash
./scripts/uninstall-dev.sh --dry-run --rollback
./scripts/uninstall-dev.sh --rollback
```

Backups are stored under:

```text
~/Library/Application Support/AgentIME/Input Method Backups/
```

After uninstalling, remove AgentIME from System Settings > Keyboard > Input
Sources if it is still listed. Log out and back in if macOS keeps an old
`AgentIME` process alive.

## Dry-Run Release Packaging

Inspect the current release packaging plan:

```bash
./scripts/package-release.sh --dry-run
```

To inspect an existing app artifact without rebuilding:

```bash
./scripts/package-release.sh --dry-run --skip-build
```

The dry-run verifies the app bundle exists, verifies the bundled Rime/OpenCC
runtime surface, reads the bundle id and version from `Info.plist`, prints the
signed packaging commands, and reports whether signing and notarization
environment variables are present. It does not create a release installer.

## Unsigned System-Level Development Package

For local testing of System Settings behavior, build an unsigned development
package:

```bash
./scripts/package-dev.sh
```

The package is written to:

```text
target/dist/AgentIME-dev.pkg
```

It installs AgentIME to `/Library/Input Methods/AgentIME.app`, matching the
system-wide location used by third-party input methods. This package is only for
local testing; public distribution must use the signed release packaging flow.

## Signed Release Packaging

Create a signed and notarized package:

```bash
export DEVELOPER_ID_APPLICATION="Developer ID Application: ..."
export DEVELOPER_ID_INSTALLER="Developer ID Installer: ..."
export NOTARYTOOL_PROFILE="agent-ime-notary"
./scripts/package-release.sh
```

The non-dry-run script fails closed if any signing/notarization input is missing.
When credentials are present, it:

1. builds the app
2. verifies the app matches the declared release architecture
3. signs and verifies the app
4. prepares a clean package root
5. writes package scripts for preinstall backup, user-level duplicate cleanup,
   and postinstall validation
6. builds a component package
7. signs the installer package
8. submits notarization and waits
9. staples and validates the package
10. runs `spctl` install assessment

## Unsigned Dev Builds Vs Signed Releases

Unsigned or ad-hoc development builds are appropriate for local iteration when
installed under the current user's `~/Library/Input Methods/` directory. They are
not suitable for public distribution.

Public distribution should use a signed and notarized installer package. A
release pipeline should produce an installer that installs to:

```text
/Library/Input Methods/AgentIME.app
```

The release package should be signed with a Developer ID Installer certificate,
and the contained app should be signed with a Developer ID Application
certificate using the hardened runtime.

The installer backs up an existing system-wide AgentIME app before replacement:

```text
/Library/Input Methods/.AgentIME.backups/AgentIME.<timestamp>.app
```

System-wide uninstall after testing:

```bash
sudo rm -rf "/Library/Input Methods/AgentIME.app"
sudo pkgutil --forget dev.bagaking.inputmethod.AgentIME.pkg.component
```

System-wide rollback from the newest backup:

```bash
LATEST_BACKUP="$(find "/Library/Input Methods/.AgentIME.backups" -maxdepth 1 -type d -name 'AgentIME.*.app' -print | LC_ALL=C sort | tail -n 1)"
test -n "$LATEST_BACKUP"
sudo rm -rf "/Library/Input Methods/AgentIME.app"
sudo ditto "$LATEST_BACKUP" "/Library/Input Methods/AgentIME.app"
```

After uninstall or rollback, remove and re-add AgentIME in System Settings >
Keyboard > Input Sources if macOS still shows stale metadata, then log out and
back in if the old input method process remains alive.

## Public Release Requirements

Before a stable release package:

- Rust bridge is linked into the host app
- template config is loaded from Application Support
- candidate selection and key routing are validated in TextEdit, browser,
  terminal, Electron, and password/login/Secure Input contexts
- the app bundle is signed with Developer ID Application
- Rime/OpenCC runtime files are bundled and do not reference Homebrew paths
- the installer package is signed with Developer ID Installer
- the installer package is notarized and stapled
- install, upgrade, uninstall, and rollback are tested on a clean macOS user
- updates preserve user templates

## Signing And Notarization Inputs

The release packaging script expects these environment variables for the signed
path:

```text
DEVELOPER_ID_APPLICATION
DEVELOPER_ID_INSTALLER
NOTARYTOOL_PROFILE
```

The signed path performs these commands after preparing the pkgroot and package
scripts:

```bash
codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID_APPLICATION" target/macos/AgentIME.app
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' target/macos/AgentIME.app/Contents/Info.plist)"
BUNDLE_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' target/macos/AgentIME.app/Contents/Info.plist)"
pkgbuild --root target/dist/pkgroot --scripts target/dist/pkg-scripts --install-location "/" --identifier "$BUNDLE_ID.pkg.component" --version "$BUNDLE_VERSION" target/dist/AgentIME-component.pkg
productbuild --package target/dist/AgentIME-component.pkg --sign "$DEVELOPER_ID_INSTALLER" target/dist/AgentIME.pkg
xcrun notarytool submit target/dist/AgentIME.pkg --keychain-profile "$NOTARYTOOL_PROFILE" --wait
xcrun stapler staple target/dist/AgentIME.pkg
spctl -a -vv -t install target/dist/AgentIME.pkg
```

The concrete bundle id and version should come from
`target/macos/AgentIME.app/Contents/Info.plist` at packaging time.
