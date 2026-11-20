class_name LaunchFlags
extends RefCounted
## Command line flags after `--`, debug ones dropped unless Debug.ENABLED.
## Every flag is listed in docs/flags.md.


## Flags that name a path. Godot 4.7 reads a relative one from res://, so it is
## taken from PWD instead (kept as given without PWD).
const PATH_FLAGS := ["data-dir", "track", "settings", "plugins-dir", "out", "sequence", "gallery", "rpl",
		"record", "replay", "input-script"]


static func _from_start_dir(path: String) -> String:
	var start := OS.get_environment("PWD")
	if start == "" or not path.is_relative_path():
		return path
	return start.path_join(path).simplify_path()


## With `--replay=FILE` the recording loads into `recorder`, and its session's
## flags fill in those not given now.
static func parse(recorder: DriveRecorder) -> Dictionary:
	var flags := {}
	for arg in OS.get_cmdline_user_args():
		if not arg.begins_with("--"):
			continue
		var parts := arg.substr(2).split("=", true, 1)
		if Debug.ENABLED or not parts[0] in Debug.DEBUG_FLAGS:
			flags[parts[0]] = parts[1] if parts.size() > 1 else true
			if parts.size() > 1 and parts[0] in PATH_FLAGS:
				flags[parts[0]] = _from_start_dir(parts[1])
	if Debug.ENABLED and flags.has("replay"):
		recorder.load_replay(flags["replay"])
		for name in recorder.replay_flags:
			if not flags.has(name):
				flags[name] = recorder.replay_flags[name]
	return flags
