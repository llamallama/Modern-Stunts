class_name StuntsFolder
extends RefCounted
## The folder of the original's files, which must be Broderbund Stunts 1.1;
## a player without one beside the game picks it in the system's folder picker.

## SHA-256 of Broderbund Stunts 1.1's GAME.PRE. Every other release has a
## different GAME.PRE, so this hash identifies 1.1.
const GAME_PRE_SHA256 := "1607dd74537cb16f723b9e15b840f4f3d6b8dabe268e11030d0007652d350fb7"
const NEEDS := "Modern Stunts needs the files from Broderbund Stunts 1.1."

signal _picked(dir: String)


## Why `dir` can't be used, for the player; "" when it holds Stunts 1.1.
static func problem(dir: String) -> String:
	if dir.is_empty() or dir == "true" or not FileAccess.file_exists(dir.path_join("GAME1.P3S")):
		return "%s This folder doesn't hold them: %s" % [NEEDS, dir]
	if FileAccess.get_sha256(dir.path_join("GAME.PRE")) != GAME_PRE_SHA256:
		return "%s This folder holds another version of Stunts: %s" % [NEEDS, dir]
	return ""


## False on the handheld, and where the system has no folder picker.
static func can_pick() -> bool:
	return not OS.has_feature("portmaster") and DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE)


## The folder the player picks, starting in the game's own; "" on cancel.
func pick() -> String:
	DisplayServer.file_dialog_show("Choose the Broderbund Stunts 1.1 folder", LaunchFlags.app_dir(), "", false,
			DisplayServer.FILE_DIALOG_MODE_OPEN_DIR, PackedStringArray(), _on_picked)
	return await _picked


# deferred: Godot's docs don't promise the call comes after file_dialog_show
func _on_picked(status: bool, paths: PackedStringArray, _filter: int) -> void:
	_picked.emit.call_deferred(paths[0] if status and not paths.is_empty() else "")
