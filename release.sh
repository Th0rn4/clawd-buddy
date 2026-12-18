#!/bin/bash
# Build the universal app and zip it as dist/Buddy.zip, the file install.sh downloads.
# Then: gh release create v$(cat VERSION) dist/Buddy.zip --title "Buddy $(cat VERSION)"
set -euo pipefail
cd "$(dirname "$0")"
UNIVERSAL=1 APP_OUT=dist/Buddy.app ./build.sh
ditto -c -k --keepParent dist/Buddy.app dist/Buddy.zip
echo "✓ dist/Buddy.zip ($(du -h dist/Buddy.zip | cut -f1))"
