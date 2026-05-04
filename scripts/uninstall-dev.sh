#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: ./scripts/uninstall-dev.sh [--dry-run] [--rollback]

Remove the current user's AgentIME development install.

Options:
  --dry-run   Print the uninstall plan without removing or restoring anything.
  --rollback  Restore the newest backup created by scripts/install-dev.sh.
  -h, --help  Show this help.

Environment:
  AGENT_IME_INSTALL_DIR  Install directory. Defaults to ~/Library/Input Methods.
  AGENT_IME_BACKUP_DIR   Backup directory. Defaults to
                         ~/Library/Application Support/AgentIME/Input Method Backups.
EOF
}

DRY_RUN=0
ROLLBACK=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run)
      DRY_RUN=1
      ;;
    --rollback)
      ROLLBACK=1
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

APP_NAME="AgentIME.app"
INSTALL_DIR="${AGENT_IME_INSTALL_DIR:-$HOME/Library/Input Methods}"
DEST="$INSTALL_DIR/$APP_NAME"
BACKUP_DIR="${AGENT_IME_BACKUP_DIR:-$HOME/Library/Application Support/AgentIME/Input Method Backups}"
TMP_RESTORE="$INSTALL_DIR/.AgentIME.rollback.tmp.app"

latest_backup() {
  if [[ ! -d "$BACKUP_DIR" ]]; then
    return 0
  fi

  find "$BACKUP_DIR" -maxdepth 1 -type d -name 'AgentIME.*.app' -print | LC_ALL=C sort | tail -n 1
}

LATEST_BACKUP="$(latest_backup)"

print_after_steps() {
  cat <<EOF
After uninstall:
  Remove AgentIME from System Settings > Keyboard > Input Sources if it is still listed.
  Log out and back in if macOS keeps an old AgentIME input method process alive.
EOF
}

if [[ "$DRY_RUN" == "1" ]]; then
  echo "Dry run development uninstall plan:"
  echo "  destination: $DEST"
  if [[ -e "$DEST" ]]; then
    echo "  remove: would remove installed app"
  else
    echo "  remove: no installed app detected"
  fi
  if [[ "$ROLLBACK" == "1" ]]; then
    if [[ -n "$LATEST_BACKUP" ]]; then
      echo "  rollback: would restore $LATEST_BACKUP"
    else
      echo "  rollback: no backup found in $BACKUP_DIR"
    fi
  else
    echo "  rollback: not requested"
  fi
  print_after_steps
  exit 0
fi

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "AgentIME development uninstall is only supported on macOS." >&2
  exit 1
fi

if [[ "$ROLLBACK" == "1" ]]; then
  if [[ -z "$LATEST_BACKUP" ]]; then
    echo "No rollback backup found in $BACKUP_DIR" >&2
    exit 1
  fi

  rm -rf "$TMP_RESTORE"
  /usr/bin/ditto "$LATEST_BACKUP" "$TMP_RESTORE"
  EXECUTABLE_NAME="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$TMP_RESTORE/Contents/Info.plist")"
  plutil -lint "$TMP_RESTORE/Contents/Info.plist" >/dev/null
  test -x "$TMP_RESTORE/Contents/MacOS/$EXECUTABLE_NAME"

  rm -rf "$DEST"
  mv "$TMP_RESTORE" "$DEST"
  echo "Restored $LATEST_BACKUP to $DEST"
elif [[ -e "$DEST" ]]; then
  rm -rf "$DEST"
  echo "Removed $DEST"
else
  echo "No installed app found at $DEST"
fi

print_after_steps

if pgrep -x AgentIME >/dev/null 2>&1; then
  killall AgentIME TextInputMenuAgent TextInputSwitcher imklaunchagent cfprefsd >/dev/null 2>&1 || true
  echo
  echo "Stopped AgentIME and refreshed Text Input services."
fi
