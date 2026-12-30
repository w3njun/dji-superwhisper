#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

fail() {
  echo "$*" >&2
  exit 1
}

# Local Git configuration never travels in a clone or source archive.
# Treat an unavailable configured identity exactly like a failed --sign.
if (( $# == 0 )) && [[ -e .git ]]; then
  if configured=$(git config --local --no-includes --get-all djisuperwhisper.signingIdentity); then
    set -- --sign "$configured"
  elif [[ $? != 1 ]]; then
    fail "Cannot read local signing configuration. See SIGNING.md."
  fi
fi

identity=-
if (( $# )); then
  if [[ $# != 2 || $1 != --sign || ! $2 =~ ^[0-9a-fA-F]{40}$ ]]; then
    echo "Usage: ./build.sh [--sign 40-hex-certificate-fingerprint] (local build only)" >&2
    exit 2
  fi
  identity=$(echo "$2" | tr 'a-f' 'A-F')
  identities=$(security find-identity -v -p codesigning) || fail "Cannot list signing identities."
  matches=$(awk -v id="$identity" '$1 ~ /^[0-9]+[)]$/ && toupper($2) == id {n++} END {print n+0}' <<< "$identities")
  [[ $matches == 1 ]] || fail "Expected exactly one valid code signing identity with that fingerprint."
fi

verify_identity() {
  codesign --verify --deep --strict -R "=certificate leaf = H\"$identity\"" "$1"
}

name="DJI Superwhisper.app"
output="build/$name"
stage="build/.building"
app="$stage/$name"
mkdir -p build
[[ ! -L build ]] || fail "Refusing a symbolic link as the build directory."
# Exclusive staging also prevents concurrent builders from racing the identity check.
mkdir "$stage" || fail "Build in progress or interrupted. See SIGNING.md."
cleanup() {
  if [[ -d "$stage/previous" && ! -e "$output" ]]; then
    mv "$stage/previous" "$output" || fail "Recover the previous app from $stage/previous."
  fi
  rm -rf "$stage"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

[[ ! -L "$output" ]] || fail "Refusing to replace a symbolic link."
if [[ -e "$output" ]]; then
  codesign --verify --deep --strict "$output" || fail "Existing output failed verification. See SIGNING.md."
  details=$(codesign --display --verbose=2 "$output" 2>&1) || fail "Cannot inspect existing signature."
  if ! grep -Fxq 'Signature=adhoc' <<< "$details"; then
    [[ $identity != - ]] || fail "Existing app requires --sign with the same fingerprint."
    verify_identity "$output" || fail "Existing app has a different signer. See SIGNING.md."
  fi
fi

mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
clang -mmacosx-version-min=14.0 -fobjc-arc -O2 -Wall -Werror \
  -framework Cocoa -framework ApplicationServices -framework Carbon -framework IOKit -framework CoreAudio -framework ServiceManagement DJISuperwhisper.m \
  -o "$app/Contents/MacOS/DJISuperwhisper"
cp Info.plist "$app/Contents/Info.plist"
icons="$stage/AppIcon.iconset"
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
codesign --force --sign "$identity" --timestamp=none "$app"
codesign --verify --deep --strict "$app"
if [[ $identity != - ]]; then
  verify_identity "$app" || fail "Built app does not match the requested signer."
fi

if [[ -d "$output" ]]; then mv "$output" "$stage/previous"; fi
mv "$app" "$output"
echo "Built $output"
