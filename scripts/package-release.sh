#!/usr/bin/env bash
set -euo pipefail

DRY_RUN=0
SKIP_BUILD=0

usage() {
  cat <<'EOF'
Usage: ./scripts/package-release.sh [--dry-run] [--skip-build]

Prepare or inspect the AgentIME release packaging pipeline.

Options:
  --dry-run     Build or inspect artifacts and print the release package plan.
  --skip-build  Reuse the existing target/macos/AgentIME.app artifact.
  -h, --help    Show this help.

Environment for signed release packaging:
  DEVELOPER_ID_APPLICATION  Developer ID Application signing identity.
  DEVELOPER_ID_INSTALLER    Developer ID Installer signing identity.
  NOTARYTOOL_PROFILE        notarytool keychain profile.
EOF
}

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
APP="$ROOT/target/macos/AgentIME.app"
DIST="$ROOT/target/dist"
PKG_ROOT="$DIST/pkgroot"
PKG_SCRIPTS="$DIST/pkg-scripts"
COMPONENT_PKG="$DIST/AgentIME-component.pkg"
INSTALLER_PKG="$DIST/AgentIME.pkg"
BUNDLE_ID=""
BUNDLE_VERSION=""
BUNDLE_EXECUTABLE=""
APP_ARCHS=""
RELEASE_ARCH="${AGENT_IME_RELEASE_ARCH:-arm64}"

require_app_artifact() {
  if [[ ! -d "$APP" ]]; then
    echo "Expected app artifact does not exist: $APP" >&2
    echo "Run ./scripts/build-macos-host.sh first or omit --skip-build." >&2
    exit 1
  fi

  if [[ ! -f "$APP/Contents/Info.plist" ]]; then
    echo "App artifact is missing Contents/Info.plist: $APP" >&2
    exit 1
  fi

  BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist")"
  BUNDLE_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
  BUNDLE_EXECUTABLE="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP/Contents/Info.plist")"

  if [[ ! -x "$APP/Contents/MacOS/$BUNDLE_EXECUTABLE" ]]; then
    echo "App artifact is missing executable Contents/MacOS/$BUNDLE_EXECUTABLE: $APP" >&2
    exit 1
  fi

  "$ROOT/scripts/verify-app-bundle.sh" "$APP"
  APP_ARCHS="$(lipo -archs "$APP/Contents/MacOS/$BUNDLE_EXECUTABLE" 2>/dev/null || true)"
}

print_prereq() {
  local name="$1"
  local value="${!name:-}"
  if [[ -n "$value" ]]; then
    echo "  $name: set"
  else
    echo "  $name: missing"
  fi
}

print_tool_prereq() {
  local name="$1"
  if command -v "$name" >/dev/null 2>&1; then
    echo "  $name: available"
  else
    echo "  $name: missing"
  fi
}

require_env() {
  local name="$1"
  local value="${!name:-}"
  if [[ -z "$value" ]]; then
    echo "Missing required environment variable: $name" >&2
    exit 1
  fi
}

prepare_pkgroot() {
  rm -rf "$PKG_ROOT"
  mkdir -p "$PKG_ROOT/Library/Input Methods"
  /usr/bin/ditto "$APP" "$PKG_ROOT/Library/Input Methods/AgentIME.app"
  plutil -lint "$PKG_ROOT/Library/Input Methods/AgentIME.app/Contents/Info.plist" >/dev/null
  test -x "$PKG_ROOT/Library/Input Methods/AgentIME.app/Contents/MacOS/$BUNDLE_EXECUTABLE"
  "$ROOT/scripts/verify-app-bundle.sh" "$PKG_ROOT/Library/Input Methods/AgentIME.app"
}

prepare_pkg_scripts() {
  rm -rf "$PKG_SCRIPTS"
  mkdir -p "$PKG_SCRIPTS"

  cat >"$PKG_SCRIPTS/preinstall" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

APP="/Library/Input Methods/AgentIME.app"
BACKUP_DIR="/Library/Input Methods/.AgentIME.backups"
TIMESTAMP="$(date +%Y%m%d-%H%M%S)"

if [[ -e "$APP" ]]; then
  mkdir -p "$BACKUP_DIR"
  /usr/bin/ditto "$APP" "$BACKUP_DIR/AgentIME.$TIMESTAMP.app"
fi
EOF

  cat >"$PKG_SCRIPTS/postinstall" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

APP="/Library/Input Methods/AgentIME.app"
INFO_PLIST="$APP/Contents/Info.plist"
EXECUTABLE_NAME="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$INFO_PLIST")"
VISIBLE_MODE="$(/usr/libexec/PlistBuddy -c 'Print :ComponentInputModeDict:tsVisibleInputModeOrderedArrayKey:0' "$INFO_PLIST")"
MODE_SOURCE_ID="$(/usr/libexec/PlistBuddy -c "Print :ComponentInputModeDict:tsInputModeListKey:$VISIBLE_MODE:TISInputSourceID" "$INFO_PLIST")"
MODE_VISIBLE="$(/usr/libexec/PlistBuddy -c "Print :ComponentInputModeDict:tsInputModeListKey:$VISIBLE_MODE:tsInputModeIsVisibleKey" "$INFO_PLIST")"
CONSOLE_USER="$(/usr/bin/stat -f '%Su' /dev/console 2>/dev/null || true)"
TIMESTAMP="$(date +%Y%m%d-%H%M%S)"

plutil -lint "$INFO_PLIST" >/dev/null
test -x "$APP/Contents/MacOS/$EXECUTABLE_NAME"
test -s "$APP/Contents/Resources/templates.json"
test -s "$APP/Contents/Resources/settings.json"
ruby -rjson -e '
settings = JSON.parse(File.read(ARGV.fetch(0)))
abort("settings.json diagnostics_enabled must default to false in bundled settings") unless settings["diagnostics_enabled"] == false
' "$APP/Contents/Resources/settings.json"
test -s "$APP/Contents/Resources/rime/luna_pinyin_simp.schema.yaml"
test -s "$APP/Contents/Resources/opencc/t2s.json"
test -s "$APP/Contents/Frameworks/librime.1.dylib"
test "$MODE_SOURCE_ID" = "$VISIBLE_MODE"
test "$MODE_VISIBLE" = "true"

killall AgentIME TextInputMenuAgent TextInputSwitcher imklaunchagent cfprefsd >/dev/null 2>&1 || true

if [[ -n "$CONSOLE_USER" && "$CONSOLE_USER" != "root" && "$CONSOLE_USER" != "loginwindow" ]]; then
  USER_HOME="$(/usr/bin/dscl . -read "/Users/$CONSOLE_USER" NFSHomeDirectory 2>/dev/null | /usr/bin/awk '{print $2}')"
  USER_APP="$USER_HOME/Library/Input Methods/AgentIME.app"
  if [[ -n "$USER_HOME" && -e "$USER_APP" ]]; then
    BACKUP_DIR="$USER_HOME/Library/Application Support/AgentIME/Input Method Backups"
    mkdir -p "$BACKUP_DIR"
    /usr/bin/ditto "$USER_APP" "$BACKUP_DIR/AgentIME.$TIMESTAMP.app"
    rm -rf "$USER_APP"
    /usr/sbin/chown -R "$CONSOLE_USER:staff" "$BACKUP_DIR" || true
  fi
fi
EOF

  chmod 755 "$PKG_SCRIPTS/preinstall" "$PKG_SCRIPTS/postinstall"
}

if [[ "$SKIP_BUILD" == "0" ]]; then
  export AGENT_IME_ARCH="$RELEASE_ARCH"
  "$ROOT/scripts/build-macos-host.sh"
fi

require_app_artifact

if [[ "$APP_ARCHS" != "$RELEASE_ARCH" ]]; then
  echo "App architecture mismatch: expected $RELEASE_ARCH, got ${APP_ARCHS:-unknown}" >&2
  echo "Rebuild with AGENT_IME_RELEASE_ARCH=$RELEASE_ARCH or choose a matching release architecture." >&2
  exit 1
fi

mkdir -p "$DIST"

if [[ "$DRY_RUN" == "1" ]]; then
  prepare_pkgroot
  prepare_pkg_scripts

  echo "Dry run package plan:"
  if [[ "$SKIP_BUILD" == "1" ]]; then
    echo "  build: skipped by --skip-build"
  else
    echo "  build: completed with $ROOT/scripts/build-macos-host.sh"
  fi
  echo "  app: $APP"
  echo "  bundle id: $BUNDLE_ID"
  echo "  version: $BUNDLE_VERSION"
  echo "  executable: $BUNDLE_EXECUTABLE"
  echo "  executable archs: ${APP_ARCHS:-unknown}"
  echo "  release arch policy: $RELEASE_ARCH"
  echo "  dist: $DIST"
  echo "  pkgroot: prepared and verified at $PKG_ROOT"
  echo "  pkg scripts: prepared at $PKG_SCRIPTS"
  echo
  echo "Unsigned development build:"
  echo "  install locally with ./scripts/install-dev.sh"
  echo "  uninstall with ./scripts/uninstall-dev.sh"
  echo
  echo "Signed release packaging plan:"
  echo "  1. codesign --force --options runtime --timestamp --sign \"\$DEVELOPER_ID_APPLICATION\" \"$APP\""
  echo "  2. copy signed app to \"$PKG_ROOT/Library/Input Methods/AgentIME.app\""
  echo "  3. write pkg scripts to \"$PKG_SCRIPTS\" for preinstall backup, user-level duplicate cleanup, and postinstall validation"
  echo "  4. pkgbuild --root \"$PKG_ROOT\" --scripts \"$PKG_SCRIPTS\" --install-location \"/\" --identifier \"$BUNDLE_ID.pkg.component\" --version \"$BUNDLE_VERSION\" \"$COMPONENT_PKG\""
  echo "  5. productbuild --package \"$COMPONENT_PKG\" --sign \"\$DEVELOPER_ID_INSTALLER\" \"$INSTALLER_PKG\""
  echo "  6. xcrun notarytool submit \"$INSTALLER_PKG\" --keychain-profile \"\$NOTARYTOOL_PROFILE\" --wait"
  echo "  7. xcrun stapler staple \"$INSTALLER_PKG\""
  echo "  8. spctl -a -vv -t install \"$INSTALLER_PKG\""
  echo
  echo "Release prerequisites:"
  print_prereq DEVELOPER_ID_APPLICATION
  print_prereq DEVELOPER_ID_INSTALLER
  print_prereq NOTARYTOOL_PROFILE
  echo
  echo "Release tools:"
  print_tool_prereq codesign
  print_tool_prereq pkgbuild
  print_tool_prereq productbuild
  print_tool_prereq xcrun
  print_tool_prereq spctl
  exit 0
fi

require_env DEVELOPER_ID_APPLICATION
require_env DEVELOPER_ID_INSTALLER
require_env NOTARYTOOL_PROFILE

codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID_APPLICATION" "$APP"
codesign --verify --strict --verbose=2 "$APP"

prepare_pkgroot
prepare_pkg_scripts

rm -f "$COMPONENT_PKG" "$INSTALLER_PKG"

pkgbuild \
  --root "$PKG_ROOT" \
  --scripts "$PKG_SCRIPTS" \
  --install-location "/" \
  --identifier "$BUNDLE_ID.pkg.component" \
  --version "$BUNDLE_VERSION" \
  "$COMPONENT_PKG"

productbuild \
  --package "$COMPONENT_PKG" \
  --sign "$DEVELOPER_ID_INSTALLER" \
  "$INSTALLER_PKG"

pkgutil --check-signature "$INSTALLER_PKG"
xcrun notarytool submit "$INSTALLER_PKG" --keychain-profile "$NOTARYTOOL_PROFILE" --wait
xcrun stapler staple "$INSTALLER_PKG"
xcrun stapler validate "$INSTALLER_PKG"
spctl -a -vv -t install "$INSTALLER_PKG"

echo "Built signed release package: $INSTALLER_PKG"
