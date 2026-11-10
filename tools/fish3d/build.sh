#!/bin/sh
# Turn a side-profile fish image into a 3D sprite sheet (13 yaw views, -90..90 in 15 degree steps, x a swim cycle).
# usage: aquarium/tools/fish3d/build.sh <name> <side-view length px> [thickness] [amp] [frames]
set -e
NAME=$1; LENGTH=$2; T=${3:-0.075}; AMP=${4:-0.06}; FRAMES=${5:-6}
HERE=$(cd "$(dirname "$0")" && pwd); ROOT=$HERE/../..
WORK=$ROOT/build/fish3d/$NAME; mkdir -p "$WORK"
cd "$HERE" && [ -d node_modules ] || npm install --silent
python3 "$HERE/prep.py" "$ROOT/assets/raw/fish_$NAME.png" "$HERE" "$NAME"
python3 -m http.server 8770 --bind 127.0.0.1 --directory "$HERE" >/dev/null 2>&1 & SERVER=$!
trap 'kill $SERVER' EXIT
sleep 1
rm -rf "$WORK/frames"
node "$HERE/render.mjs" "$WORK/frames" "t=$T&amp=$AMP" "$FRAMES"
python3 "$HERE/pack.py" "$WORK/frames" "$ROOT/assets/sheets/$NAME" "$LENGTH" \
    "$ROOT/../images/aquarium/sheet_$NAME.png"
