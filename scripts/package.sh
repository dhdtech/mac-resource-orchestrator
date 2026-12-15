#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${1:-$(cat "$ROOT/VERSION")}"
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Invalid version '$VERSION': expected MAJOR.MINOR.PATCH" >&2
  exit 1
fi
OUT="${2:-$ROOT/build}"
APP="$OUT/Mac Resource Orchestrator.app"

cd "$ROOT"
swift build -c release --arch arm64
BIN="$(swift build -c release --arch arm64 --show-bin-path)/ResourceOrchestrator"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/ResourceOrchestrator"
cp "$ROOT/brand/bouncer/app-icon/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp "$ROOT/brand/bouncer/menubar/bouncer-template-18@2x.png" "$APP/Contents/Resources/"
cp "$ROOT/brand/bouncer/menubar/bouncer-color-18@2x.png" "$APP/Contents/Resources/"
sed "s/__VERSION__/$VERSION/g" "$ROOT/scripts/Info.plist" > "$APP/Contents/Info.plist"
if [[ -n "${CODESIGN_IDENTITY:-}" ]]; then
  # DEVELOPMENT_TEAM is carried through by CI callers; codesign reads the team from the identity.
  codesign --force --deep --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$APP"
else
  codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true
fi
echo "Built $APP ($VERSION)"
