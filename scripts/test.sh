#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

DEV_DIR="${DEVELOPER_DIR:-$(xcode-select -p 2>/dev/null || true)}"
TESTING_FRAMEWORKS="$DEV_DIR/Library/Developer/Frameworks"

if [[ -n "$DEV_DIR" && -d "$TESTING_FRAMEWORKS/Testing.framework" && ! -d "$DEV_DIR/Platforms" ]]; then
  exec swift test -Xswiftc "-F$TESTING_FRAMEWORKS" "$@"
fi
exec swift test "$@"
