#!/usr/bin/env bash
# Builds Vorssaint with the "Lock In" tile in its Dynamic Island and installs it.
# Clones Vorssaint at the tag the patch was made against, applies vorssaint/lock-in-tile.patch
# and runs Vorssaint's own build script.
#
#   ./scripts/install-vorssaint.sh          installs "Vorssaint (Developer)" beside your Vorssaint (safe default)
#   ./scripts/install-vorssaint.sh --main   replaces /Applications/Vorssaint.app; its updater would later
#                                           overwrite the tile, so rerun this after each Vorssaint update
set -euo pipefail
cd "$(dirname "$0")/.."

TAG=v3.4.6
PATCH="$PWD/vorssaint/lock-in-tile.patch"
SRC="$HOME/Library/Caches/lock-in/vorssaint-utils"

rm -rf "$SRC"
git clone --quiet --depth 1 --branch "$TAG" https://github.com/vorssaint/vorssaint-utils.git "$SRC"
git -C "$SRC" apply "$PATCH"

if [ "${1:-}" = "--main" ]; then
    "$SRC/build.sh" --install
else
    "$SRC/build.sh" --dev --install
    echo "if the regular Vorssaint is also installed, quit it so the two islands don't overlap"
fi
