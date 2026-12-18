#!/bin/bash
# Install Buddy, the tiny Clawd who lives on your windows.
#   curl -fsSL https://raw.githubusercontent.com/Th0rn4/clawd-buddy/main/install.sh | bash
# Puts Buddy.app in ~/Applications and a launch agent in ~/Library/LaunchAgents so he starts at login.
# Uses the latest release if there is one, otherwise builds from source (needs the Xcode Command Line Tools).
set -euo pipefail
REPO="Th0rn4/clawd-buddy"
LABEL="io.github.th0rn4.clawd-buddy"
DEST="$HOME/Applications"
APP="$DEST/Buddy.app"
AGENT="$HOME/Library/LaunchAgents/$LABEL.plist"

say() { printf '\033[38;5;173m●\033[0m %s\n' "$1"; }
die() { printf '\033[31m✗\033[0m %s\n' "$1" >&2; exit 1; }

[[ "$(uname)" == "Darwin" ]] || die "Buddy is a Mac app (macOS 14 or newer)."
major="$(sw_vers -productVersion | cut -d. -f1)"
(( major >= 14 )) || die "Buddy needs macOS 14 (Sonoma) or newer. This Mac has $(sw_vers -productVersion)."

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$DEST" "$HOME/Library/LaunchAgents"

if curl -fsSL -o "$TMP/Buddy.zip" "https://github.com/$REPO/releases/latest/download/Buddy.zip" 2>/dev/null; then
  say "Downloaded the latest release"
  ditto -x -k "$TMP/Buddy.zip" "$TMP/out"
  BUILT="$TMP/out/Buddy.app"
else
  say "No release to download, building from source"
  xcode-select -p >/dev/null 2>&1 || die "Building needs the Xcode Command Line Tools. Run: xcode-select --install  (then run this again)"
  git clone --depth 1 "https://github.com/$REPO.git" "$TMP/src" >/dev/null 2>&1 || die "Couldn't download the source from GitHub."
  APP_OUT="$TMP/Buddy.app" "$TMP/src/build.sh" >/dev/null
  BUILT="$TMP/Buddy.app"
fi
[[ -x "$BUILT/Contents/MacOS/Buddy" ]] || die "Something went wrong: no Buddy.app was made."

launchctl bootout "gui/$(id -u)/$LABEL" >/dev/null 2>&1 || true
[[ -d "$APP" ]] && mv "$APP" "$TMP/old-Buddy.app"
mv "$BUILT" "$APP"
xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true

cat > "$AGENT" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$APP/Contents/MacOS/Buddy</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
  <key>ProcessType</key><string>Interactive</string>
  <key>LimitLoadToSessionType</key><string>Aqua</string>
</dict>
</plist>
PLIST
launchctl bootstrap "gui/$(id -u)" "$AGENT"

say "Buddy is on your screen. Look at the top edge of the window you're using."
echo "   Hide or show him: ⌃⌥⌘B, or the little Clawd in the menu bar."
echo "   Uninstall: curl -fsSL https://raw.githubusercontent.com/$REPO/main/uninstall.sh | bash"
