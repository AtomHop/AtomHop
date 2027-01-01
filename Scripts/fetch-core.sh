#!/usr/bin/env bash
# Pin the source of the shared engine independently of CLI release assets.
set -euo pipefail
cd "$(dirname "$0")/.."
commit=e62bbdbb773d84a39cbae42e8ba70c0de75b25dc593566bf3ab6a90c072c08c6
expected=d7b0107dcc847940a609d783a5c49111c42eb4651293ecf270d030c0eecb87c1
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
