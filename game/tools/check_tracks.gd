extends HeadlessTool
## Runs the original's track_setup on every file in tracks/validation/ and prints
## its verdict. A track that does not print "ok" would be refused by the game.

const ERRORS := ["ok", "no_sf", "int_err", "many_sf", "elem_mism", "wrong_way", "many_elem", "no_path", "many_path", "no_runway", "long_jump", "terr_mism", "elem_wat", "elem_stsl", "elem_ansl"]


func _init() -> void:
	var data_dir := OS.get_environment("STUNTS_DIR")
	var folder := ProjectSettings.globalize_path("res://../tracks/validation")
	var pre := ResFile.load_file(data_dir.path_join("GAME.PRE"))
	if pre == null:
		print("no GAME.PRE in STUNTS_DIR")
		finish(2)
		return
	var names := Array(DirAccess.get_files_at(folder))
	names.sort()
	var failed := 0
	var checked := 0
	for file in names:
		if not file.ends_with(".TRK"):
			continue
		checked += 1
		var track := Track.load_file(folder.path_join(file))
		var map := TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"])
		var code: int = map.setup_error
		print("%-13s %s (signs: %d)" % [file, ERRORS[code] if code >= 0 and code < ERRORS.size() else str(code), map.signs.size()])
		if code != 0:
			failed += 1
	print("%d failed" % failed)
	if checked == 0:
		print("no .TRK in tracks/validation")
		finish(2)
		return
	finish(1 if failed else 0)
