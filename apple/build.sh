#!/bin/zsh
# Regenerates the Xcode project and installs VLCKit. Run after changing project.yml or adding files.
#   LUMEN_TEAM=<your team id> LUMEN_BUNDLE_ID=<an id of your own> ./build.sh
# Both are remembered in .team and .bundle-id (gitignored), so later runs need neither. For the simulator, leave them out.
set -e
cd "${0:A:h}"
export LANG=en_US.UTF-8
# Your own login for private installs (local only, never uploaded): copied from the desktop app's data.
python3 tools/dev-source.py
[ -n "$LUMEN_TEAM" ] && echo "$LUMEN_TEAM" > .team
[ -n "$LUMEN_BUNDLE_ID" ] && echo "$LUMEN_BUNDLE_ID" > .bundle-id
export LUMEN_TEAM="$(cat .team 2>/dev/null || true)"
export LUMEN_BUNDLE_ID="$(cat .bundle-id 2>/dev/null || echo app.lumen.tv.home)"
xcodegen generate --quiet
pod install --silent
echo "Open Lumen.xcworkspace"
