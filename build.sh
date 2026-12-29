#!/bin/zsh
set -eu
cd "${0:A:h}"
mkdir -p build/VirtualScreenBar.app/Contents/MacOS
clang -arch arm64 -arch x86_64 -mmacosx-version-min=13.0 -fobjc-arc -Wall -Wextra Sources/main.m -framework Carbon -framework Cocoa -framework CoreGraphics -framework IOKit -o build/VirtualScreenBar.app/Contents/MacOS/VirtualScreenBar
cat > build/VirtualScreenBar.app/Contents/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict><key>CFBundleExecutable</key><string>VirtualScreenBar</string><key>CFBundleIdentifier</key><string>local.tony.VirtualScreenBar</string><key>CFBundleName</key><string>VirtualScreenBar</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>0.2.2</string><key>CFBundleVersion</key><string>4</string><key>LSMinimumSystemVersion</key><string>13.0</string><key>LSUIElement</key><true/></dict></plist>
PLIST
codesign --force --sign - build/VirtualScreenBar.app
