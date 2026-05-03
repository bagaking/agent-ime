#!/usr/bin/env bash
set -euo pipefail

DRY_RUN=0
if [[ "${1:-}" == "--dry-run" ]]; then
  DRY_RUN=1
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$ROOT/target/macos/AgentIME.app"
DIST="$ROOT/target/dist"

"$ROOT/scripts/build-macos-host.sh"

mkdir -p "$DIST"

if [[ "$DRY_RUN" == "1" ]]; then
  echo "Dry run package plan:"
  echo "  app: $APP"
  echo "  dist: $DIST"
  echo "  next: codesign, productbuild/pkgbuild, notarize, staple"
  exit 0
fi

echo "Release packaging is not complete yet."
echo "Use --dry-run to verify the current build pipeline."
exit 1

