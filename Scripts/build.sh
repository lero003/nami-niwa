#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist .build

bundle() {
    local output="$1" name="$2" suffix="$3" kind="$4" extra="$5"
    mkdir -p "$output/Contents/MacOS" "$output/Contents/Resources"
    cat > "$output/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
<key>CFBundleName</key><string>波庭</string>
<key>CFBundleDisplayName</key><string>波庭</string>
<key>CFBundleExecutable</key><string>$name</string>
<key>CFBundleIdentifier</key><string>local.naminiwa.$suffix</string>
<key>CFBundlePackageType</key><string>$kind</string>
<key>CFBundleShortVersionString</key><string>0.6.2</string>
<key>CFBundleVersion</key><string>9</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
$extra
</dict>
</plist>
PLIST
    plutil -lint "$output/Contents/Info.plist"
}

sign() {
    codesign --force --sign - "$1"
    codesign --verify --strict "$1"
}

if [[ "${1:-}" != saver ]]; then
    swift build -c release
    app="${APP_OUTPUT:-dist/波庭.app}"
    bundle "$app" NamiNiwa app APPL '<key>NSHighResolutionCapable</key><true/><key>CFBundleIconFile</key><string>Garden.icns</string>'
    cp "$(swift build -c release --show-bin-path)/NamiNiwa" "$app/Contents/MacOS/"
    swift Scripts/icon.swift
    iconutil -c icns .build/Garden.iconset -o "$app/Contents/Resources/Garden.icns"
    sign "$app"
fi
if [[ "${1:-}" != app ]]; then
    saver="${SAVER_OUTPUT:-dist/波庭.saver}"
    bundle "$saver" WaveSaver saver BNDL '<key>NSPrincipalClass</key><string>NamiNiwaSaverView</string>'
    swiftc -swift-version 6 -O -target "$(uname -m)-apple-macosx14.0" -module-name WaveSaver \
        -whole-module-optimization -emit-object \
        Sources/NamiNiwa/Light/*.swift Saver/WaveSaver.swift -o .build/WaveSaver.o
    swiftc -target "$(uname -m)-apple-macosx14.0" -Xlinker -bundle -Xlinker -dead_strip \
        .build/WaveSaver.o -o "$saver/Contents/MacOS/WaveSaver"
    sign "$saver"
    swift Scripts/check-saver.swift "$saver"
fi
