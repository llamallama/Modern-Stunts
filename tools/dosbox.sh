#!/bin/bash
# The original in the DOSBox Staging Flatpak with tools/dosbox/stunts.conf (~/Downloads as C:,
# 10000 cycles, STUNTS_K.EXE). X11=1 runs it under XWayland instead of Wayland (this run only).
cd "$(dirname "$0")/.."
conf="$PWD/tools/dosbox/stunts.conf"
if [ "${X11:-0}" = 1 ]; then
  exec flatpak run --socket=x11 --nosocket=wayland --env=SDL_VIDEODRIVER=x11 io.github.dosbox-staging -conf "$conf" "$@"
fi
exec flatpak run io.github.dosbox-staging -conf "$conf" "$@"
