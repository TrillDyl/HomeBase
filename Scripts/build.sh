#!/bin/bash
# Builds build/HomeBase.app. With --install, also copies it to ~/Applications.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
app=build/HomeBase.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/HomeBase "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
codesign --force --sign - "$app"

if [[ "${1:-}" == "--install" ]]; then
    mkdir -p ~/Applications
    rm -rf ~/Applications/HomeBase.app
    cp -R "$app" ~/Applications/
    echo "Installed ~/Applications/HomeBase.app (quit and reopen HomeBase if it was running)"
else
    echo "Built $app"
fi
