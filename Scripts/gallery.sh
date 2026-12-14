#!/bin/bash
# All gallery assets are rendered using the synthetic readings from Preview.swift.
set -euo pipefail
cd "$(dirname "$0")/.."
Scripts/preview.sh
Scripts/preview.sh --links
ffmpeg -v error -y -ss 12.58 -i dist/Connections.mp4 -frames:v 1 -vf scale=1080:-2 docs/connections.png
ffmpeg -v error -y -ss 12.6 -i dist/Ripples.mp4 -frames:v 1 -vf scale=1080:-2 docs/trails.png
ffmpeg -v error -y -ss 8 -t 8 -i dist/Connections.mp4 \
    -filter_complex 'fps=12,scale=576:-2:flags=lanczos,split[a][b];[a]palettegen=max_colors=128[p];[b][p]paletteuse=dither=bayer:bayer_scale=4' \
    -loop 0 docs/garden.gif
