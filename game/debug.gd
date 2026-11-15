class_name Debug
extends RefCounted
## Development-only features. Set ENABLED to false for the final version.
##
## Currently gated: the free camera (F key, --free) and the command line flags
## in DEBUG_FLAGS, and the input script (input_script.gd). Add anything else that must not ship to this file.

const ENABLED := true

## Command line flags that exist only for development and testing.
const DEBUG_FLAGS := ["free", "labels", "sequence", "cams", "drive-shots", "input", "out", "place", "camera", "dash", "no-intro", "gallery", "crash-at", "crash-kind", "record", "replay", "cloud-random", "window", "near", "soundboard", "input-script"]
