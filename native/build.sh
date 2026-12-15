#!/usr/bin/env bash
# [RELEASE=1] native/build.sh [linux|linux-arm64|windows|macos]: builds
# game/bin/libstunts_native in the compiler image; the first run fetches
# godot-cpp, ymfm and Munt into third_party/
set -euo pipefail
cd "$(dirname "$0")"
PLATFORM=${1:-linux}
ARCH=
# linux-arm64 is the PortMaster build for ARM handhelds
[ "$PLATFORM" = linux-arm64 ] && PLATFORM=linux && ARCH=arm64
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
# cached layers make this quick, and a changed Containerfile rebuilds the image
podman build -q -t "$IMAGE" -f Containerfile . >/dev/null
SCONS="scons -j$(nproc) platform=$PLATFORM ${ARCH:+arch=$ARCH} target=template_release custom_tools=scons_tools"
# a debug macOS build is for Apple silicon alone; a release one also builds for
# Intel, one architecture per run with Zig, and lipo joins the two libraries
if [ "$PLATFORM" = macos ] && [ -z "${RELEASE:-}" ]; then
	SCONS="$SCONS arch=arm64"
elif [ "$PLATFORM" = macos ]; then
	LIB=../game/bin/libstunts_native.macos
	SCONS="$SCONS arch=arm64 && $SCONS arch=x86_64 \
	&& llvm-lipo-19 -create -output $LIB.universal.dylib $LIB.arm64.dylib $LIB.x86_64.dylib && rm $LIB.arm64.dylib $LIB.x86_64.dylib"
fi
podman run --rm -v "$PWD/..":/work:Z -w /work/native "$IMAGE" sh -c "$SCONS"
