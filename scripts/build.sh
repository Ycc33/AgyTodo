#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_PATH="/Applications/AgyTodo.app"
BUNDLE_ID="com.elejoai.agy.todo"

LAUNCH=0
if [[ "${1:-}" == "--launch" ]]; then
  LAUNCH=1
fi

TMP_DIR="$(mktemp -d)"
cleanup() {
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

ICONSET_DIR="$TMP_DIR/AppIcon.iconset"
swift "$ROOT_DIR/scripts/gen_icon.swift" "$ICONSET_DIR"

killall AgyTodo 2>/dev/null || true

mkdir -p "$APP_PATH/Contents/MacOS" "$APP_PATH/Contents/Resources"
cp "$ROOT_DIR/resources/Info.plist" "$APP_PATH/Contents/Info.plist"
iconutil -c icns "$ICONSET_DIR" -o "$APP_PATH/Contents/Resources/AppIcon.icns"

swiftc -O -swift-version 5 \
  "$ROOT_DIR/src/Models.swift" \
  "$ROOT_DIR/src/TodoStore.swift" \
  "$ROOT_DIR/src/Views.swift" \
  "$ROOT_DIR/src/AppMain.swift" \
  -framework SwiftUI -framework AppKit -framework Foundation \
  -o "$APP_PATH/Contents/MacOS/AgyTodo"

codesign --force --sign - --identifier "$BUNDLE_ID" "$APP_PATH"
chmod +x "$ROOT_DIR/bin/agy-todo"

echo "Built and installed: $APP_PATH"
if [[ "$LAUNCH" -eq 1 ]]; then
  open -a "$APP_PATH"
fi
