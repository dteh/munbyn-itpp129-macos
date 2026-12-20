#!/bin/zsh
# Modified by dteh on 2026-12-20 for ITPP129 Print, based on Munbyn Easy Print by Austin Blade (GPL-2.0-or-later).
# Builds "build/ITPP129 Print.app". Pass --install to copy it to
# ~/Applications and launch it (launch-at-login needs a stable location).
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/ITPP129 Print.app"
# Build for this Mac.
BUILD=(swift build -c release)
"${BUILD[@]}"

if [[ ! -f Resources/AppIcon.icns ]]; then
  ICONSET="$(mktemp -d)/AppIcon.iconset"
  swift scripts/make-icon.swift "$ICONSET"
  iconutil -c icns "$ICONSET" -o Resources/AppIcon.icns
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$("${BUILD[@]}" --show-bin-path)/MunbynEasyPrint" "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
# Strip local source paths from the packaged executable before signing.
strip -S "$APP/Contents/MacOS/MunbynEasyPrint"
codesign --force --sign "${SIGN_IDENTITY:--}" --timestamp=none "$APP"
codesign --verify --strict "$APP"
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
  dest="$HOME/Applications/ITPP129 Print.app"
  mkdir -p "$HOME/Applications"
  if [[ -e "$dest" ]]; then
    echo "App already installed. Quit and move the old copy first."
    exit 1
  fi
  ditto "$APP" "$dest"
  open "$dest"
fi
