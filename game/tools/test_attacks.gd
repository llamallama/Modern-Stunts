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

	_sound_cases()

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
	var g := "manifest"
	var marker := _root.path_join("ran.txt")
	var script := _root.path_join("x.gd")
	var f := FileAccess.open(script, FileAccess.WRITE)
	f.store_string("extends RefCounted\nstatic func _static_init() -> void:\n\tFileAccess.open(\"%s\", FileAccess.WRITE).store_string(\"x\")\n" % marker)
	f.close()
	var cfgs := {
		"a script object": "[plugin]\nid=\"a\"\nname=Object(RefCounted,\"script\":Resource(\"%s\"))\n" % script,
		"a Resource": "[plugin]\nid=\"a\"\nname=Resource(\"%s\")\n" % script,
		"100000 nested [": "[plugin]\nid=\"a\"\nlayers=" + "[".repeat(100000),
		"100000 nested {": "[plugin]\nid=\"a\"\nlayers=" + "{\"a\":".repeat(100000),
		"an unclosed string": "[plugin]\nid=\"a\nentry=\"m.gd\"\n",
		"a key before a section": "id=\"a\"\n[plugin]\n",
	}
	for what: String in cfgs:
		var dir := _root.path_join("cfg_" + str(what.hash()))
		DirAccess.make_dir_recursive_absolute(dir)
		var w := FileAccess.open(dir.path_join("plugin.cfg"), FileAccess.WRITE)
		w.store_string(cfgs[what])
		w.close()
		var info := PluginInfo.read(dir.path_join("plugin.cfg"), dir)
		_check(g, "plugin.cfg with " + what, info.id == "" or what == "a Resource" and info.name == "a")
	_check(g, "plugin.cfg objects never run", not FileAccess.file_exists(marker))
	var big := _root.path_join("cfg_big")
	DirAccess.make_dir_recursive_absolute(big)
	var wb := FileAccess.open(big.path_join("plugin.cfg"), FileAccess.WRITE)
	wb.store_string("[plugin]\nid=\"a\"\ndescription=\"" + "x".repeat(2000000) + "\"\n")
	wb.close()
	_check(g, "a 2 MB plugin.cfg", PluginInfo.read(big.path_join("plugin.cfg"), big).problem != "")
	var ok := PluginInfo.read("res://plugins/boost/plugin.cfg", "")
	_check(g, "the shipped plugin.cfg still reads", ok.id == "boost" and ok.problem == "" and not ok.options.is_empty())
	var entries := {
		"a file outside plugins/": ["menu/zz_core.txt", "plugins/boost/zz_new.txt"],
		"an empty path part": ["plugins//boost/zz_new.txt"],
		"a dot part": ["plugins/x/./a.txt"],
		"a .. part": ["plugins/x/../../a.txt"],
		"a backslash": ["plugins/x\\y/plugin.cfg"],
		"a folder name of dots": ["plugins/../plugin.cfg"],
		"a file directly in plugins/": ["plugins/plugin.cfg"],
	}
	for what: String in entries:
		_check(g, "an archive with " + what, PluginHost.archive_problem(PackedStringArray(entries[what])) != "")
	_check(g, "a clean archive", PluginHost.archive_problem(PackedStringArray(["plugins/", "plugins/x/", "plugins/x/plugin.cfg", "plugins/x/a/b.gd"])) == "")
	_check(g, "a folder differing in case", PluginHost.folder_taken("BOOST", {"boost": "the game"}) != "")
	_check(g, "a new folder", PluginHost.folder_taken("zzz", {"boost": "the game"}) == "")


## Game files and sidecars that cost too much memory or time.
func _reader_cases() -> void:
	var empty := _empty_seq_file(300000)
	var t := Time.get_ticks_msec()
	Pack.unpack(empty)
	_check("readers", "Pack: 100000 empty sequences, over 1 s", Time.get_ticks_msec() - t <= 1000)
	t = Time.get_ticks_msec()
	PackLayout.unpack_with_tail(empty, 0)
	_check("readers", "PackLayout: 100000 empty sequences, over 1 s", Time.get_ticks_msec() - t <= 1000)
	var over := _empty_seq_file(Pack.MAX_SIZE + 256)  # a pass over MAX_SIZE
	t = Time.get_ticks_msec()
	_check("readers", "Pack: a sequence pass over MAX_SIZE", Pack.unpack(over).is_empty())
	_check("readers", "Pack: that pass took over 1 s", Time.get_ticks_msec() - t <= 1000)
	_check("readers", "ResFile: 2000 chunks at one offset", ResFile.from_bytes(_shared_offsets()) == null)
	var many := PackedByteArray()
	many.resize(100)
	many.encode_u32(0, 100)
	many.encode_u16(4, 65535)
	_check("readers", "ResFile: 65535 chunks in 100 bytes", ResFile.from_bytes(many) == null)
	var big := _root.path_join("big.TRX")
	_write(big, "[s]\nk=\"" + "a".repeat(0x800001) + "\"\n")
	_check("readers", "SidecarText: a valid file over 8 MB", SidecarText.load_file(big) == null)
	var wide := _root.path_join("wide.TRX")
	_write(wide, "[s]\n" + "".join(PackedStringArray(range(150000).map(func(i: int) -> String: return "k%d={}\n" % i))))
	_check("readers", "SidecarText: 150000 empty entries", SidecarText.load_file(wide) == null)


func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


## A 1-pass RLE file of `size` bytes of empty sequences (esc esc 01).
func _empty_seq_file(size: int) -> PackedByteArray:
	var body := PackedByteArray()
	for _i in size / 3:
		body.append_array(PackedByteArray([0xBB, 0xBB, 1]))
	var raw := PackedByteArray([1, 0xFF, 0xFF, 0x09])
	raw.append_array(PackedByteArray([body.size() & 0xFF, (body.size() >> 8) & 0xFF, body.size() >> 16, 0, 2, 0xAA, 0xBB]))
	raw.append_array(body)
	return raw


## An archive of 2000 distinct ids that all start at offset 0 of 200 KB.
func _shared_offsets() -> PackedByteArray:
	var count := 2000
	var raw := PackedByteArray()
	raw.resize(6 + count * 8 + 200000)
	raw.encode_u32(0, raw.size())
	raw.encode_u16(4, count)
	for i in count:
		raw.encode_u32(6 + i * 4, 0x30303030 + (i % 10) + ((i / 10) % 10 << 8) + ((i / 100) % 10 << 16) + ((i / 1000) << 24))
	return raw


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
	TrackEditor._restore_file(link.call("C.TRK"), "new".to_ascii_buffer())
	_check("links", "editor restore through a link", kept.call())
	var real := dir.path_join("real")
	DirAccess.make_dir_recursive_absolute(real)
	var folder := dir.path_join("dirlink")
	OS.execute("ln", ["-s", real, folder])
	var ok_hig := folder.path_join("OK.HIG")
	_check("links", "high score in a linked folder", HighScores.new().write_empty(ok_hig) and FileAccess.file_exists(real.path_join("OK.HIG")))
	var ok_rpl := folder.path_join("OK.RPL")
	_check("links", "replay in a linked folder", ReplayFile.write_file(ok_rpl, {}, Track.new(), PackedByteArray(), 20, 0) == 0 and FileAccess.file_exists(real.path_join("OK.RPL")))
	var ok_trk := folder.path_join("OK.TRK")
	_put(ok_trk, "old")
	TrackEditor._restore_file(ok_trk, "new".to_ascii_buffer())
	_check("links", "editor save in a linked folder", FileAccess.get_file_as_string(real.path_join("OK.TRK")) == "new" and not SafeWrite.is_link(ok_trk))
	_check("links", "a plain file is not a link", not SafeWrite.is_link(real.path_join("X.HIG")))


func _put(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


## Sound files too big for the sound memory, and a driver stuck in a loop.
func _sound_cases() -> void:
	var g := "sound"
	var dir := _root.path_join("sound")
	DirAccess.make_dir_recursive_absolute(dir)
	for name in ["BIG.KMS", "BIG.VCE", "SMALL.KMS"]:
		var f := FileAccess.open(dir.path_join(name), FileAccess.WRITE)
		f.seek(0 if name == "SMALL.KMS" else BtoVm.SOUND_MEMORY * 4)
		f.store_8(1)
		f.close()
	var sound := Sound.new(dir)  # no AD15.DRV here: it stays idle
	_check(g, "a sparse song over the sound memory", sound._read_file("BIG.KMS", false).is_empty())
	_check(g, "a sparse voice file over the sound memory", sound._read_file("BIG.VCE", false).is_empty())
	_check(g, "a small song still read", sound._read_file("SMALL.KMS", false).size() == 1)
	var data := OS.get_environment("STUNTS_DIR")
	var kinds: Array[String] = [Sound.GD]
	if ClassDB.class_exists("NativeSound"):
		kinds.append(Sound.NATIVE)
	for kind in kinds:
		var live := Sound.new(data, kind)
		if live._m == null or not live.ok:
			_check(g, "%s sound starts" % kind, false)
			continue
		live._m.set_max_steps(300)
		live._call("audio_load_driver", [live._sym("audiodriverstring"), 0, 0])
		_check(g, "%s driver at the step cap is stopped" % kind, live._m.stopped())
