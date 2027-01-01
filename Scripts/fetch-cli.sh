#!/usr/bin/env bash
# The digest is reviewed in this repository, independently of the remote sidecar.
set -euo pipefail
cd "$(dirname "$0")/.."
tag=v0.1.0-alpha.4
archive="atomhop-$tag-macos-arm64.tar.gz"
expected="ca40878b7e3987aef229fd44b058406e28901231c8e07ed8e0ce74b2383e2b3b"
test "$tag" = "v$(/usr/bin/plutil -extract AtomHopRelease raw -o - Resources/Info.plist)"
test ! -e "$1/atomhop-$tag-macos-arm64"
mkdir -p "$1"
cd "$1"
curl --fail --show-error --silent --location --proto '=https' --proto-redir '=https' \
  --connect-timeout 10 --max-time 120 --retry 3 --max-filesize 67108864 \
  "https://github.com/AtomHop/atomhop-cli/releases/download/$tag/$archive" -o "$archive"
printf '%s  %s\n' "$expected" "$archive" | shasum -a 256 -c -
tar -xzf "$archive"
(cd "atomhop-$tag-macos-arm64" && shasum -a 256 -c SHA256SUMS >/dev/null)
