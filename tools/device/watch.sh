#!/bin/sh
# Measure the screensaver on the Roku while it runs: waits until the Roku shows
# it (Settings > Theme > Screensavers > Preview, or the idle timer), logs its
# console (port 8087) for SECS seconds, reads free texture memory (port 8080,
# r2d2_bitmaps) 30 s in, then prints a summary: memory, errors, the lowest fps,
# the most fish on screen, and how often each mirror-copy skip rate was seen.
# usage: ROKU=<ip> tools/device/watch.sh [secs=200] [logdir=build/device]
# Pass: fps lines hold 59.6-60, no "pacing to 30 fps", no errors (CLAUDE.md).
set -e
: "${ROKU:?set ROKU to the Roku IP address}"
SECS=${1:-200}; DIR=${2:-build/device}
mkdir -p "$DIR"; LOG=$DIR/console.log; MEM=$DIR/memory.txt
until curl -s -m 4 "http://$ROKU:8060/query/active-app" | grep -q "<screensaver"; do sleep 5; done
echo "screensaver up $(date +%T)"
sleep 3
(sleep 30; (echo r2d2_bitmaps; sleep 3) | nc -w 6 "$ROKU" 8080 | grep -i "available texture" | head -1 > "$MEM") &
nc "$ROKU" 8087 < /dev/zero > "$LOG" 2>&1 & NC=$!
sleep "$SECS"; kill $NC 2>/dev/null || true
wait
cat "$MEM"
grep -aE "rror|Crash|pacing to 30" "$LOG" | head -5 || true
echo "fps lowest: $(grep -a 'aquarium fps' "$LOG" | awk '{print $3}' | sort -n | head -3 | tr '\n' ' ')"
echo "most fish on screen: $(grep -a 'aquarium fps' "$LOG" | awk '{print $7}' | sort -n | tail -1)"
echo "skipped copies/s (count x rate): $(grep -a 'aquarium fps' "$LOG" | awk '{print $12}' | sort -n | uniq -c | awk '{printf "%sx%s ", $1, $2}')"
echo "fps lines: $(grep -ac 'aquarium fps' "$LOG")  (log: $LOG)"
