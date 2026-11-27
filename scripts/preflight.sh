#!/usr/bin/env bash
set -euo pipefail
[[ $(uname -s) == Darwin ]] || { echo 'Run on macOS.' >&2; exit 1; }
sw_vers
uname -m
df -h .
xcode-select -p
xcodebuild -version
swift --version
xcodebuild -showsdks
xcrun --sdk macosx --show-sdk-path
xcodebuild -checkFirstLaunchStatus
