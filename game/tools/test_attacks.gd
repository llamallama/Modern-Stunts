extends HeadlessTool
## Hostile plugins, archives, game files and sidecars, built in a temporary
## folder: each must be refused with a message, without an error or a crash.

var _bad := 0
var _cases := 0
## Every case writes only here; removed at the end.
var _root := ""


func _init() -> void:
	var temp := DirAccess.create_temp("stunts_attacks")
	_root = temp.get_current_dir()
	_manifest_cases()

	_reader_cases()

	_link_cases()

	print("%d cases, %d not refused" % [_cases, _bad])
	finish(1 if _bad > 0 else 0)


## `refused` is true when the game turned the case down as it should.
func _check(group: String, what: String, refused: bool) -> void:
	_cases += 1
	if not refused:
		_bad += 1
		print("FAIL %s: %s was not refused" % [group, what])


## Plugin manifests and archives.
func _manifest_cases() -> void:
	pass


## Game files and sidecars that cost too much memory or time.
func _reader_cases() -> void:
	pass


## Symbolic links where the game writes or removes a file.
func _link_cases() -> void:
	pass
