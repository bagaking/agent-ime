#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: ./scripts/install-dev.sh [--dry-run] [--skip-build]

Build and install AgentIME for the current macOS user.

Options:
  --dry-run     Print the install plan without building, copying, or backing up.
  --skip-build  Install the existing target/macos/AgentIME.app artifact.
  -h, --help    Show this help.

Environment:
  AGENT_IME_APP          Source app path. Defaults to target/macos/AgentIME.app.
  AGENT_IME_INSTALL_DIR  Install directory. Defaults to ~/Library/Input Methods.
EOF
}

DRY_RUN=0
SKIP_BUILD=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run)
      DRY_RUN=1
      ;;
    --skip-build)
      SKIP_BUILD=1
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 64
      ;;
  esac
  shift
done

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="AgentIME.app"
APP="${AGENT_IME_APP:-$ROOT/target/macos/$APP_NAME}"
INSTALL_DIR="${AGENT_IME_INSTALL_DIR:-$HOME/Library/Input Methods}"
DEST="$INSTALL_DIR/$APP_NAME"
BACKUP_DIR="$INSTALL_DIR/.AgentIME.backups"
TIMESTAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP_APP="$BACKUP_DIR/AgentIME.$TIMESTAMP.app"
TMP_DEST="$INSTALL_DIR/.AgentIME.$TIMESTAMP.tmp.app"

bundle_executable() {
  /usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$1/Contents/Info.plist"
}

print_verification_steps() {
  local installed_executable="$1"
  cat <<EOF
Verification:
  plutil -lint "$DEST/Contents/Info.plist"
  test -x "$DEST/Contents/MacOS/$installed_executable"
  /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$DEST/Contents/Info.plist"

Then enable AgentIME in System Settings > Keyboard > Input Sources.
If macOS keeps the previous input method process alive, log out and back in
before testing the new build.
EOF
}

if [[ "$DRY_RUN" == "1" ]]; then
  echo "Dry run development install plan:"
  if [[ "$SKIP_BUILD" == "1" ]]; then
    echo "  build: skipped by --skip-build"
  else
    echo "  build: $ROOT/scripts/build-macos-host.sh"
  fi
  echo "  source app: $APP"
  echo "  install dir: $INSTALL_DIR"
  echo "  destination: $DEST"
  if [[ -e "$DEST" ]]; then
    echo "  existing install: would move to $BACKUP_APP"
  else
    echo "  existing install: none detected"
  fi
  echo "  copy: would copy source app to destination"
  echo "Verification:"
  echo "  plutil -lint \"$DEST/Contents/Info.plist\""
  echo "  EXECUTABLE_NAME=\"\$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' \"$DEST/Contents/Info.plist\")\""
  echo "  test -x \"$DEST/Contents/MacOS/\$EXECUTABLE_NAME\""
  echo "  /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' \"$DEST/Contents/Info.plist\""
  echo
  echo "Then enable AgentIME in System Settings > Keyboard > Input Sources."
  echo "If macOS keeps the previous input method process alive, log out and back in"
  echo "before testing the new build."
  exit 0
fi

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "AgentIME development install is only supported on macOS." >&2
  exit 1
fi

if [[ "$SKIP_BUILD" == "0" ]]; then
  "$ROOT/scripts/build-macos-host.sh"
fi

if [[ ! -d "$APP" ]]; then
  echo "Source app does not exist: $APP" >&2
  echo "Run ./scripts/build-macos-host.sh or omit --skip-build." >&2
  exit 1
fi

if [[ ! -f "$APP/Contents/Info.plist" ]]; then
  echo "Source app is missing Contents/Info.plist: $APP" >&2
  exit 1
fi

EXECUTABLE_NAME="$(bundle_executable "$APP")"

if [[ ! -x "$APP/Contents/MacOS/$EXECUTABLE_NAME" ]]; then
  echo "Source app is missing executable Contents/MacOS/$EXECUTABLE_NAME: $APP" >&2
  exit 1
fi

mkdir -p "$INSTALL_DIR"

rm -rf "$TMP_DEST"
/usr/bin/ditto "$APP" "$TMP_DEST"

plutil -lint "$TMP_DEST/Contents/Info.plist" >/dev/null
TMP_EXECUTABLE_NAME="$(bundle_executable "$TMP_DEST")"
test -x "$TMP_DEST/Contents/MacOS/$TMP_EXECUTABLE_NAME"

if [[ -e "$DEST" ]]; then
  mkdir -p "$BACKUP_DIR"
  mv "$DEST" "$BACKUP_APP"
  echo "Backed up existing install to $BACKUP_APP"
fi

mv "$TMP_DEST" "$DEST"

echo "Installed $DEST"
print_verification_steps "$TMP_EXECUTABLE_NAME"

if pgrep -x AgentIME >/dev/null 2>&1; then
  echo
  echo "AgentIME is currently running. Log out and back in if macOS does not load the new build."
fi
