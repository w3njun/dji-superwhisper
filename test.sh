#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
for suite in Offline Menu; do
  clang -mmacosx-version-min=14.0 -fobjc-arc -Wall -Werror \
    -framework Cocoa -framework IOKit -framework CoreAudio -framework ServiceManagement \
    "Tests/$suite.m" -o "$tmp/$suite"
  "$tmp/$suite"
done
