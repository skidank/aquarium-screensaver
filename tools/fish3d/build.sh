#!/bin/sh
# Turn a side-profile fish image into a 3D sprite sheet in assets/sheets/.
# usage: aquarium/tools/fish3d/build.sh <name> <side-view length px> [thickness] [amp] [turn beats]
set -e
NAME=$1; LENGTH=$2; T=${3:-0.075}; AMP=${4:-0.06}; BEATS=${5:-2}
HERE=$(cd "$(dirname "$0")" && pwd); ROOT=$HERE/../..
WORK=$ROOT/build/fish3d/$NAME; mkdir -p "$WORK"
cd "$HERE" && [ -d node_modules ] || npm install --silent
python3 "$HERE/prep.py" "$ROOT/assets/raw/fish_$NAME.png" "$HERE" "$NAME"
python3 -m http.server 8770 --bind 127.0.0.1 --directory "$HERE" >/dev/null 2>&1 & SERVER=$!
trap 'kill $SERVER' EXIT
sleep 1
rm -rf "$WORK/frames"
node "$HERE/render.mjs" "$WORK/frames" "t=$T&amp=$AMP" 10 30 "$BEATS"
python3 "$HERE/pack.py" "$WORK/frames" "$ROOT/assets/sheets/$NAME" 8 "$LENGTH" \
    "$ROOT/../images/aquarium/sheet_$NAME.png"
