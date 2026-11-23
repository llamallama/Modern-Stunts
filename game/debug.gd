class_name Debug
extends RefCounted
## Development-only features: on in debug exports and headless runs, off in
## release exports (`RELEASE=1 ./build.sh`). Gate here what must not ship.

static var ENABLED := OS.is_debug_build()

const DEBUG_FLAGS := ["free", "labels", "sequence", "cams", "drive-shots", "input", "out", "place", "camera", "dash", "no-intro", "gallery", "crash-at", "crash-kind", "record", "replay", "cloud-random", "window", "near", "soundboard", "rumble-board", "input-script"]
