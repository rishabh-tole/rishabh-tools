#!/usr/bin/env bash
# Builds build/lock-in.app (release), signed with the same stable local identity as rishabhwm so
# the Accessibility grant survives rebuilds.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
APP=build/lock-in.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/lock-in "$APP/Contents/MacOS/lock-in"
cp Resources/Info.plist "$APP/Contents/Info.plist"
IDENTITY=$(../rishabhwm/scripts/signing-identity.sh)
codesign --force --sign "$IDENTITY" --identifier com.rishabh.lock-in "$APP"
echo "built $APP"
