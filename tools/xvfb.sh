# Sourced by render_check.sh and screen_check.sh.
XVFB_TIMEOUT=30  # seconds for Xvfb to report its display number
xvfb() {  # SIZE: starts an Xvfb display of that size; sets DISPLAY and XPID
  local fifo fd d=""
  fifo=$(mktemp -u); mkfifo "$fifo"
  exec {fd}<> "$fifo"  # read-write, so opening it never waits for Xvfb
  rm -f "$fifo"
  Xvfb -displayfd 3 -screen 0 "${1}x24" -nolisten tcp -noreset 3>&$fd > /dev/null 2>&1 &
  XPID=$!
  read -r -t "$XVFB_TIMEOUT" -u "$fd" d  # Xvfb writes the number once it is ready
  exec {fd}<&-
  if [ -z "$d" ]; then
    echo "Xvfb did not report a display within $XVFB_TIMEOUT seconds" >&2
    kill "$XPID" 2> /dev/null
    return 1
  fi
  export DISPLAY=":$d"
  unset WAYLAND_DISPLAY
}
