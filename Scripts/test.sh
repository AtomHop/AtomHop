#!/usr/bin/env bash
# Link the same Rust engine into an isolated loopback harness.
set -euo pipefail
cd "$(dirname "$0")/.."
test "$(uname -s)-$(uname -m)" = Darwin-arm64
test "$(id -u)" != 0
app="$1"
core="$2"
shift 2
(cd "$core" && shasum -a 256 -c SHA256SUMS >/dev/null)
test ! -e "$app/Contents/Helpers"
test -x "$app/Contents/MacOS/AtomHop"
/usr/bin/codesign --verify --deep --strict "$app"
test ! -e "$app/Contents/Library/SystemExtensions" && test ! -e "$app/Contents/PlugIns"
umask 077
testdir=$(mktemp -d)
trap 'python3 -I -c "import shutil,sys;shutil.rmtree(sys.argv[1])" "$testdir"' EXIT
xcrun swiftc -swift-version 5 -target arm64-apple-macosx14.0 -parse-as-library -warnings-as-errors \
  -D ATOMHOP_CHECKS -module-cache-path "$testdir/modules" \
  -import-objc-header "$core/AtomHop.h" "$core/libatomhop_core.a" -liconv \
  Sources/*.swift Tests/Compatibility.swift Tests/Integration.swift -o "$testdir/check"
python3 -I Tests/guard.py "$testdir/check" "$app" "$@"
