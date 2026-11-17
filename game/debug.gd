class_name Debug
extends RefCounted
## Development-only features: on in debug exports and headless runs, off in release exports
## (`RELEASE=1 ./build.sh`).
##
## Currently gated: the free camera (F key, --free), the car reset (Backspace), the command line flags
## in DEBUG_FLAGS, and the input script (input_script.gd). Add anything else that must not ship to this file.

static var ENABLED := OS.is_debug_build()

## Command line flags that exist only for development and testing.
const DEBUG_FLAGS := ["free", "labels", "sequence", "cams", "drive-shots", "input", "out", "place", "camera", "dash", "no-intro", "gallery", "crash-at", "crash-kind", "record", "replay", "cloud-random", "window", "near", "soundboard", "input-script"]
