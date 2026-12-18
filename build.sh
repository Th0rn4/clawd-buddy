#!/bin/bash
# Build Buddy.app from source. Needs macOS 14+ and the Xcode Command Line Tools (xcode-select --install).
#   ./build.sh                 app for this Mac's chip
#   UNIVERSAL=1 ./build.sh     one app for Apple silicon and Intel (what the releases ship)
#   SIGN_ID="Developer ID…"    sign with your own identity instead of ad hoc
set -euo pipefail
cd "$(dirname "$0")"
APP="${APP_OUT:-Buddy.app}"
SIGN_ID="${SIGN_ID:--}"
BUNDLE_ID="io.github.th0rn4.clawd-buddy"
VER="$(cat VERSION)"

# The sprite atlas ships prebuilt. Only rebuild it if you've cloned Clawd 400 into assets/vendor/clawd-400.
if [[ -d assets/vendor/clawd-400/gifs ]]; then
  echo "· sprites (from assets/atlas.spec)…"
  mkdir -p .build
  swiftc -O -o .build/make-atlas tools/make-atlas.swift
  .build/make-atlas assets/atlas.spec assets/vendor/clawd-400/gifs assets/sprites
fi

echo "· compiling…"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" .build
FLAGS=(-O -swift-version 5 -framework AppKit -framework ApplicationServices -framework Carbon)
if [[ "${UNIVERSAL:-0}" == "1" ]]; then
  swiftc "${FLAGS[@]}" -target arm64-apple-macos14 -o .build/Buddy-arm64 Sources/*.swift
  swiftc "${FLAGS[@]}" -target x86_64-apple-macos14 -o .build/Buddy-x86_64 Sources/*.swift
  lipo -create -output "$APP/Contents/MacOS/Buddy" .build/Buddy-arm64 .build/Buddy-x86_64
else
  swiftc "${FLAGS[@]}" -o "$APP/Contents/MacOS/Buddy" Sources/*.swift
fi
cp assets/sprites/atlas.png assets/sprites/anims.json CREDITS.md "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
  <key>CFBundleName</key><string>Buddy</string>
  <key>CFBundleExecutable</key><string>Buddy</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VER}</string>
  <key>CFBundleVersion</key><string>${VER}</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppSleepDisabled</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
echo "· signing…"
if [[ "$SIGN_ID" == "-" ]]; then codesign --force --sign - --identifier "$BUNDLE_ID" "$APP"
else codesign --force --sign "$SIGN_ID" --identifier "$BUNDLE_ID" --options runtime "$APP"; fi
echo "✓ built $APP"
