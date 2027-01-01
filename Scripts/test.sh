#!/usr/bin/env bash
# Run only the in-process test harness and the app's real explicit-mode child.
set -euo pipefail
cd "$(dirname "$0")/.."
test "$(uname -s)-$(uname -m)" = Darwin-arm64
test "$(id -u)" != 0
app="$1"
shift
test -x "$app/Contents/MacOS/AtomHop"
/usr/bin/codesign --verify --deep --strict "$app"
test ! -e "$app/Contents/Library/SystemExtensions" && test ! -e "$app/Contents/PlugIns"
umask 077
testdir=$(mktemp -d)
trap 'python3 -I -c "import shutil,sys;shutil.rmtree(sys.argv[1])" "$testdir"' EXIT
xcrun swiftc -swift-version 5 -target arm64-apple-macosx14.0 -parse-as-library -warnings-as-errors \
  -D ATOMHOP_CHECKS -module-cache-path "$testdir/modules" \
  Sources/*.swift Tests/Integration.swift -o "$testdir/check"
python3 -I Tests/guard.py "$testdir/check" "$app" "$@"
