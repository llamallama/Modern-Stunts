#!/usr/bin/env bash
# Drives the game by keyboard and mouse through --input-script (game/input_script.gd lists the commands).
#   tools/input.sh start [game flags ...]   launch the game (GAME, default build/linux/stunts) on a fresh
#                                           command file; its output goes to $DIR/game.log
#   tools/input.sh send 'CMD' ['CMD' ...]   append commands, wait until the game has run them and print
#                                           what they wrote to $DIR/commands.txt.log (log text, errors)
#   tools/input.sh stop                     send quit and wait for the game to end
# DIR (default scratch/input) holds the command file; relative paths in commands start where the game was
# launched (this project's root). The game needs --data-dir=PATH or STUNTS_DIR.
set -euo pipefail
cd "$(dirname "$0")/.."
DIR=${DIR:-scratch/input}
GAME=${GAME:-build/linux/stunts}
CMDS="$DIR/commands.txt"
TIMEOUT=${TIMEOUT:-120}

wait_ack() {
	local want end
	want=$(wc -l < "$CMDS")
	end=$((SECONDS + TIMEOUT))
	while [ "$(cat "$CMDS.ack" 2>/dev/null || echo 0)" -lt "$want" ]; do
		if ! kill -0 "$(cat "$DIR/pid")" 2>/dev/null; then
			echo "the game has ended (see $DIR/game.log)" >&2
			return 1
		fi
		if [ $SECONDS -ge $end ]; then
			echo "timed out after ${TIMEOUT}s" >&2
			return 1
		fi
		sleep 0.05
	done
}

case "${1:-}" in
start)
	shift
	mkdir -p "$DIR"
	: > "$CMDS"
	rm -f "$CMDS.ack" "$CMDS.log"
	"$GAME" -- --input-script="$CMDS" "$@" > "$DIR/game.log" 2>&1 &
	echo $! > "$DIR/pid"
	echo "started, pid $!"
	;;
send)
	shift
	before=$( (cat "$CMDS.log" 2>/dev/null || true) | wc -l)  # no log yet while the game starts
	printf '%s\n' "$@" >> "$CMDS"
	wait_ack
	tail -n +"$((before + 1))" "$CMDS.log" | grep -v '^[0-9]*: ' || true
	;;
stop)
	echo quit >> "$CMDS"
	pid=$(cat "$DIR/pid")
	while kill -0 "$pid" 2>/dev/null; do sleep 0.1; done
	;;
*)
	sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'
	exit 1
	;;
esac
