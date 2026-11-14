#!/usr/bin/env bash
# Builds game/bin/libstunts_native.linux.x86_64.so (the AdLib chip) in the compiler image.
# First run: fetches godot-cpp 4.4 and ymfm into native/third_party and builds the image.
set -euo pipefail
cd "$(dirname "$0")"
IMAGE=localhost/stunts-native
[ -d third_party/godot-cpp ] || git clone -q --depth 1 --branch godot-4.4-stable https://github.com/godotengine/godot-cpp.git third_party/godot-cpp
[ -d third_party/ymfm ] || { git clone -q https://github.com/aaronsgiles/ymfm.git third_party/ymfm && git -C third_party/ymfm checkout -q 81aec25; }
podman image exists "$IMAGE" || podman build -t "$IMAGE" -f Containerfile .
podman run --rm -v "$PWD/..":/work:Z -w /work/native "$IMAGE" scons -j"$(nproc)" platform=linux target=template_release
