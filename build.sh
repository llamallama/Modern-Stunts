#!/usr/bin/env bash
# [RELEASE=1] ./build.sh [Linux|Windows|macOS ...]: debug exports in build/,
# release ones in build/release/ (docs/tools.md)
set -euo pipefail
cd "$(dirname "$0")"

IMAGE=${GODOT_IMAGE:-docker.io/barichello/godot-ci:4.7.2}
# macOS exports with Godot's official editor and template (export/Containerfile)
MAC_IMAGE=localhost/stunts-export
presets=("$@")
[ ${#presets[@]} -eq 0 ] && presets=(Linux Windows)

mkdir -p build/{linux,windows,macos} build/release/{linux,windows,macos}
for p in "${presets[@]}"; do
	native/build.sh "${p,,}"
	image=$IMAGE
	if [ "$p" = macOS ]; then
		podman build -q -t "$MAC_IMAGE" export >/dev/null
		image=$MAC_IMAGE
	fi
	if [ -n "${RELEASE:-}" ]; then
		case $p in
			Windows) out=../build/release/windows/stunts.exe ;;
			macOS) out=../build/release/macos/stunts-macos.zip ;;
			*) out=../build/release/linux/stunts ;;
		esac
		cmd="--export-release '$p' $out"
	else
		cmd="--export-debug '$p'"
	fi
	podman run --rm -v "$PWD":/work:Z -w /work/game "$image" \
		sh -c "godot --headless --import >/dev/null 2>&1; godot --headless $cmd"
	if [ -n "${RELEASE:-}" ]; then
		cp THIRD-PARTY-NOTICES.txt "build/release/${p,,}/"
		if [ "$p" = Linux ]; then appimage/build.sh; fi
	fi
done
