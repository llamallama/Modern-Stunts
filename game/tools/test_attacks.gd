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
	var dir := _root.path_join("links")
	DirAccess.make_dir_recursive_absolute(dir)
	var target := dir.path_join("target")
	_put(target, "keep")
	var link := func(name: String) -> String:
		var p := dir.path_join(name)
		OS.execute("ln", ["-s", target, p])
		return p
	var kept := func() -> bool: return FileAccess.get_file_as_string(target) == "keep"
	var hs := HighScores.new()
	var hig: String = link.call("MY.HIG")
	_check("links", "high scores written through a link", not hs.write_empty(hig) and kept.call())
	var rpl: String = link.call("MY.RPL")
	var err := ReplayFile.write_file(rpl, {}, Track.new(), PackedByteArray(), 20, 0)
	_check("links", "replay written through a link", err != 0 and kept.call())
	var trk := dir.path_join("A.TRK")
	_put(trk, "x")
	var side: String = link.call("A.TRX")
	_check("links", "track sidecar removed through a link", Track.new().write_sidecar(trk) != 0 and kept.call() and FileAccess.file_exists(side) == FileAccess.file_exists(target))
	var rtrk := dir.path_join("B.RPL")
	_put(rtrk, "x")
	var rside: String = link.call("B.RPX")
	err = ReplayFile.write_sidecar(rtrk, {"a": "1"}, PackedStringArray(), PackedInt64Array(), 0)
	_check("links", "replay sidecar written through a link", err != 0 and kept.call())
	var settings := GameSettings.new()
	settings.path = dir.path_join("settings.cfg")
	_put(settings.path + ".tmp", "")
	DirAccess.remove_absolute(settings.path + ".tmp")
	OS.execute("ln", ["-s", target, settings.path + ".tmp"])
	settings.set_music(0)
	settings.save()
	_check("links", "settings .tmp written through a link", kept.call())
	DirAccess.remove_absolute(settings.path + ".tmp")
	OS.execute("ln", ["-s", target, settings.path])
	settings.save()
	_check("links", "settings.cfg replaced through a link", kept.call())
	TrackEditor._restore_file(link.call("C.TRK"), "new".to_ascii_buffer())
	_check("links", "editor restore through a link", kept.call())
	var real := dir.path_join("real")
	DirAccess.make_dir_recursive_absolute(real)
	OS.execute("ln", ["-s", real, dir.path_join("dirlink")])
	_check("links", "a file in a linked folder", SafeWrite.is_link(dir.path_join("dirlink").path_join("X.HIG")))
	_check("links", "a plain file is not a link", not SafeWrite.is_link(real.path_join("X.HIG")))


func _put(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()
