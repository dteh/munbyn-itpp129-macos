#!/bin/zsh
# Offline tests. Neither a running app nor access to Bluetooth is needed.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app/Contents/Developer ]]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
export LZO_FIXTURE_DIR="$PWD/.build/fixtures"
mkdir -p "$LZO_FIXTURE_DIR"
swift test --scratch-path .build/xcode
if command -v brew >/dev/null && prefix="$(brew --prefix lzo 2>/dev/null)" && [[ -f "$prefix/include/lzo/lzo1x.h" ]]; then
  cc scripts/verify-lzo.c -I"$prefix/include" -L"$prefix/lib" -llzo2 -o .build/verify-lzo
  .build/verify-lzo "$LZO_FIXTURE_DIR"
fi
