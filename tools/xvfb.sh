# Sourced by render_check.sh and screen_check.sh.
XVFB_TIMEOUT=30  # seconds for Xvfb to report its display number
xvfb() {  # SIZE: starts an Xvfb display of that size; sets DISPLAY and XPID
  local fifo fd d=""
  fifo=$(mktemp -u); mkfifo "$fifo"
  exec {fd}<> "$fifo"  # read-write, so opening it never waits for Xvfb
  rm -f "$fifo"
  Xvfb -displayfd 3 -screen 0 "${1}x24" -nolisten tcp -noreset 3>&$fd > /dev/null 2>&1 &
  XPID=$!
  local end=$((${EPOCHREALTIME/[.,]/} + XVFB_TIMEOUT * 1000000))  # microseconds
  # Xvfb writes the number once it is ready; stop early if it exits
  while [ -z "$d" ] && kill -0 "$XPID" 2> /dev/null && [ "${EPOCHREALTIME/[.,]/}" -lt $end ]; do
    read -r -t 0.2 -u "$fd" d
  done
  exec {fd}<&-
  if [ -z "$d" ]; then
    if kill -0 "$XPID" 2> /dev/null; then
      echo "Xvfb did not report a display within $XVFB_TIMEOUT seconds" >&2
      kill "$XPID"
    else
      echo "Xvfb exited without reporting a display" >&2
    fi
    return 1
  fi
  export DISPLAY=":$d"
  unset WAYLAND_DISPLAY
}
