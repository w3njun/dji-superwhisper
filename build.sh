#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

if (( $# )); then
  echo "Usage: ./build.sh (local build only)" >&2
  exit 2
fi

app="build/DJI Superwhisper.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
clang -mmacosx-version-min=14.0 -fobjc-arc -O2 -Wall -Werror \
  -framework Cocoa -framework ApplicationServices -framework Carbon -framework IOKit -framework CoreAudio -framework ServiceManagement DJISuperwhisper.m \
  -o "$app/Contents/MacOS/DJISuperwhisper"
cp Info.plist "$app/Contents/Info.plist"
icons="build/AppIcon.iconset"
mkdir -p "$icons"
for size in 16 32 128 256 512; do
  for scale in 1 2; do
    pixels=$((size * scale))
    suffix=""
    if [[ $scale == 2 ]]; then suffix="@2x"; fi
    sips -s format png -z "$pixels" "$pixels" Sources/AppIcon.svg \
      --out "$icons/icon_${size}x${size}${suffix}.png" >/dev/null
  done
done
iconutil -c icns "$icons" -o "$app/Contents/Resources/AppIcon.icns"
cp LICENSE "$app/Contents/Resources/LICENSE.txt"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict "$app"
echo "Built $app"
