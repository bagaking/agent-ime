#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$ROOT/target/macos/AgentIME.app"
CONTENTS_DIR="$BUILD_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$BUILD_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

swiftc \
  -framework Cocoa \
  -framework InputMethodKit \
  "$ROOT/macos/AgentIME/Sources/main.swift" \
  "$ROOT/macos/AgentIME/Sources/AppDelegate.swift" \
  "$ROOT/macos/AgentIME/Sources/InputController.swift" \
  "$ROOT/macos/AgentIME/Sources/RustBridge.swift" \
  -o "$MACOS_DIR/AgentIME"

cp "$ROOT/macos/AgentIME/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"

echo "Built $BUILD_DIR"

