class_name LaunchFlags
extends RefCounted
## Command line flags after `--`, debug ones dropped unless Debug.ENABLED.
## Every flag is listed in docs/flags.md.


## Flags that name a path. Godot 4.7 reads a relative one from res://, so it is
## taken from PWD instead (kept as given without PWD).
const PATH_FLAGS := ["data-dir", "track", "settings", "plugins-dir", "out", "sequence", "gallery", "rpl",
		"record", "replay", "input-script", "remote-input"]


## `path` from the folder the game started in (PWD) when relative.
static func from_start_dir(path: String) -> String:
	var start := OS.get_environment("PWD")
	if start == "" or not path.is_relative_path():
		return path
	return start.path_join(path).simplify_path()


## app_dir's answer, worked out on its first call.
static var _app_dir := ""


## The folder the game runs from; the .AppImage file's or the macOS .app
## bundle's when it runs as one, so nothing goes inside the signed bundle.
static func app_dir() -> String:
	if _app_dir == "":
		_app_dir = _find_app_dir()
	return _app_dir


static func _find_app_dir() -> String:
	var image := OS.get_environment("APPIMAGE")
	if image != "":
		return image.get_base_dir()
	var exe_dir := OS.get_executable_path().get_base_dir()
	if exe_dir.ends_with(".app/Contents/MacOS"):
		return _untranslocated(exe_dir.path_join("../..").simplify_path()).get_base_dir()
	return exe_dir


## Where macOS keeps `bundle` when it runs a downloaded app from a hidden copy
## (App Translocation); `bundle` itself when that can't be asked.
static func _untranslocated(bundle: String) -> String:
	if not can_untranslocate():
		return bundle
	var real := str(ClassDB.class_call_static("AppLocation", "original_path", bundle))
	return real if real != "" else bundle


## False on macOS when the game can't see past App Translocation, so app_dir
## may be a hidden copy's folder.
static func can_untranslocate() -> bool:
	return ClassDB.class_exists("AppLocation") and ClassDB.class_call_static("AppLocation", "can_resolve")


## The player's folder `name` beside the game; in a debug build, when that is
## missing, the project root's.
static func content_dir(name: String) -> String:
	var beside := app_dir().path_join(name)
	if not Debug.ENABLED or DirAccess.dir_exists_absolute(beside):
		return beside
	return project_root().path_join(name)


## The source tree's root, for debug builds: two folders above build/<platform>/,
## or res://.. in the editor.
static func project_root() -> String:
	var root := "res://.." if OS.has_feature("editor") else app_dir().path_join("../..")
	return ProjectSettings.globalize_path(root).simplify_path()


## The folder of the original's files from --data-dir, else STUNTS_DIR,
## else stunts/ beside the game.
static func data_dir(flags: Dictionary) -> String:
	var dir := str(flags.get("data-dir", ""))
	if dir.is_empty():
		dir = OS.get_environment("STUNTS_DIR")
	return content_dir("stunts") if dir.is_empty() else dir


## Every flag as given, true without a value; PATH_FLAGS' values absolute.
static func read() -> Dictionary:
	var flags := {}
	for arg in OS.get_cmdline_user_args():
		if not arg.begins_with("--"):
			continue
		var parts := arg.substr(2).split("=", true, 1)
		var value: Variant = parts[1] if parts.size() > 1 else true
		flags[parts[0]] = from_start_dir(value) if value is String and value != "" and parts[0] in PATH_FLAGS else value
	return flags


## The flags a recording may set; output, path and plugin flags never come
## from a file.
const REPLAY_FLAGS := ["track", "car", "paint", "transmission", "opponent", "opp-car", "opp-paint",
		"opp-transmission", "human-opponent", "place", "camera", "dash", "no-intro", "cloud-random"]


## With `--replay=FILE` the recording loads into `recorder`, and its session's
## flags fill in those not given now.
static func parse(recorder: DriveRecorder) -> Dictionary:
	var flags := read()
	if not Debug.ENABLED:
		for name: String in Debug.DEBUG_FLAGS:
			flags.erase(name)
	if Debug.ENABLED and flags.has("replay"):
		recorder.load_replay(flags["replay"])
		merge_replay(flags, recorder.replay_flags)
	return flags


## Fills `flags` with the recording's flags in REPLAY_FLAGS that are not set.
static func merge_replay(flags: Dictionary, from_file: Dictionary) -> void:
	for name in from_file:
		if flags.has(name) or name in ["record", "replay"]:
			continue
		if name not in REPLAY_FLAGS:
			push_warning("The recording's flag --%s is ignored." % str(name).left(40))
			continue
		var value: Variant = from_file[name]
		if value is String and value != "" and name in PATH_FLAGS:
			value = from_start_dir(value)
		flags[name] = value
