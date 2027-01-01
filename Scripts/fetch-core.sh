#!/usr/bin/env bash
# Pin the source of the shared engine independently of CLI release assets.
set -euo pipefail
cd "$(dirname "$0")/.."
commit=c084f93682bb7ca6daee7362747e3913905b0022307da5744c4baeda91b5ba49
expected=ecfef9d88e1df9b248050e924f711cd78abc1f29047734e59f8ebd731cd73af9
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
