#!/usr/bin/env bash
# Builds game/bin/libstunts_native.linux.x86_64.so (the sound machine, the AdLib chip and the MT-32) in the
# compiler image. First run: fetches godot-cpp 4.4, ymfm and Munt (libmt32emu) into native/third_party and
# builds the image.
set -euo pipefail
cd "$(dirname "$0")"
IMAGE=localhost/stunts-native
[ -d third_party/godot-cpp ] || git clone -q --depth 1 --branch godot-4.4-stable https://github.com/godotengine/godot-cpp.git third_party/godot-cpp
[ -d third_party/ymfm ] || { git clone -q https://github.com/aaronsgiles/ymfm.git third_party/ymfm && git -C third_party/ymfm checkout -q 81aec25; }
if [ ! -d third_party/munt ]; then
	git clone -q --depth 1 --branch libmt32emu_2_7_3 https://github.com/munt/munt.git third_party/munt
fi
# Munt's config.h, as its CMake build writes it for a static C++ library
CONFIG=third_party/munt/mt32emu/src/config.h
[ -f "$CONFIG" ] || sed -e 's/@libmt32emu_VERSION@/2.7.3/; s/@libmt32emu_VERSION_MAJOR@/2/; s/@libmt32emu_VERSION_MINOR@/7/' \
	-e 's/@libmt32emu_VERSION_PATCH@/3/; s/@libmt32emu_EXPORTS_TYPE@/0/; s/@libmt32emu_SHARED_DEFINITION@//' \
	-e 's/@libmt32emu_RUNTIME_VERSION_CHECK@/0/' third_party/munt/mt32emu/src/config.h.in > "$CONFIG"
podman image exists "$IMAGE" || podman build -t "$IMAGE" -f Containerfile .
podman run --rm -v "$PWD/..":/work:Z -w /work/native "$IMAGE" scons -j"$(nproc)" platform=linux target=template_release
