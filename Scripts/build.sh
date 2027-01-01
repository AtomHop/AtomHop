#!/usr/bin/env bash
# Build from one verified, unpacked CLI distribution. Never fetch or sign
# another vendor's app or extension.
set -euo pipefail
cd "$(dirname "$0")/.."
test "$(uname -s)-$(uname -m)" = Darwin-arm64
cli=$(cd "$1" && pwd)
out=$2
test ! -e "$out/AtomHop.app"
mkdir -p "$out" "$out/modules"
out=$(cd "$out" && pwd)
app="$out/AtomHop.app"
mkdir -p "$app/Contents/"{MacOS,Helpers,Resources}
resources="$app/Contents/Resources"
release=$(/usr/bin/plutil -extract AtomHopRelease raw -o - Resources/Info.plist)
[[ "$release" =~ ^[0-9]+\.[0-9]+\.[0-9]+-alpha\.[0-9]+$ ]]
test -x "$cli/atomhop"
(cd "$cli" && shasum -a 256 -c SHA256SUMS >/dev/null)
test "$(file -b "$cli/atomhop")" = "Mach-O 64-bit executable arm64" || /usr/bin/lipo -verify_arch arm64 "$cli/atomhop"
/usr/bin/codesign --verify --strict "$cli/atomhop"
test "$("$cli/atomhop" version)" = "atomhop $release"
install -m 755 "$cli/atomhop" "$app/Contents/Helpers/atomhop"
install -m 644 Resources/Info.plist "$app/Contents/"
install -m 644 Resources/AppIcon.icns LICENSE "$resources/"
mkdir -p "$resources/CLI"
install -m 644 "$cli/THIRD-PARTY.md" "$cli/LICENSE" "$resources/CLI/"
cp -R "$cli/licenses" "$resources/CLI/licenses"
export MACOSX_DEPLOYMENT_TARGET=14.0 ZERO_AR_DATE=1
xcrun swiftc -swift-version 5 -target arm64-apple-macosx14.0 -parse-as-library -warnings-as-errors \
    -O -whole-module-optimization -module-cache-path "$out/modules" \
    -file-prefix-map "$PWD=/src/atomhop-desktop" -Xlinker -reproducible \
    -Xlinker -S -Xlinker -x Sources/*.swift -o "$app/Contents/MacOS/AtomHop"
/usr/bin/codesign --force --sign - --timestamp=none "$app"
/usr/bin/codesign --verify --deep --strict "$app"
python3 Scripts/package.py "$app" "$release"
