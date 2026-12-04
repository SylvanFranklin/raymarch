#!/bin/sh
# Builds Raymarch.app, replaces the installed copy and restarts it. Safe to run repeatedly.
#   scripts/install.sh            install to ~/Applications (or $INSTALL_DIR)
set -eu
cd "$(dirname "$0")/.."

DEST_DIR=${INSTALL_DIR:-$HOME/Applications}
DEST="$DEST_DIR/Raymarch.app"
STAGE=.build/stage

APP="$STAGE/Raymarch.app"
scripts/bundle.sh "$STAGE"
mkdir -p "$DEST_DIR"

# Quit the running copy (only the installed bundle, not one started with make run) and wait for it to exit.
if pgrep -f "$DEST/Contents/MacOS/raymarch" >/dev/null; then
  pkill -f "$DEST/Contents/MacOS/raymarch" || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    pgrep -f "$DEST/Contents/MacOS/raymarch" >/dev/null || break
    sleep 0.2
  done
fi

# Swap in the new bundle in one move so a half-copied app is never launched.
rm -rf "$DEST.old"
[ -d "$DEST" ] && mv "$DEST" "$DEST.old"
mv "$APP" "$DEST"
rm -rf "$DEST.old"
# Have Finder and Launch Services pick up a changed icon.
touch "$DEST"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST" 2>/dev/null || true

open "$DEST"
echo "installed $DEST ($(defaults read "$DEST/Contents/Info" CFBundleShortVersionString))"
