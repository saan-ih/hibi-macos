#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -d Hibi.xcodeproj ]] || { echo 'Generate Hibi.xcodeproj first.' >&2; exit 1; }
mkdir -p .artifacts dist
xcodebuild -project Hibi.xcodeproj -scheme Hibi -configuration Release -destination 'platform=macOS' -derivedDataPath .artifacts/ReleaseData CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= build 2>&1 | tee .artifacts/release-build.log
app=.artifacts/ReleaseData/Build/Products/Release/Hibi.app
[[ -d "$app" ]]
codesign --verify --deep --strict "$app"
staging=$(mktemp -d "dist/.release.XXXXXX")
trap 'rm -rf "$staging"' EXIT
ditto "$app" "$staging/Hibi.app"
codesign --verify --deep --strict "$staging/Hibi.app"
if [[ -e dist/Hibi.app ]]; then mv dist/Hibi.app "dist/Hibi-previous-$(date +%Y%m%d-%H%M%S).app"; fi
mv "$staging/Hibi.app" dist/Hibi.app
codesign --verify --deep --strict dist/Hibi.app
printf 'Release app: %s/dist/Hibi.app\n' "$PWD"
