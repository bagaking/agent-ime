#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: ./scripts/bundle-rime-runtime.sh path/to/AgentIME.app [rime-lib-dir]

Copy librime and its Homebrew dylib closure into the app bundle and rewrite
install names so the app can run without a Homebrew runtime on the target Mac.
EOF
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi

if [[ $# -lt 1 || $# -gt 2 ]]; then
  usage >&2
  exit 64
fi

APP="$1"
RIME_LIB_DIR="${2:-}"
INFO_PLIST="$APP/Contents/Info.plist"
FRAMEWORKS_DIR="$APP/Contents/Frameworks"
RESOURCES_DIR="$APP/Contents/Resources"

if [[ ! -d "$APP" || ! -f "$INFO_PLIST" ]]; then
  echo "Expected app bundle with Info.plist: $APP" >&2
  exit 1
fi

BUNDLE_EXECUTABLE="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$INFO_PLIST")"
EXECUTABLE="$APP/Contents/MacOS/$BUNDLE_EXECUTABLE"
if [[ ! -x "$EXECUTABLE" ]]; then
  echo "App bundle is missing executable: $EXECUTABLE" >&2
  exit 1
fi

if [[ -z "$RIME_LIB_DIR" ]]; then
  RIME_LIB_DIR="$(pkg-config --libs-only-L rime 2>/dev/null | tr ' ' '\n' | sed -n 's/^-L//p' | head -n 1)"
fi
if [[ -z "$RIME_LIB_DIR" ]]; then
  RIME_LIB_DIR="/opt/homebrew/lib"
fi

RIME_DYLIB="$RIME_LIB_DIR/librime.1.dylib"
if [[ ! -f "$RIME_DYLIB" ]]; then
  RIME_DYLIB="/opt/homebrew/opt/librime/lib/librime.1.dylib"
fi
if [[ ! -f "$RIME_DYLIB" ]]; then
  echo "Could not find librime.1.dylib. Install librime or pass its lib directory." >&2
  exit 1
fi

mkdir -p "$FRAMEWORKS_DIR"

is_bundle_dependency() {
  case "$1" in
    /opt/homebrew/opt/*|/opt/homebrew/Cellar/*|/usr/local/opt/*|/usr/local/Cellar/*)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

dependency_paths() {
  local binary="$1"
  otool -L "$binary" |
    tail -n +2 |
    awk '{print $1}' |
    while IFS= read -r dependency; do
      if is_bundle_dependency "$dependency"; then
        echo "$dependency"
      fi
    done
}

contains_archs() {
  local binary="$1"
  local expected_archs="$2"
  local actual_archs
  actual_archs="$(lipo -archs "$binary" 2>/dev/null || true)"
  for arch in $expected_archs; do
    if [[ " $actual_archs " != *" $arch "* ]]; then
      echo "Bundled dylib architecture mismatch: $binary expected $arch in [$actual_archs]" >&2
      return 1
    fi
  done
}

path_seen() {
  local needle="$1"
  local item
  for item in "${seen[@]+"${seen[@]}"}"; do
    if [[ "$item" == "$needle" ]]; then
      return 0
    fi
  done
  return 1
}

name_bundled() {
  local needle="$1"
  local item
  for item in "${bundled_names[@]+"${bundled_names[@]}"}"; do
    if [[ "$item" == "$needle" ]]; then
      return 0
    fi
  done
  return 1
}

declare -a queue=("$RIME_DYLIB")
declare -a seen=()
declare -a bundled_names=()

while [[ ${#queue[@]} -gt 0 ]]; do
  dependency="${queue[0]}"
  queue=("${queue[@]:1}")

  if path_seen "$dependency"; then
    continue
  fi
  seen+=("$dependency")

  if [[ ! -f "$dependency" ]]; then
    echo "Dependency does not exist: $dependency" >&2
    exit 1
  fi

  name="$(basename "$dependency")"
  destination="$FRAMEWORKS_DIR/$name"
  /usr/bin/ditto --norsrc "$dependency" "$destination"
  chmod u+w "$destination"
  bundled_names+=("$name")

  while IFS= read -r child; do
    child_name="$(basename "$child")"
    if ! name_bundled "$child_name"; then
      queue+=("$child")
    fi
  done < <(dependency_paths "$dependency")
done

for dylib in "$FRAMEWORKS_DIR"/*.dylib; do
  [[ -e "$dylib" ]] || continue
  name="$(basename "$dylib")"
  install_name_tool -id "@rpath/$name" "$dylib"

  while IFS= read -r dependency; do
    dependency_name="$(basename "$dependency")"
    if [[ -f "$FRAMEWORKS_DIR/$dependency_name" ]]; then
      install_name_tool -change "$dependency" "@rpath/$dependency_name" "$dylib"
    fi
  done < <(dependency_paths "$dylib")
done

while IFS= read -r dependency; do
  dependency_name="$(basename "$dependency")"
  if [[ -f "$FRAMEWORKS_DIR/$dependency_name" ]]; then
    install_name_tool -change "$dependency" "@rpath/$dependency_name" "$EXECUTABLE"
  fi
done < <(dependency_paths "$EXECUTABLE")

APP_ARCHS="$(lipo -archs "$EXECUTABLE" 2>/dev/null || true)"
for dylib in "$FRAMEWORKS_DIR"/*.dylib; do
  [[ -e "$dylib" ]] || continue
  contains_archs "$dylib" "$APP_ARCHS"
done

OPENCC_SHARE_DIR=""
for candidate in \
  "$(brew --prefix opencc 2>/dev/null)/share/opencc" \
  "/opt/homebrew/opt/opencc/share/opencc" \
  "/usr/local/opt/opencc/share/opencc"; do
  if [[ -d "$candidate" ]]; then
    OPENCC_SHARE_DIR="$candidate"
    break
  fi
done

if [[ -n "$OPENCC_SHARE_DIR" ]]; then
  rm -rf "$RESOURCES_DIR/opencc"
  /usr/bin/ditto --norsrc "$OPENCC_SHARE_DIR" "$RESOURCES_DIR/opencc"
fi

if otool -L "$EXECUTABLE" "$FRAMEWORKS_DIR"/*.dylib | grep -E '/opt/homebrew|/usr/local/(opt|Cellar)' >/dev/null; then
  echo "Bundled app still has Homebrew dylib references:" >&2
  otool -L "$EXECUTABLE" "$FRAMEWORKS_DIR"/*.dylib | grep -E '/opt/homebrew|/usr/local/(opt|Cellar)' >&2
  exit 1
fi
