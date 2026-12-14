#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build dist
swiftc -swift-version 6 -O Sources/GardenCore/*.swift Sources/NamiNiwa/Light/*.swift Scripts/Preview.swift -o .build/preview
output=dist/Ripples.mp4
if [[ "${1:-}" == "--network" ]]; then output=dist/Network.mp4; fi
if [[ "${1:-}" == "--orbit" ]]; then output=dist/Orbit.mp4; fi
if [[ "${1:-}" == "--links" ]]; then output=dist/Connections.mp4; fi
temporary=".build/preview-$$.mp4"
trap 'rm -f "$temporary"' EXIT
.build/preview "$@" | ffmpeg -v error -y -f rawvideo -pix_fmt bgra -s 1440x810 -framerate 30 -i - \
    -c:v libx264 -preset veryfast -crf 15 -pix_fmt yuv420p -movflags +faststart "$temporary"
mv "$temporary" "$output"
