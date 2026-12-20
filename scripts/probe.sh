#!/bin/zsh
set -eu
cd "$(dirname "$0")/.."
app=.build/Probe.app
mkdir -p "$app/Contents/MacOS"
swiftc scripts/Probe.swift -o "$app/Contents/MacOS/Probe"
cat > "$app/Contents/Info.plist" <<'PLIST'
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Probe</string>
<key>CFBundleIdentifier</key><string>local.itpp129.probe</string>
<key>CFBundleName</key><string>ITPP129 Probe</string>
<key>LSUIElement</key><true/>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSBluetoothAlwaysUsageDescription</key><string>Find the ITPP129 and inspect its Bluetooth services without printing.</string>
</dict></plist>
PLIST
codesign -fs - "$app"
open -n -W --stdout "$PWD/.build/probe.log" --stderr "$PWD/.build/probe.err" "$app"
cat .build/probe.log .build/probe.err
