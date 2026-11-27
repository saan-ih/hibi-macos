#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -d Hibi.xcodeproj ]] || { echo 'Generate Hibi.xcodeproj first.' >&2; exit 1; }
mkdir -p .artifacts
stamp=$(date +%Y%m%d-%H%M%S)
xcodebuild -project Hibi.xcodeproj -scheme Hibi -configuration Debug -destination 'platform=macOS' -derivedDataPath .artifacts/DerivedData -resultBundlePath ".artifacts/tests-$stamp.xcresult" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= test 2>&1 | tee ".artifacts/test-$stamp.log"
