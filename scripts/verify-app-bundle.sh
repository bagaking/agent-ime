#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: ./scripts/verify-app-bundle.sh path/to/AgentIME.app

Validate the built AgentIME app bundle before installing or packaging it.
EOF
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi

if [[ $# -ne 1 ]]; then
  usage >&2
  exit 64
fi

APP="$1"
INFO_PLIST="$APP/Contents/Info.plist"
SETTINGS_JSON="$APP/Contents/Resources/settings.json"

if [[ ! -d "$APP" ]]; then
  echo "App bundle does not exist: $APP" >&2
  exit 1
fi

if [[ ! -f "$INFO_PLIST" ]]; then
  echo "App bundle is missing Contents/Info.plist: $APP" >&2
  exit 1
fi

plutil -lint "$INFO_PLIST" >/dev/null

BUNDLE_EXECUTABLE="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$INFO_PLIST")"
BUNDLE_ICON_FILE="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconFile' "$INFO_PLIST")"
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$INFO_PLIST")"
INPUT_SOURCE_ID="$(/usr/libexec/PlistBuddy -c 'Print :TISInputSourceID' "$INFO_PLIST")"
CONTROLLER_CLASS="$(/usr/libexec/PlistBuddy -c 'Print :InputMethodServerControllerClass' "$INFO_PLIST")"
DELEGATE_CLASS="$(/usr/libexec/PlistBuddy -c 'Print :InputMethodServerDelegateClass' "$INFO_PLIST")"
PRINCIPAL_CLASS="$(/usr/libexec/PlistBuddy -c 'Print :NSPrincipalClass' "$INFO_PLIST")"
INTENDED_LANGUAGE="$(/usr/libexec/PlistBuddy -c 'Print :TISIntendedLanguage' "$INFO_PLIST")"
INPUT_METHOD_ICON_FILE="$(/usr/libexec/PlistBuddy -c 'Print :tsInputMethodIconFileKey' "$INFO_PLIST")"
VISIBLE_MODE="$(/usr/libexec/PlistBuddy -c 'Print :ComponentInputModeDict:tsVisibleInputModeOrderedArrayKey:0' "$INFO_PLIST")"
MODE_SOURCE_ID="$(/usr/libexec/PlistBuddy -c "Print :ComponentInputModeDict:tsInputModeListKey:$VISIBLE_MODE:TISInputSourceID" "$INFO_PLIST")"
MODE_VISIBLE="$(/usr/libexec/PlistBuddy -c "Print :ComponentInputModeDict:tsInputModeListKey:$VISIBLE_MODE:tsInputModeIsVisibleKey" "$INFO_PLIST")"
MODE_LANGUAGE="$(/usr/libexec/PlistBuddy -c "Print :ComponentInputModeDict:tsInputModeListKey:$VISIBLE_MODE:TISIntendedLanguage" "$INFO_PLIST")"
MODE_SCRIPT="$(/usr/libexec/PlistBuddy -c "Print :ComponentInputModeDict:tsInputModeListKey:$VISIBLE_MODE:tsInputModeScriptKey" "$INFO_PLIST")"
MODE_MENU_ICON_FILE="$(/usr/libexec/PlistBuddy -c "Print :ComponentInputModeDict:tsInputModeListKey:$VISIBLE_MODE:tsInputModeMenuIconFileKey" "$INFO_PLIST")"
MODE_PALETTE_ICON_FILE="$(/usr/libexec/PlistBuddy -c "Print :ComponentInputModeDict:tsInputModeListKey:$VISIBLE_MODE:tsInputModePaletteIconFileKey" "$INFO_PLIST")"

if [[ ! -x "$APP/Contents/MacOS/$BUNDLE_EXECUTABLE" ]]; then
  echo "App bundle is missing executable Contents/MacOS/$BUNDLE_EXECUTABLE: $APP" >&2
  exit 1
fi

if [[ ! -s "$APP/Contents/Resources/templates.json" ]]; then
  echo "App bundle is missing bundled templates: Contents/Resources/templates.json" >&2
  exit 1
fi

if [[ ! -s "$SETTINGS_JSON" ]]; then
  echo "App bundle is missing bundled settings: Contents/Resources/settings.json" >&2
  exit 1
fi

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
' "$SETTINGS_JSON"

if [[ ! -s "$APP/Contents/Resources/rime/default.yaml" ]]; then
  echo "App bundle is missing bundled Rime default config: Contents/Resources/rime/default.yaml" >&2
  exit 1
fi

if [[ ! -s "$APP/Contents/Resources/rime/luna_pinyin_simp.schema.yaml" ]]; then
  echo "App bundle is missing bundled Rime pinyin schema: Contents/Resources/rime/luna_pinyin_simp.schema.yaml" >&2
  exit 1
fi

if [[ ! -s "$APP/Contents/Resources/rime/luna_pinyin.dict.yaml" ]]; then
  echo "App bundle is missing bundled Rime pinyin dictionary: Contents/Resources/rime/luna_pinyin.dict.yaml" >&2
  exit 1
fi

if [[ ! -s "$APP/Contents/Frameworks/librime.1.dylib" ]]; then
  echo "App bundle is missing bundled Rime runtime: Contents/Frameworks/librime.1.dylib" >&2
  exit 1
fi

if [[ ! -s "$APP/Contents/Resources/opencc/t2s.json" ]]; then
  echo "App bundle is missing bundled OpenCC data: Contents/Resources/opencc/t2s.json" >&2
  exit 1
fi

if otool -L "$APP/Contents/MacOS/$BUNDLE_EXECUTABLE" "$APP/Contents/Frameworks"/*.dylib 2>/dev/null | grep -E '/opt/homebrew|/usr/local/(opt|Cellar)' >/dev/null; then
  echo "App bundle contains Homebrew dylib references:" >&2
  otool -L "$APP/Contents/MacOS/$BUNDLE_EXECUTABLE" "$APP/Contents/Frameworks"/*.dylib 2>/dev/null | grep -E '/opt/homebrew|/usr/local/(opt|Cellar)' >&2
  exit 1
fi

if ! otool -l "$APP/Contents/MacOS/$BUNDLE_EXECUTABLE" |
  awk '/LC_RPATH/{getline; getline; print}' |
  grep -F '@executable_path/../Frameworks' >/dev/null; then
  echo "App executable is missing bundle-local LC_RPATH: @executable_path/../Frameworks" >&2
  exit 1
fi

if [[ ! -s "$APP/Contents/Resources/$BUNDLE_ICON_FILE" ]]; then
  echo "App bundle is missing CFBundleIconFile resource: Contents/Resources/$BUNDLE_ICON_FILE" >&2
  exit 1
fi

if [[ ! -s "$APP/Contents/Resources/$INPUT_METHOD_ICON_FILE" ]]; then
  echo "App bundle is missing input method icon: Contents/Resources/$INPUT_METHOD_ICON_FILE" >&2
  exit 1
fi

if [[ -z "$BUNDLE_ID" ]]; then
  echo "App bundle has an empty CFBundleIdentifier." >&2
  exit 1
fi

if [[ "$INPUT_SOURCE_ID" != "$BUNDLE_ID" ]]; then
  echo "TISInputSourceID must match CFBundleIdentifier: expected $BUNDLE_ID, got $INPUT_SOURCE_ID" >&2
  exit 1
fi

if [[ "$CONTROLLER_CLASS" != "InputController" ]]; then
  echo "Unexpected InputMethodServerControllerClass: $CONTROLLER_CLASS" >&2
  exit 1
fi

if [[ "$DELEGATE_CLASS" != "$CONTROLLER_CLASS" ]]; then
  echo "InputMethodServerDelegateClass must match controller class: expected $CONTROLLER_CLASS, got $DELEGATE_CLASS" >&2
  exit 1
fi

if [[ "$PRINCIPAL_CLASS" != "NSApplication" ]]; then
  echo "Unexpected NSPrincipalClass: $PRINCIPAL_CLASS" >&2
  exit 1
fi

if [[ "$INTENDED_LANGUAGE" != "zh-Hans" ]]; then
  echo "Unexpected TISIntendedLanguage: $INTENDED_LANGUAGE" >&2
  exit 1
fi

if [[ "$MODE_SOURCE_ID" != "$VISIBLE_MODE" ]]; then
  echo "Visible input mode source id mismatch: expected $VISIBLE_MODE, got $MODE_SOURCE_ID" >&2
  exit 1
fi

if [[ "$MODE_VISIBLE" != "true" ]]; then
  echo "Visible input mode is not enabled: $VISIBLE_MODE" >&2
  exit 1
fi

if [[ "$MODE_LANGUAGE" != "$INTENDED_LANGUAGE" ]]; then
  echo "Visible input mode language mismatch: expected $INTENDED_LANGUAGE, got $MODE_LANGUAGE" >&2
  exit 1
fi

if [[ "$MODE_SCRIPT" != "smSimpChinese" ]]; then
  echo "Unexpected visible input mode script: $MODE_SCRIPT" >&2
  exit 1
fi

if [[ "$MODE_MENU_ICON_FILE" != "$INPUT_METHOD_ICON_FILE" ]]; then
  echo "Visible input mode menu icon mismatch: expected $INPUT_METHOD_ICON_FILE, got $MODE_MENU_ICON_FILE" >&2
  exit 1
fi

if [[ "$MODE_PALETTE_ICON_FILE" != "$INPUT_METHOD_ICON_FILE" ]]; then
  echo "Visible input mode palette icon mismatch: expected $INPUT_METHOD_ICON_FILE, got $MODE_PALETTE_ICON_FILE" >&2
  exit 1
fi
