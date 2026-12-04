#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
engine="${GODOT_BIN:-godot}"
output="${1:-build/web}"
mkdir -p "$output"
output="$(cd "$output" && pwd)"
"$engine" --headless --editor --path . --import --quit
"$engine" --headless --path . --export-release Web "$output/index.html"
python3 web/pack-web.py "$output"
cp assets/studio-splash.png web/icon.svg web/manifest.webmanifest \
   web/apple-touch-icon.png web/icon-192.png web/icon-512.png \
   web/rtc.js web/pairing-qr.js web/qr-scanner.js web/online-lobby.js "$output/"
cp -R web/vendor "$output/"
touch "$output/.nojekyll"
