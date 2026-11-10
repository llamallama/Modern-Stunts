#!/usr/bin/env bash
# Usage: ./build.sh [Linux|Windows|macOS ...]  (default: all)
set -euo pipefail
cd "$(dirname "$0")"

IMAGE=${GODOT_IMAGE:-docker.io/barichello/godot-ci:4.4}
presets=("$@")
[ ${#presets[@]} -eq 0 ] && presets=(Linux Windows macOS)

mkdir -p build/linux build/windows build/macos
for p in "${presets[@]}"; do
	podman run --rm -v "$PWD":/work:Z -w /work/game "$IMAGE" \
		sh -c "godot --headless --import >/dev/null 2>&1; godot --headless --export-release '$p'"
done
