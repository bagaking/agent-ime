#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ARCH="${AGENT_IME_ARCH:-arm64}"
BUILD_DIR="$ROOT/target/macos/AgentIME.app"
TMP_BUILD_DIR="$ROOT/target/macos/AgentIME.app.tmp"
CONTENTS_DIR="$TMP_BUILD_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
FRAMEWORKS_DIR="$CONTENTS_DIR/Frameworks"
FFI_HEADER="$ROOT/crates/agent_ime_ffi/include/agent_ime_ffi.h"

case "$ARCH" in
  arm64)
    RUST_TARGET="aarch64-apple-darwin"
    SWIFT_TARGET="arm64-apple-macosx14.0"
    ;;
  x86_64)
    RUST_TARGET="x86_64-apple-darwin"
    SWIFT_TARGET="x86_64-apple-macosx14.0"
    ;;
  *)
    echo "Unsupported AGENT_IME_ARCH: $ARCH" >&2
    echo "Supported values: arm64, x86_64" >&2
    exit 64
    ;;
esac

if ! rustup target list --installed | grep -qx "$RUST_TARGET"; then
  echo "Missing Rust target: $RUST_TARGET" >&2
  echo "Install it with: rustup target add $RUST_TARGET" >&2
  exit 1
fi

FFI_LIB="$ROOT/target/$RUST_TARGET/release/libagent_ime_ffi.a"
RIME_LIB_DIR="$(pkg-config --libs-only-L rime 2>/dev/null | tr ' ' '\n' | sed -n 's/^-L//p' | head -n 1)"
if [[ -z "$RIME_LIB_DIR" ]]; then
  RIME_LIB_DIR="/opt/homebrew/lib"
fi

"$ROOT/scripts/build-icons.sh"

rm -rf "$TMP_BUILD_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR" "$FRAMEWORKS_DIR"

MACOSX_DEPLOYMENT_TARGET=14.0 cargo build -p agent_ime_ffi --release --target "$RUST_TARGET"

swiftc \
  -target "$SWIFT_TARGET" \
  -framework Cocoa \
  -framework InputMethodKit \
  -import-objc-header "$FFI_HEADER" \
  "$ROOT/macos/AgentIME/Sources/main.swift" \
  "$ROOT/macos/AgentIME/Sources/AppDelegate.swift" \
  "$ROOT/macos/AgentIME/Sources/CandidatePanel.swift" \
  "$ROOT/macos/AgentIME/Sources/CompositionState.swift" \
  "$ROOT/macos/AgentIME/Sources/InputDiagnostics.swift" \
  "$ROOT/macos/AgentIME/Sources/InputSettings.swift" \
  "$ROOT/macos/AgentIME/Sources/InputSettingsWindowController.swift" \
  "$ROOT/macos/AgentIME/Sources/InputController.swift" \
  "$ROOT/macos/AgentIME/Sources/RustBridge.swift" \
  "$FFI_LIB" \
  -L "$RIME_LIB_DIR" \
  -Xlinker -rpath \
  -Xlinker "@executable_path/../Frameworks" \
  -lrime \
  -lc++ \
  -o "$MACOS_DIR/AgentIME"

cp "$ROOT/macos/AgentIME/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"
/usr/bin/ditto "$ROOT/macos/AgentIME/Resources" "$RESOURCES_DIR"
rm -f "$RESOURCES_DIR/Info.plist"
cp "$ROOT/examples/templates.json" "$RESOURCES_DIR/templates.json"
cp "$ROOT/examples/settings.json" "$RESOURCES_DIR/settings.json"
"$ROOT/scripts/bundle-rime-runtime.sh" "$TMP_BUILD_DIR" "$RIME_LIB_DIR"

codesign --force --deep --sign - "$TMP_BUILD_DIR" >/dev/null
codesign --verify --deep --strict "$TMP_BUILD_DIR"
"$ROOT/scripts/verify-app-bundle.sh" "$TMP_BUILD_DIR"

BUILT_ARCHS="$(lipo -archs "$MACOS_DIR/AgentIME" 2>/dev/null || true)"
if [[ "$BUILT_ARCHS" != "$ARCH" ]]; then
  echo "Built executable arch mismatch: expected $ARCH, got ${BUILT_ARCHS:-unknown}" >&2
  exit 1
fi

rm -rf "$BUILD_DIR"
mv "$TMP_BUILD_DIR" "$BUILD_DIR"

echo "Built $BUILD_DIR ($ARCH)"
