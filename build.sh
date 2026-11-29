#!/usr/bin/env bash
# [RELEASE=1] ./build.sh [Linux|Windows ...]: debug exports in build/, release
# ones in build/release/ (docs/tools.md)
set -euo pipefail
cd "$(dirname "$0")"

IMAGE=${GODOT_IMAGE:-docker.io/barichello/godot-ci:4.7.2}
presets=("$@")
[ ${#presets[@]} -eq 0 ] && presets=(Linux Windows)

mkdir -p build/linux build/windows build/release/linux build/release/windows
for p in "${presets[@]}"; do
	native/build.sh "${p,,}"
	if [ -n "${RELEASE:-}" ]; then
		[ "$p" = Windows ] && out=../build/release/windows/stunts.exe || out=../build/release/linux/stunts
		cmd="--export-release '$p' $out"
	else
		cmd="--export-debug '$p'"
	fi
	podman run --rm -v "$PWD":/work:Z -w /work/game "$IMAGE" \
		sh -c "godot --headless --import >/dev/null 2>&1; godot --headless $cmd"
	if [ -n "${RELEASE:-}" ]; then
		cp THIRD-PARTY-NOTICES.txt "build/release/${p,,}/"
		if [ "$p" = Linux ]; then appimage/build.sh; fi
	fi
done
