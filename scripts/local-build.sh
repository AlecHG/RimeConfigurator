#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
swift build -c release --product RimeConfigurator
app=dist/RimeConfigurator.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/RimeConfigurator "$app/Contents/MacOS/"
cp Assets/AppIcon.icns "$app/Contents/Resources/"
cp Assets/Info.plist "$app/Contents/"
codesign --force --sign - "$app"
codesign --verify --strict --deep "$app"
