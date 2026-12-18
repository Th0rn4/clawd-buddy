#!/bin/bash
# Remove Buddy: stops him, deletes the launch agent, the app and his settings.
set -uo pipefail
LABEL="io.github.th0rn4.clawd-buddy"
launchctl bootout "gui/$(id -u)/$LABEL" >/dev/null 2>&1
rm -f "$HOME/Library/LaunchAgents/$LABEL.plist"
rm -rf "$HOME/Applications/Buddy.app" "$HOME/Library/Application Support/Buddy"
echo "Buddy has been removed. Bye from Clawd."
