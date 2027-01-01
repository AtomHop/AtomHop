#!/usr/bin/env bash
# Keep the provider's signed package intact. Never install it at build time.
set -euo pipefail
core=$(cd "$1" && pwd)
installer="$core/ProxyBridge.pkg"
url=https://github.com/InterceptSuite/ProxyBridge/releases/download/v4.3.0_Macos/ProxyBridge-v4.3.0-Universal-Installer.pkg
digest=acc5c06c8a06ebe8d7ef99d3472bc0dbc2e15e7651c7a1191de81af668e457d2
if [[ $# == 2 ]]; then
  install -m 644 "$2" "$installer"
else
  curl -qfsSL --connect-timeout 15 --max-time 90 --retry 2 --max-filesize 8388608 \
    --proto '=https' --proto-redir '=https' "$url" -o "$installer"
fi
printf '%s  %s\n' "$digest" "$installer" | shasum -a 256 -c -
/usr/sbin/pkgutil --check-signature "$installer" | grep 'Developer ID Installer: .* (L4HJT32Z59)'
/usr/sbin/spctl --assess --type install "$installer"
