#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist .build
stage=""
clean_stage() {
    if [[ -n "$stage" ]]; then rm -rf -- "$stage"; fi
}
trap clean_stage EXIT
prepare_stage() {
    clean_stage
    mkdir -p "$(dirname "$1")"
    stage=$(mktemp -d "$(dirname "$1")/.naminiwa.XXXXXXXX")
}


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
<key>CFBundleShortVersionString</key><string>0.7.1</string>
<key>CFBundleVersion</key><string>11</string>
<key>NSHumanReadableCopyright</key><string>© 2026 葉桜ラボ (Hazakura Lab)</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
$extra
</dict>
</plist>
PLIST
    plutil -lint "$output/Contents/Info.plist"
    cp LICENSE "$output/Contents/Resources/LICENSE"
}

sign() {
    codesign --force --sign - "$1"
    codesign --verify --strict "$1"
}

if [[ "${1:-}" != saver ]]; then
    swift build -c release
    output="${APP_OUTPUT:-dist/波庭.app}"
    prepare_stage "$output"
    app="$stage/波庭.app"
    bundle "$app" NamiNiwa app APPL '<key>NSHighResolutionCapable</key><true/><key>CFBundleIconFile</key><string>Garden.icns</string>'
    cp "$(swift build -c release --show-bin-path)/NamiNiwa" "$app/Contents/MacOS/"
    swift Scripts/icon.swift
    iconutil -c icns .build/Garden.iconset -o "$app/Contents/Resources/Garden.icns"
    sign "$app"
    swift Scripts/install-bundle.swift "$app" "$output"
fi
if [[ "${1:-}" != app ]]; then
    output="${SAVER_OUTPUT:-dist/波庭.saver}"
    prepare_stage "$output"
    saver="$stage/波庭.saver"
    bundle "$saver" WaveSaver saver BNDL '<key>NSPrincipalClass</key><string>NamiNiwaSaverView</string>'
    swiftc -swift-version 6 -O -target "$(uname -m)-apple-macosx14.0" -module-name WaveSaver \
        -whole-module-optimization -emit-object \
        Sources/NamiNiwa/Light/*.swift Saver/WaveSaver.swift -o .build/WaveSaver.o
    swiftc -target "$(uname -m)-apple-macosx14.0" -Xlinker -bundle -Xlinker -dead_strip \
        .build/WaveSaver.o -o "$saver/Contents/MacOS/WaveSaver"
    sign "$saver"
    swift Scripts/check-saver.swift "$saver"
    swift Scripts/install-bundle.swift "$saver" "$output"
fi
