#!/usr/bin/env bash
# Pin the source of the shared engine independently of CLI release assets.
set -euo pipefail
cd "$(dirname "$0")/.."
commit=51dc1c7671991071c21edc89c59417db599384a16da00c40d2b617f322eb323d
expected=e31a7d1e84276bfb0cb72f19f8db4c2cc4869d7dfd55927bfd68eb21d2f643ee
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
bash Scripts/prepare-provider.sh "$destination/core"
