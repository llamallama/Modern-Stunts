#!/usr/bin/env bash
# Usage: [RELEASE=1] ./build.sh [Linux|Windows ...]  (default: all)
# Debug exports (Debug.ENABLED: free camera, car reset, debug flags) go to build/linux, build/windows;
# RELEASE=1 makes release exports in build/release/linux, build/release/windows instead.
set -euo pipefail
cd "$(dirname "$0")"

IMAGE=${GODOT_IMAGE:-docker.io/barichello/godot-ci:4.7.2}
presets=("$@")
[ ${#presets[@]} -eq 0 ] && presets=(Linux Windows)

mkdir -p build/linux build/windows build/release/linux build/release/windows
# the native sound library (Linux only for now): native/build.sh
[[ " ${presets[*]} " == *" Linux "* ]] && native/build.sh
for p in "${presets[@]}"; do
	if [ -n "${RELEASE:-}" ]; then
		[ "$p" = Windows ] && out=../build/release/windows/stunts.exe || out=../build/release/linux/stunts
		cmd="--export-release '$p' $out"
	else
		cmd="--export-debug '$p'"
	fi
	podman run --rm -v "$PWD":/work:Z -w /work/game "$IMAGE" \
		sh -c "godot --headless --import >/dev/null 2>&1; godot --headless $cmd"
done
