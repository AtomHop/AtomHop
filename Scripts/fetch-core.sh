#!/usr/bin/env bash
# Pin the source of the shared engine independently of CLI release assets.
set -euo pipefail
cd "$(dirname "$0")/.."
commit=6a90df262447c11c8d1888847182393d13568ec6860ec5c2f179169671cfe814
expected=6e56121e24c8e33878193eeb1943a76163f0649efbf70fe2587eb66d80a56852
destination=${1:?Supply a new build directory}
test ! -e "$destination"
mkdir -p "$destination"
destination=$(cd "$destination" && pwd)
source_dir="$destination/atomhop-cli-$commit"
archive="$destination/engine.tar.gz"
curl --fail --show-error --silent --location --proto '=https' --proto-redir '=https' \
  --connect-timeout 10 --max-time 120 --retry 3 --max-filesize 33554432 \
  "https://github.com/AtomHop/atomhop-cli/archive/$commit.tar.gz" -o "$archive"
printf '%s  %s\n' "$expected" "$archive" | shasum -a 256 -c -
tar -xzf "$archive" -C "$destination"
test "$(rustc --version | cut -d' ' -f2)" = 1.90.0
test -f "$source_dir/src/lib.rs"
bash "$source_dir/scripts/build-core.sh" "$destination/core"
