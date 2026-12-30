#!/bin/bash
# Exercise only disposable bundles with a closed PATH, including fake signing tools.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp build.sh "$tmp/"
cd "$tmp"
mkdir bin
touch Info.plist LICENSE
for tool in dirname cp mkdir rm awk grep tr; do
  ln -s "$(command -v "$tool")" "bin/$tool"
done
ln -s "$(command -v mv)" bin/real-mv
cat > bin/mock <<'MOCK'
#!/bin/bash
set -eu
app=${!#}
case ${0##*/} in
  mv)
    if [[ $mode == move_error && $1 == build/.building/*.app ]]; then exit 1; fi
    exec real-mv "$@" ;;
  clang|iconutil|sips) echo fixture > "$app" ;;
  git)
    [[ "$*" == "config --local --no-includes --get-all djisuperwhisper.signingIdentity" ]] || exit 2
    case $mode in
      remember|missing) echo "$key" ;;
      config_error) exit 128 ;;
      malformed) echo "not-a-fingerprint" ;;
      two_signers) echo "$key"; echo "$other" ;;
      *) exit 1 ;;
    esac ;;
  security)
    echo lookup >> calls
    [[ "$*" == "find-identity -v -p codesigning" ]] || exit 2
    echo "  1) $other \"Test\""
    [[ $mode != missing ]] || exit 0
    echo "  2) $key \"Test\""
    if [[ $mode == duplicate ]]; then echo "  3) $key \"Test\""; fi
    [[ $mode != lookup_error ]] ;;
  codesign)
    case $1 in
      --force)
        echo "sign $3" >> calls
        [[ $2 == --sign && $4 == --timestamp=none ]] || exit 2
        echo "$3" > "$app/signature"
        [[ $mode != wrong ]] || echo "$other" > "$app/signature"
        [[ $mode != sign_error ]] ;;
      --display)
        if [[ $(<"$app/signature") == - ]]; then
          echo Signature=adhoc >&2
        else
          echo Authority=Test >&2
        fi ;;
      --verify)
        echo "verify $app" >> calls
        [[ $2 == --deep && $3 == --strict ]] || exit 1
        if [[ $mode == verify_error && $app == build/.building/* ]]; then exit 1; fi
        signer=$(<"$app/signature")
        [[ $signer != corrupt ]] || exit 1
        if [[ $# != 4 ]]; then
          [[ $4 == -R && $5 == "=certificate leaf = H\"$signer\"" ]] || exit 1
        fi ;;
      *) exit 2 ;;
    esac ;;
esac
MOCK
chmod +x bin/mock
for tool in mv security git codesign clang sips iconutil; do ln -s mock "bin/$tool"; done
export PATH="$PWD/bin"
export key=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
export other=BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB
app="build/DJI Superwhisper.app"
count=0

check() {
  local label=$1 before=$2 expected=$3 result=ok
  export mode=$4
  shift 4
  rm -rf build
  : > calls
  if [[ $before != absent ]]; then
    mkdir -p "$app"
    echo "$before" > "$app/signature"
    echo saved > "$app/old"
  fi
  /bin/bash build.sh "$@" >log 2>&1 || result=failed
  fail() {
    echo "FAIL $label ($result)" >&2
    echo "$(<log)" >&2
    echo "$(<calls)" >&2
    exit 1
  }
  if [[ $expected == refuse ]]; then
    [[ $result == failed && $(<"$app/signature") == "$before" && -f "$app/old" ]] || fail
    case $mode in
      wrong|sign_error|verify_error|move_error) grep -Fxq "sign $key" calls || fail ;;
      *) if grep -q '^sign ' calls; then fail; fi ;;
    esac
  else
    [[ $result == ok && $(<"$app/signature") == "$expected" && ! -e "$app/old" ]] || fail
    grep -q '^verify ' calls || fail
    grep -q '^Built ' log || fail
  fi
  if [[ $# == 0 && $mode != remember && $mode != missing ]] && grep -q lookup calls; then fail; fi
  count=$((count+1))
}
check downgrade "$key" refuse normal
check default absent - normal
check rebuild - - normal
check lowercase absent "$key" normal --sign "$(echo "$key" | tr A a)"
check migration - "$key" normal --sign "$key"
check repeat "$key" "$key" normal --sign "$key"
check changed "$other" refuse normal --sign "$key"
check corrupt corrupt refuse normal --sign "$key"
check missing_argument - refuse normal --sign
check empty - refuse normal --sign ""
check short - refuse normal --sign ABCD
check invalid - refuse normal --sign "${key%?}G"
check extra - refuse normal --sign "$key" extra
for mode in missing duplicate lookup_error wrong sign_error verify_error move_error; do
  check "$mode" - refuse "$mode" --sign "$key"
done
mkdir .git
check checkout_default absent - normal
check configured_clean absent "$key" remember
check configured_upgrade "$key" "$key" remember
check configured_missing - refuse missing
check bad_config - refuse malformed
check config_io_error - refuse config_error
check ambiguous_signers - refuse two_signers
echo "$count signing checks passed"
