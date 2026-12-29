#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

APP="/Applications/DJIWispr.app"
BUILD_APP="build/DJIWispr.app"

rm -rf "$BUILD_APP"
mkdir -p "$BUILD_APP/Contents/MacOS"

clang -fobjc-arc -O2 -Wall \
  -framework Cocoa \
  -framework ApplicationServices \
  -framework IOKit \
  DJIWispr.m -o "$BUILD_APP/Contents/MacOS/DJIWispr"

cp Info.plist "$BUILD_APP/Contents/Info.plist"
codesign --force --sign - --timestamp=none "$BUILD_APP"
codesign --verify --deep --strict "$BUILD_APP"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x DJIWispr 2>/dev/null || true
  rm -rf "$APP"
  cp -R "$BUILD_APP" "$APP"
  echo "Installed $APP"
  open "$APP"
else
  echo "Built $BUILD_APP (run ./build.sh --install to install and launch)"
fi
