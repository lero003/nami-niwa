#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
swiftc -O -swift-version 6 -D RATE_BENCHMARK Sources/GardenCore/*.swift \
    Sources/NamiNiwa/{Radio,Traffic}.swift Scripts/CompareRates.swift -o .build/compare-rates
.build/compare-rates
