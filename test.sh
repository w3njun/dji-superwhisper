#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
clang -mmacosx-version-min=14.0 -fobjc-arc -Wall -Werror \
  -framework Cocoa -framework IOKit Tests/Offline.m -o "$tmp/offline"
"$tmp/offline"
