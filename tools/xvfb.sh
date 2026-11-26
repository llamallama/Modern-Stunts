# Sourced by render_check.sh and screen_check.sh.
xvfb() {  # SIZE: starts an Xvfb display of that size; sets DISPLAY and XPID
  local fifo d
  fifo=$(mktemp -u); mkfifo "$fifo"
  Xvfb -displayfd 3 -screen 0 "${1}x24" -nolisten tcp -noreset 3> "$fifo" > /dev/null 2>&1 &
  XPID=$!
  read -r d < "$fifo"; rm -f "$fifo"  # Xvfb writes the number once it is ready
  if [ -z "$d" ]; then
    echo "Xvfb did not start" >&2
    return 1
  fi
  export DISPLAY=":$d"
  unset WAYLAND_DISPLAY
}
