#!/usr/bin/env bash
set -euo pipefail

SKIP_BUILD=0

usage() {
  cat <<'EOF'
Usage: ./scripts/package-dev.sh [--skip-build]

Build an unsigned local development installer package for AgentIME.

The package installs to /Library/Input Methods/AgentIME.app and is intended for
local testing only. Public release packages must use package-release.sh with
Developer ID signing and notarization.

Options:
  --skip-build  Reuse the existing target/macos/AgentIME.app artifact.
  -h, --help    Show this help.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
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
PKG_ROOT="$DIST/dev-pkgroot"
PKG_SCRIPTS="$DIST/dev-pkg-scripts"
COMPONENT_PLIST="$DIST/dev-components.plist"
PKG="$DIST/AgentIME-dev.pkg"

if [[ "$SKIP_BUILD" == "0" ]]; then
  "$ROOT/scripts/build-macos-host.sh"
fi

if [[ ! -d "$APP" ]]; then
  echo "Expected app artifact does not exist: $APP" >&2
  echo "Run ./scripts/build-macos-host.sh first or omit --skip-build." >&2
  exit 1
fi

"$ROOT/scripts/verify-app-bundle.sh" "$APP"

BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist")"
BUNDLE_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
BUNDLE_EXECUTABLE="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP/Contents/Info.plist")"

rm -rf "$PKG_ROOT" "$PKG_SCRIPTS" "$COMPONENT_PLIST" "$PKG"
mkdir -p "$PKG_ROOT/Library/Input Methods" "$PKG_SCRIPTS"
DITTONORSRC=1 /usr/bin/ditto --norsrc "$APP" "$PKG_ROOT/Library/Input Methods/AgentIME.app"
"$ROOT/scripts/verify-app-bundle.sh" "$PKG_ROOT/Library/Input Methods/AgentIME.app"

cat >"$COMPONENT_PLIST" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<array>
    <dict>
        <key>RootRelativeBundlePath</key>
        <string>Library/Input Methods/AgentIME.app</string>
        <key>BundleIsRelocatable</key>
        <false/>
        <key>BundleIsVersionChecked</key>
        <false/>
        <key>BundleHasStrictIdentifier</key>
        <true/>
        <key>BundleOverwriteAction</key>
        <string>upgrade</string>
    </dict>
</array>
</plist>
EOF

cat >"$PKG_SCRIPTS/postinstall" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

APP="/Library/Input Methods/AgentIME.app"
INFO_PLIST="$APP/Contents/Info.plist"
TIMESTAMP="$(date +%Y%m%d-%H%M%S)"
EXECUTABLE_NAME="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$INFO_PLIST")"
VISIBLE_MODE="$(/usr/libexec/PlistBuddy -c 'Print :ComponentInputModeDict:tsVisibleInputModeOrderedArrayKey:0' "$INFO_PLIST")"
MODE_SOURCE_ID="$(/usr/libexec/PlistBuddy -c "Print :ComponentInputModeDict:tsInputModeListKey:$VISIBLE_MODE:TISInputSourceID" "$INFO_PLIST")"
MODE_VISIBLE="$(/usr/libexec/PlistBuddy -c "Print :ComponentInputModeDict:tsInputModeListKey:$VISIBLE_MODE:tsInputModeIsVisibleKey" "$INFO_PLIST")"

plutil -lint "$INFO_PLIST" >/dev/null
test -x "$APP/Contents/MacOS/$EXECUTABLE_NAME"
test -s "$APP/Contents/Resources/templates.json"
test -s "$APP/Contents/Resources/settings.json"
ruby -rjson -e '
settings = JSON.parse(File.read(ARGV.fetch(0)))
unless settings["visible_candidate_limit"].is_a?(Integer) &&
       (1..9).cover?(settings["visible_candidate_limit"])
  abort("settings.json visible_candidate_limit must be an integer from 1 to 9")
end
unless %w[compact comfortable].include?(settings["candidate_layout_density"])
  abort("settings.json candidate_layout_density must be compact or comfortable")
end
%w[left_right_paging_enabled prompt_candidates_enabled usage_history_enabled diagnostics_enabled].each do |key|
  abort("settings.json #{key} must be a boolean") unless [true, false].include?(settings[key])
end
abort("settings.json diagnostics_enabled must default to false in bundled settings") unless settings["diagnostics_enabled"] == false
' "$APP/Contents/Resources/settings.json"
test -s "$APP/Contents/Resources/rime/luna_pinyin_simp.schema.yaml"
test -s "$APP/Contents/Resources/opencc/t2s.json"
test -s "$APP/Contents/Frameworks/librime.1.dylib"
test "$MODE_SOURCE_ID" = "$VISIBLE_MODE"
test "$MODE_VISIBLE" = "true"

CONSOLE_USER="$(/usr/bin/stat -f '%Su' /dev/console 2>/dev/null || true)"
if [[ -n "$CONSOLE_USER" && "$CONSOLE_USER" != "root" && "$CONSOLE_USER" != "loginwindow" ]]; then
  USER_HOME="$(/usr/bin/dscl . -read "/Users/$CONSOLE_USER" NFSHomeDirectory 2>/dev/null | /usr/bin/awk '{print $2}')"
  USER_APP="$USER_HOME/Library/Input Methods/AgentIME.app"
  if [[ -n "$USER_HOME" && -e "$USER_APP" ]]; then
    BACKUP_DIR="$USER_HOME/Library/Input Methods/.AgentIME.disabled"
    mkdir -p "$BACKUP_DIR"
    /usr/bin/ditto "$USER_APP" "$BACKUP_DIR/AgentIME.$TIMESTAMP.app"
    rm -rf "$USER_APP"
    /usr/sbin/chown -R "$CONSOLE_USER:staff" "$BACKUP_DIR" || true
  fi
fi

LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
if [[ -x "$LSREGISTER" ]]; then
  "$LSREGISTER" -f "$APP" >/dev/null 2>&1 || true
fi

killall AgentIME TextInputMenuAgent TextInputSwitcher imklaunchagent cfprefsd >/dev/null 2>&1 || true
EOF

chmod 755 "$PKG_SCRIPTS/postinstall"

pkgbuild \
  --root "$PKG_ROOT" \
  --component-plist "$COMPONENT_PLIST" \
  --scripts "$PKG_SCRIPTS" \
  --install-location "/" \
  --identifier "$BUNDLE_ID.dev.pkg" \
  --version "$BUNDLE_VERSION" \
  "$PKG"

pkgutil --check-signature "$PKG" >/dev/null 2>&1 || true

echo "Built unsigned development package: $PKG"
echo "Install it with Finder, or run:"
echo "  sudo installer -pkg \"$PKG\" -target /"
echo
echo "After install, quit and reopen System Settings. If needed, log out and back in."
