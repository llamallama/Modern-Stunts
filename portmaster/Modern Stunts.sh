#!/bin/bash
# PortMaster launcher: runs the game's own arm64 export under Westonpack, with
# gptokeyb2's virtual Xbox pad standing in for the device's buttons

# PortMaster preamble
XDG_DATA_HOME=${XDG_DATA_HOME:-$HOME/.local/share}
if [ -d "/opt/system/Tools/PortMaster/" ]; then
  controlfolder="/opt/system/Tools/PortMaster"
elif [ -d "/opt/tools/PortMaster/" ]; then
  controlfolder="/opt/tools/PortMaster"
elif [ -d "$XDG_DATA_HOME/PortMaster/" ]; then
  controlfolder="$XDG_DATA_HOME/PortMaster"
else
  controlfolder="/roms/ports/PortMaster"
fi
source $controlfolder/control.txt
[ -f "${controlfolder}/mod_${CFW_NAME}.txt" ] && source "${controlfolder}/mod_${CFW_NAME}.txt"
get_controls

GAMEDIR=/$directory/ports/modernstunts
GAME="modernstunts.$DEVICE_ARCH"
CONFDIR="$GAMEDIR/conf"

cd "$GAMEDIR"
> "$GAMEDIR/log.txt" && exec > >(tee "$GAMEDIR/log.txt") 2>&1
$ESUDO mkdir -p "$CONFDIR"

weston_dir=/tmp/weston
weston_runtime="weston_pkg_0.2"
$ESUDO mkdir -p "$weston_dir"
if [ ! -f "$controlfolder/libs/${weston_runtime}.squashfs" ]; then
  if [ ! -f "$controlfolder/harbourmaster" ]; then
    pm_show_error "This port needs the latest PortMaster: https://portmaster.games/" --title "PortMaster update needed"
    exit 1
  fi
  pm_message "Downloading the Westonpack runtime, this can take a few minutes..." --title "Please wait"
  $ESUDO $controlfolder/harbourmaster --quiet --no-check runtime_check "${weston_runtime}.squashfs"
fi
if [[ "$PM_CAN_MOUNT" != "N" ]]; then
  $ESUDO umount "$weston_dir" 2>/dev/null || true
fi
$ESUDO mount "$controlfolder/libs/${weston_runtime}.squashfs" "$weston_dir"

# Platform workaround: gptokeyb2's pad drops rumble and Westonpack blocks the
# real pad, so pass the first with FF_RUMBLE (bit 16, second-last word) open
rumble_flag=
for ev in /sys/class/input/event*; do
  dev=/dev/input/${ev##*/}
  read -ra ff < "$ev/device/capabilities/ff" && [ -w "$dev" ] || continue
  n=${#ff[@]}
  if (( n >= 2 && (0x${ff[n-2]} >> 16) & 1 )); then
    exec {rumble_fd}<>"$dev"
    rumble_flag="--rumble-fd=$rumble_fd"
    break
  fi
done

$GPTOKEYB2 "$GAME" -x > /dev/null 2>&1 &
pm_platform_helper "$GAMEDIR/$GAME"

# the game keeps its settings in XDG_DATA_HOME, here inside the port folder
$ESUDO env CRUSTY_BLOCK_INPUT=1 \
  WESTON_HEADLESS_WIDTH=$DISPLAY_WIDTH WESTON_HEADLESS_HEIGHT=$DISPLAY_HEIGHT \
  CRUSTY_RESOLUTION=${DISPLAY_WIDTH}x$DISPLAY_HEIGHT \
  $weston_dir/westonwrap.sh headless noop kiosk crusty_x11egl \
  XDG_DATA_HOME="$CONFDIR" "$GAMEDIR/$GAME" \
  --resolution ${DISPLAY_WIDTH}x$DISPLAY_HEIGHT -f \
  --rendering-driver opengl3_es --audio-driver ALSA -- $rumble_flag

$ESUDO $weston_dir/westonwrap.sh cleanup
if [[ "$PM_CAN_MOUNT" != "N" ]]; then
  $ESUDO umount "$weston_dir"
fi
pm_finish
