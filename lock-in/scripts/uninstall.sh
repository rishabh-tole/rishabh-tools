#!/usr/bin/env bash
# Stops lock-in and removes the app and LaunchAgent.
set -euo pipefail
LABEL=com.rishabh.lock-in
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/$LABEL.plist"
rm -rf "$HOME/Applications/lock-in.app"
echo "uninstalled lock-in"
