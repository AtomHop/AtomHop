#!/usr/bin/env bash
# Link one verified Rust library directly into the native app executable.
set -euo pipefail
cd "$(dirname "$0")/.."
test "$(uname -s)-$(uname -m)" = Darwin-arm64
core=$(cd "$1" && pwd)
out=$2
test ! -e "$out/AtomHop.app"
mkdir -p "$out" "$out/modules"
out=$(cd "$out" && pwd)
app="$out/AtomHop.app"
mkdir -p "$app/Contents/"{MacOS,Resources}
resources="$app/Contents/Resources"
release=$(/usr/bin/plutil -extract AtomHopRelease raw -o - Resources/Info.plist)
[[ "$release" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-alpha\.[0-9]+)?$ ]]
(cd "$core" && shasum -a 256 -c SHA256SUMS >/dev/null)
test "$(cat "$core/VERSION")" = "$release"
test -f "$core/AtomHop.h" && test -f "$core/libatomhop_core.a"
install -m 644 Resources/Info.plist "$app/Contents/"
install -m 644 Resources/AppIcon.icns LICENSE "$resources/"
plutil -lint Resources/zh-Hans.lproj/Localizable.strings
cp -R Resources/zh-Hans.lproj "$resources/"
cp -R Resources/Coverage "$resources/Coverage"
printf '%s  %s\n' acc5c06c8a06ebe8d7ef99d3472bc0dbc2e15e7651c7a1191de81af668e457d2 "$core/ProxyBridge.pkg" | shasum -a 256 -c -
install -m 644 "$core/ProxyBridge.pkg" Resources/ProxyBridge-LICENSE "$resources/"
mkdir -p "$resources/Core"
install -m 644 "$core/THIRD-PARTY.md" "$core/LICENSE" "$resources/Core/"
cp -R "$core/licenses" "$resources/Core/licenses"
export MACOSX_DEPLOYMENT_TARGET=14.0 ZERO_AR_DATE=1
xcrun swiftc -swift-version 5 -target arm64-apple-macosx14.0 -parse-as-library -warnings-as-errors \
    -O -whole-module-optimization -module-cache-path "$out/modules" \
    -file-prefix-map "$PWD=/src/atomhop-desktop" -Xlinker -reproducible \
    -import-objc-header "$core/AtomHop.h" "$core/libatomhop_core.a" -liconv \
    -Xlinker -dead_strip -Xlinker -S -Xlinker -x Sources/*.swift -o "$app/Contents/MacOS/AtomHop"
/usr/bin/codesign --force --sign - --timestamp=none "$app"
/usr/bin/codesign --verify --deep --strict "$app"
python3 Scripts/package.py "$app" "$release"
