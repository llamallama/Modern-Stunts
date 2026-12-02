#!/usr/bin/env bash
# Usage: tools/input.sh start [game flags] | send 'CMD' ... | stop
# Drives the game through --input-script; env vars in docs/tools.md
set -euo pipefail
cd "$(dirname "$0")/.."
DIR=${DIR:-scratch/input}
GAME=${GAME:-build/linux/modern-stunts}
CMDS="$DIR/commands.txt"
TIMEOUT=${TIMEOUT:-120}

wait_ack() {
	local want end got
	want=$(wc -l < "$CMDS")
	end=$((SECONDS + TIMEOUT))
	while got=$(cat "$CMDS.ack" 2>/dev/null); [ "${got:-0}" -lt "$want" ]; do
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
	end=$((SECONDS + TIMEOUT))
	while kill -0 "$pid" 2>/dev/null; do
		if [ $SECONDS -ge $end ]; then
			kill "$pid" 2>/dev/null
			echo "no quit after ${TIMEOUT}s, killed pid $pid" >&2
			break
		fi
		sleep 0.1
	done
	;;
*)
	sed -n '2,3p' "$0" | sed 's/^# \{0,1\}//'
	exit 1
	;;
esac
