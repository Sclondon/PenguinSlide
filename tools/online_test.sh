#!/usr/bin/env bash
# Runs tests/online_test.gd as a host and a guest against a rooms server that is already up
# (node tools/dev_relay.mjs <scareathon-v3/server> 3112). Prints both copies' checks, and
# checks they agreed on the results of the race they both finished.
#
#     tools/online_test.sh [server url]
cd "$(dirname "$0")/.." || exit 1
GODOT="${GODOT:-C:/Program Files (x86)/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe}"
SERVER="${1:-http://127.0.0.1:3112}"
OUT="${TEMP:-/tmp}"
CODE_FILE="$OUT/penguins_room_$RANDOM.txt"

timeout 330 "$GODOT" --headless --audio-driver Dummy --path . -s res://tests/online_test.gd -- host "$CODE_FILE" "--server=$SERVER" > "$OUT/penguins_host.log" 2>&1 &
sleep 1
timeout 330 "$GODOT" --headless --audio-driver Dummy --path . -s res://tests/online_test.gd -- guest "$CODE_FILE" "--server=$SERVER" > "$OUT/penguins_guest.log" 2>&1
wait
grep -ahE "PASS|FAIL|ONLINE|RESULTS|ERROR|at:" "$OUT/penguins_host.log" "$OUT/penguins_guest.log"
HOST_LOOKS="$(grep -a "LOOKS 1:" "$OUT/penguins_host.log")"
GUEST_LOOKS="$(grep -a "LOOKS 1:" "$OUT/penguins_guest.log")"
if [ -n "$HOST_LOOKS" ] && [ "$HOST_LOOKS" = "$GUEST_LOOKS" ]; then
    echo "PASS  both copies show every racer in the same look ($HOST_LOOKS)"
else
    echo "FAIL  the copies disagree on the looks ($HOST_LOOKS / $GUEST_LOOKS)"
fi
for what in BUBBLES OWNER SHRINKS; do
    ONE="$(grep -a "$what 1:" "$OUT/penguins_host.log")"
    TWO="$(grep -a "$what 1:" "$OUT/penguins_guest.log")"
    if [ -n "$ONE" ] && [ "$ONE" = "$TWO" ]; then
        echo "PASS  both copies agree: $ONE"
    else
        echo "FAIL  the copies disagree: $ONE / $TWO"
        DISAGREE=1
    fi
done
HOST_RESULTS="$(grep -a "RESULTS 1:" "$OUT/penguins_host.log")"
GUEST_RESULTS="$(grep -a "RESULTS 1:" "$OUT/penguins_guest.log")"
if [ -n "$HOST_RESULTS" ] && [ "$HOST_RESULTS" = "$GUEST_RESULTS" ]; then
    echo "PASS  both copies show the same results for race 1"
else
    echo "FAIL  the copies disagree on race 1"
fi
[ -z "$DISAGREE" ] && [ "$HOST_RESULTS" = "$GUEST_RESULTS" ] && [ "$HOST_LOOKS" = "$GUEST_LOOKS" ] && ! grep -aqE "FAIL|ERROR" "$OUT/penguins_host.log" "$OUT/penguins_guest.log" && grep -aq "ALL PASS" "$OUT/penguins_host.log" && grep -aq "ALL PASS" "$OUT/penguins_guest.log"
