class_name LaunchFlags
extends RefCounted
## Command line flags after `--`: `--name=value` or `--name` (true). Debug flags (Debug.DEBUG_FLAGS)
## are dropped unless Debug.ENABLED.


## The flags of this launch. With `--replay=FILE` the recording is loaded into `recorder` and the
## flags of its session (car, track, camera ...) that are not given now are taken from it.
static func parse(recorder: DriveRecorder) -> Dictionary:
	var flags := {}
	for arg in OS.get_cmdline_user_args():
		if not arg.begins_with("--"):
			continue
		var parts := arg.substr(2).split("=", true, 1)
		if Debug.ENABLED or not parts[0] in Debug.DEBUG_FLAGS:
			flags[parts[0]] = parts[1] if parts.size() > 1 else true
	if Debug.ENABLED and flags.has("replay"):
		recorder.load_replay(flags["replay"])
		for name in recorder.replay_flags:
			if not flags.has(name):
				flags[name] = recorder.replay_flags[name]
	return flags
