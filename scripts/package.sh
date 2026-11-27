#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -d dist/Hibi.app ]] || { echo 'Run scripts/build.sh first.' >&2; exit 1; }
codesign --verify --deep --strict dist/Hibi.app
stage=$(mktemp -d "dist/.dmg.XXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/volume"
ditto dist/Hibi.app "$stage/volume/Hibi.app"
ln -s /Applications "$stage/volume/Applications"
hdiutil create -volname Hibi -srcfolder "$stage/volume" -format UDZO "$stage/Hibi.dmg"
hdiutil verify "$stage/Hibi.dmg"
if [[ -e dist/Hibi.dmg ]]; then
    previous="dist/Hibi-previous-$(date +%Y%m%d-%H%M%S).dmg"
    mv dist/Hibi.dmg "$previous"
    if [[ -e dist/Hibi.dmg.sha256 ]]; then
        mv dist/Hibi.dmg.sha256 "$previous.sha256"
    fi
fi
mv "$stage/Hibi.dmg" dist/Hibi.dmg
shasum -a 256 dist/Hibi.dmg | tee dist/Hibi.dmg.sha256
printf 'DMG: %s/dist/Hibi.dmg (not notarized)\n' "$PWD"
