#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
for suite in Offline Menu Events Setup; do
  clang -mmacosx-version-min=14.0 -fobjc-arc -Wall -Werror \
    -framework Cocoa -framework ApplicationServices -framework Carbon -framework IOKit -framework CoreAudio -framework ServiceManagement \
    "Tests/$suite.m" -o "$tmp/$suite"
  if [[ "$suite" == Events ]]; then
    # Refuse to run the event fixture if it links to a real posting function.
    symbols="$(nm -u "$tmp/$suite")"
    if grep -Eq '_(CGEventPost|CGPost|CGEventTapPostEvent|AXUIElementPostKeyboardEvent)' <<< "$symbols"; then
      echo "Unmocked keyboard API in Events" >&2
      exit 1
    fi
  fi
  "$tmp/$suite"
done
