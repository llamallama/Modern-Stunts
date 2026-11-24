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
	_flag_cases()

	_sound2_cases()

	_sound3_cases()
	_refusal_cases()

	_settings_cases()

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


## Flags taken from a recording, and the archives' directories.
func _flag_cases() -> void:
	var g := "flags"
	var rec := _root.path_join("flags.txt")
	var f := FileAccess.open(rec, FileAccess.WRITE)
	f.store_string("flag sequence=%s/seq\nflag out=%s/out\nflag cams=1,2,3,4,5\nflag drive-shots=1,2\nflag gallery=%s/gal\nflag plugins-dir=%s/p\nflag settings=%s/s.cfg\nflag car=COUN\nflag opponent=2\nend 0\n" % [_root, _root, _root, _root, _root])
	f.close()
	var recorder := DriveRecorder.new()
	recorder.load_replay(rec)
	var flags := {}
	LaunchFlags.merge_replay(flags, recorder.replay_flags)
	for name: String in ["sequence", "out", "cams", "drive-shots", "gallery", "plugins-dir", "settings"]:
		_check(g, "a recording setting --" + name, not flags.has(name))
	_check(g, "a recording's car and opponent still apply", flags.get("car") == "COUN" and flags.get("opponent") == "2")
	var given := {"out": "x"}
	LaunchFlags.merge_replay(given, {"out": "y", "car": "A"})
	_check(g, "the command line's own --out", given["out"] == "x" and given["car"] == "A")

	# a real format 4 .pck, as Godot 4.7 writes it
	var src := _root.path_join("pck_src.txt")
	var w := FileAccess.open(src, FileAccess.WRITE)
	w.store_string("[plugin]\nid=\"pcktest\"\n")
	w.close()
	var pck := _root.path_join("v4.pck")
	var packer := PCKPacker.new()
	packer.pck_start(pck)
	packer.add_file("res://plugins/pcktest/plugin.cfg", src)
	packer.flush()
	var listing: Variant = PluginHost.archive_files(pck)
	_check(g, "a format 4 .pck lists", listing != null and (listing as PackedStringArray).size() == 1)
	_check(g, "a format 4 .pck's listing is clean", listing != null and PluginHost.archive_problem(listing) == "")
	_check(g, "a format 4 .pck mounts", ProjectSettings.load_resource_pack(pck, false) and FileAccess.file_exists("res://plugins/pcktest/plugin.cfg"))
	var raw := FileAccess.get_file_as_bytes(pck)
	raw.encode_u32(4, 99)
	var odd := _root.path_join("v99.pck")
	var wo := FileAccess.open(odd, FileAccess.WRITE)
	wo.store_buffer(raw)
	wo.close()
	_check(g, "a .pck of format 99", PluginHost.archive_files(odd) == null)
	raw.encode_u32(4, 4)
	raw.encode_u32(20, 1)
	var enc := _root.path_join("enc.pck")
	var we := FileAccess.open(enc, FileAccess.WRITE)
	we.store_buffer(raw)
	we.close()
	_check(g, "a format 4 .pck with an encrypted directory", PluginHost.archive_files(enc) == null)

	var zip := _root.path_join("case.zip")
	var packer_zip := ZIPPacker.new()
	packer_zip.open(zip)
	for name: String in ["plugins/new/plugin.cfg", "plugins/NEW/plugin.cfg"]:
		packer_zip.start_file(name)
		packer_zip.write_file("x".to_utf8_buffer())
		packer_zip.close_file()
	packer_zip.close()
	var zl: Variant = PluginHost.archive_files(zip)
	_check(g, "a .zip with plugins/new/ and plugins/NEW/", zl != null and PluginHost.archive_problem(zl) != "")
	_check(g, "folders differing in case, as a listing", PluginHost.archive_problem(PackedStringArray(["plugins/new/", "plugins/NEW/"])) != "")


## Songs and voices that make the driver read or write outside its memory: it
## stops with a warning, no engine error.
func _sound2_cases() -> void:
	var g := "sound2"
	var data := OS.get_environment("STUNTS_DIR")
	var dir := _root.path_join("sound2")
	DirAccess.make_dir_recursive_absolute(dir)
	for name in ["AD15.DRV", "ADSKIDMS.VCE", "SKIDSLCT.KMS", "SKIDTITL.KMS"]:
		var bytes := FileAccess.get_file_as_bytes(data.path_join(name))
		var f := FileAccess.open(dir.path_join(name), FileAccess.WRITE)
		f.store_buffer(bytes)
		f.close()
	var kinds: Array[String] = [Sound.GD]
	if ClassDB.class_exists("NativeSound"):
		kinds.append(Sound.NATIVE)
	for kind in kinds:
		var stopped := 0
		for hostile in HOSTILE_SOUND:
			var file: String = hostile[0]
			var path := dir.path_join(file)
			var good := FileAccess.get_file_as_bytes(data.path_join(file))
			var bad := good.duplicate()
			for i in range(int(hostile[1]), bad.size()):
				bad[i] = int(hostile[2])
			var w := FileAccess.open(path, FileAccess.WRITE)
			w.store_buffer(bad)
			w.close()
			var sound := Sound.new(dir, kind)
			var errors := errors_logged()
			if sound.ok:
				sound.play_song("skidslct" if file.ends_with(".VCE") else file.get_basename(), "ADSKIDMS.VCE", "SLCT")
				for tick in 20:
					sound.render(500)
				if sound._m.stopped():
					stopped += 1
			print("%s %s from %d with %d: stopped %s" % [kind, file, hostile[1], hostile[2], sound.ok and sound._m.stopped()])
			_check(g, "%s %s filled from %d with %d, no engine error" % [kind, file, hostile[1], hostile[2]], errors_logged() == errors)
			var r := FileAccess.open(path, FileAccess.WRITE)
			r.store_buffer(good)
			r.close()
		_check(g, "%s some hostile file stopped the driver" % kind, stopped > 0)
	var fine := Sound.new(dir, Sound.NATIVE if ClassDB.class_exists("NativeSound") else Sound.GD)
	_check(g, "the original files still play", fine.ok and not fine._m.stopped())


## Engine files the sound code cannot use, and a song that never ends: the
## driver stops with a warning in both machines, within its step cap.
func _sound3_cases() -> void:
	var g := "sound3"
	var data := OS.get_environment("STUNTS_DIR")
	var dir := _root.path_join("sound3")
	DirAccess.make_dir_recursive_absolute(dir)
	var names := ["AD15.DRV", "ADENG1.VCE", "GEENG.SFX", "ADSKIDMS.VCE", "SKIDVICT.KMS"]
	for name in names:
		_put_bytes(dir.path_join(name), FileAccess.get_file_as_bytes(data.path_join(name)))
	var kinds: Array[String] = [Sound.GD]
	if ClassDB.class_exists("NativeSound"):
		kinds.append(Sound.NATIVE)
	for kind in kinds:
		for variant in ["empty ADENG1.VCE", "twelve zeros as ADENG1.VCE", "no ADENG1.VCE", "no GEENG.SFX", "empty GEENG.SFX"]:
			var file := "ADENG1.VCE" if variant.ends_with("VCE") else "GEENG.SFX"
			var good := FileAccess.get_file_as_bytes(data.path_join(file))
			if variant.begins_with("no "):
				DirAccess.remove_absolute(dir.path_join(file))
			else:
				_put_bytes(dir.path_join(file), PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]) if "zeros" in variant else PackedByteArray())
			var errors := errors_logged()
			var sound := Sound.new(dir, kind)
			if sound.ok:
				_start_engine(sound)
			_check(g, "%s %s, no engine error" % [kind, variant], sound.ok and errors_logged() == errors)
			_put_bytes(dir.path_join(file), good)
		var whole := FileAccess.get_file_as_bytes(data.path_join("SKIDVICT.KMS"))
		_put_bytes(dir.path_join("SKIDVICT.KMS"), whole.slice(0, 2344))
		var errors := errors_logged()
		var started := Time.get_ticks_msec()
		var cut := Sound.new(dir, kind)
		cut.play_song("skidvict", "skidms", "VICT")
		for tick in 20:
			cut.render(500)
		var took := Time.get_ticks_msec() - started
		_check(g, "%s a cut song stops the driver" % kind, cut.ok and cut._m.stopped() and errors_logged() == errors)
		_check(g, "%s a cut song stops it within 10 s (%d ms)" % [kind, took], took < 10000)
		_put_bytes(dir.path_join("SKIDVICT.KMS"), whole)
		var fine := Sound.new(dir, kind)
		fine.play_song("skidvict", "skidms", "VICT")
		_start_engine(fine)
		for tick in 10:
			fine.render(500)
		_check(g, "%s the original song and engine files still play" % kind, fine.ok and not fine._m.stopped())


## begin_race's engine setup, without a race.
func _start_engine(sound: Sound) -> void:
	sound._call("load_voice_file", [sound._sym("aEng1")])
	var voice := [sound._m.reg(0), sound._m.reg(2)]
	sound._call("load_sfx_file", [sound._sym("aEng")])
	var sfx := [sound._m.reg(0), sound._m.reg(2)]
	sound._call("audio_add_driver_timer", [])
	sound._call("audio_init_engine", [0x21, sound._sym("unk_3E7FC"), 0, voice[0], voice[1], sfx[0], sfx[1]])


func _put_bytes(path: String, bytes: PackedByteArray) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()


## [file, first byte overwritten, value] of the hostile sound files.
const HOSTILE_SOUND := [
	["SKIDSLCT.KMS", 16, 255], ["SKIDSLCT.KMS", 16, 127], ["SKIDSLCT.KMS", 100, 255],
	["SKIDTITL.KMS", 16, 255], ["SKIDTITL.KMS", 100, 128], ["ADSKIDMS.VCE", 8, 255],
	["ADSKIDMS.VCE", 100, 255], ["SKIDSLCT.KMS", 0, 255], ["ADSKIDMS.VCE", 0, 255],
]


## settings.cfg and --settings=PATH files: Objects never built (that key is
## dropped), wrong types and out of range values fall back to the defaults.
func _settings_cases() -> void:
	var g := "settings"
	var marker := _root.path_join("settings_ran.txt")
	var script := _root.path_join("settings_x.gd")
	var f := FileAccess.open(script, FileAccess.WRITE)
	f.store_string("extends RefCounted\nstatic func _static_init() -> void:\n\tFileAccess.open(\"%s\", FileAccess.WRITE).store_string(\"x\")\n" % marker)
	f.close()
	var hostile := {
		"a Resource": "[sound]\nmusic=Resource(\"%s\")\n" % script,
		"a Node": "[sound]\nmusic=Object(Node,\"name\":\"x\")\n",
		"an Object in a plugin option": "[plugin.a]\nk=[Object(RefCounted,\"script\":Resource(\"%s\"))]\n" % script,
		"a Resource as a dictionary key": "[plugin.a]\nk={Resource(\"%s\"): 1}\n" % script,
		"an Object in a typed Array": "[plugin.a]\nk=Array[Object]([Object(Node)])\n[sound]\nmusic=0\n",
		"an Object in a Vector form": "[plugin.a]\nk=PackedVector2Array(Object(Node))\n",
		"a Callable": "[plugin.a]\nk=Callable(Object(Node), \"free\")\n",
		"a SubResource": "[plugin.a]\nk=SubResource(\"x\")\n",
		"an ExtResource": "[plugin.a]\nk=ExtResource(\"x\")\n",
		"100000 nested [": "[plugin.a]\nk=" + "[".repeat(100000),
		"100000 nested (": "[plugin.a]\nk=Array(" + "[".repeat(100000),
		"an unclosed string": "[sound]\ncard=\"ad\n",
	}
	for what: String in hostile:
		var path := _root.path_join("hostile_%d.cfg" % str(what).hash())
		var w := FileAccess.open(path, FileAccess.WRITE)
		w.store_string(hostile[what])
		w.close()
		var s := GameSettings.new()
		s.path = path
		s.load_file()
		var kept_music := 0 if what == "an Object in a typed Array" else 1
		_check(g, "settings.cfg with " + what, not FileAccess.file_exists(marker) and not FileAccess.file_exists(path + ".bad") and s.music() == kept_music and s.sound_card() == "ad" and not s.has_value("plugin.a", "k"))

	var wrong := _root.path_join("wrong.cfg")
	var w2 := FileAccess.open(wrong, FileAccess.WRITE)
	w2.store_string("[sound]\nmusic=[1]\ncard={\"a\": 1}\n[window]\nmode=[1]\nsize=Vector2i(-5, 99999999)\n[input]\nrace_accelerate=5\nrace_brake=[1, \"x\"]\n[controllers]\nbindings=5\nrumble=[1]\nlights=\"x\"\nrumble_off=7\n[plugins]\na=[1]\n[plugin.a]\nk=Vector2i(1, 2)\n")
	w2.close()
	var ws := GameSettings.new()
	ws.path = wrong
	ws.load_file()
	_check(g, "wrong types load without a script error", FileAccess.file_exists(wrong) and not FileAccess.file_exists(wrong + ".bad"))
	_check(g, "a wrong window size", ws.window_size() == Vector2i.ZERO and ws.window_mode() == "maximized")
	_check(g, "wrong input bindings", ws.input_bindings("race_accelerate") == null and ws.input_bindings("race_brake") == PackedStringArray(["x"]))
	_check(g, "wrong controller values", ws.controller_flag("rumble", true) and ws.controller_flag("lights", true) and ws.controller_bindings().is_empty())
	_check(g, "a wrong plugin switch", ws.plugin_enabled("a", true))
	var bound := GameSettings.new()
	bound.path = ""
	bound.set_controller_value("bindings", {"race_accelerate": 5, 3: ["a"], "race_brake": ["b", 1]})
	var kept := bound.controller_bindings()
	_check(g, "wrong saved pad bindings", kept.size() == 1 and kept["race_brake"] == ["b"])
	var router := InputRouter.new(bound)
	var ctl := Controllers.new(null, router, bound)
	ctl.user_bindings["race_accelerate"] = 5
	_check(g, "Array() of a wrong binding", ctl.bindings_of("race_accelerate", {}) is Array)
	ctl.quit()
	router.free()
	var flagged := GameSettings.new()
	flagged.path = ""
	flagged.set_controller_value("rumble", [1])
	flagged.set_controller_value("lights", "x")
	var router2 := InputRouter.new(flagged)
	var ctl2 := Controllers.new(null, router2, flagged)
	_check(g, "bool() of a wrong rumble value", ctl2.rumble_on and ctl2.lights_on)
	ctl2.quit()
	router2.free()

	var errors := errors_logged()
	for bytes in [PackedByteArray([0xFF, 0xFE, 0x41]), PackedByteArray([0xC0, 0x80]), PackedByteArray([0xED, 0xA0, 0x80])]:
		var bp := _root.path_join("utf8.cfg")
		var bw := FileAccess.open(bp, FileAccess.WRITE)
		bw.store_buffer("[plugin.a]\nk=\"".to_utf8_buffer() + bytes + "\"\n".to_utf8_buffer())
		bw.close()
		var bs := GameSettings.new()
		bs.path = bp
		bs.load_file()
		_check(g, "settings.cfg of invalid UTF-8 %s is set aside" % bytes.hex_encode(), FileAccess.file_exists(bp + ".bad") and bs.music() == 1)
		_check(g, "no engine error from invalid UTF-8", errors_logged() == errors)
		DirAccess.remove_absolute(bp + ".bad")

	# every built-in type a plugin can save keeps its value and type
	var all := {
		"v2": Vector2(1.5, -2), "v2i": Vector2i(3, 4), "v3": Vector3(1, 2.5, 3), "v3i": Vector3i(1, 2, 3),
		"v4": Vector4(1, 2, 3, 4), "v4i": Vector4i(1, 2, 3, 4), "r2": Rect2(1, 2, 3, 4), "r2i": Rect2i(1, 2, 3, 4),
		"t2": Transform2D(Vector2(1, 2), Vector2(3, 4), Vector2(5, 6)), "t3": Transform3D(Basis.IDENTITY, Vector3(1, 2, 3)),
		"pl": Plane(1, 0, 0, 2), "q": Quaternion(0, 0, 0, 1), "aabb": AABB(Vector3(1, 2, 3), Vector3(4, 5, 6)),
		"b": Basis.IDENTITY, "pr": Projection.IDENTITY, "col": Color(0.25, 0.5, 0.75, 1), "sn": &"name", "np": NodePath("a/b:c"),
		"pba": PackedByteArray([1, 2, 255]), "pi32": PackedInt32Array([1, -2]), "pi64": PackedInt64Array([1, 1 << 40]),
		"pf32": PackedFloat32Array([0.5, 2]), "pf64": PackedFloat64Array([0.1, 2]), "psa": PackedStringArray(["a", "b \"c\""]),
		"pv2": PackedVector2Array([Vector2(1, 2)]), "pv3": PackedVector3Array([Vector3(1, 2, 3)]),
		"pv4": PackedVector4Array([Vector4(1, 2, 3, 4)]), "pc": PackedColorArray([Color(1, 0, 0, 1)]),
		"nest": [Vector2(1, 2), {"k": PackedInt32Array([1]), &"s": [NodePath("x")]}, [Color(0, 1, 0, 1)]],
		"dict": {Vector2i(1, 2): "a", "b": Vector3(1, 2, 3), 4: [1, 2]}, "ta": Array([1, 2], TYPE_INT, "", null),
		"nan": [INF, -INF], "empty": [], "ed": {}, "bool": true, "int": 5, "flt": 0.125, "str": "x\ny",
	}
	var everything := _root.path_join("everything.cfg")
	var es := GameSettings.new()
	es.path = everything
	es.set_music(0)
	for key: String in all:
		es.set_plugin_option("a", key, all[key])
	var eb := GameSettings.new()
	eb.path = everything
	eb.load_file()
	var same := true
	for key: String in all:
		var got: Variant = eb.plugin_option("a", key, "missing")
		if typeof(got) != typeof(all[key]) or got != all[key]:
			same = false
			print("settings round trip differs: %s %s" % [key, str(got)])
	_check(g, "every built-in type reads back equal", same and not FileAccess.file_exists(everything + ".bad") and eb.music() == 0)
	_check(g, "a StringName keeps its type", eb.plugin_option("a", "sn") is StringName)
	var mixed := _root.path_join("mixed.cfg")
	var mw := FileAccess.open(mixed, FileAccess.WRITE)
	mw.store_string("[sound]\nmusic=0\n[window]\nmode=\"fullscreen\"\n[plugin.a]\nbad=Object(Node)\nv=Vector3(1, 2, 3)\nbad2=Resource(\"%s\")\nok=5\n[plugins]\nb=false\n" % script)
	mw.close()
	var ms := GameSettings.new()
	ms.path = mixed
	ms.load_file()
	_check(g, "a bad value costs only its key", ms.music() == 0 and ms.window_mode() == "fullscreen" and not ms.plugin_enabled("b") and ms.plugin_option("a", "v") == Vector3(1, 2, 3) and ms.plugin_option("a", "ok") == 5 and not ms.has_value("plugin.a", "bad") and not ms.has_value("plugin.a", "bad2") and not FileAccess.file_exists(mixed + ".bad"))

	# what the game writes still reads back
	var good := _root.path_join("good.cfg")
	var gs := GameSettings.new()
	gs.path = good
	gs.set_music(0)
	gs.set_sound_card("mt")
	gs.set_window("windowed", Vector2i(800, 600))
	gs.set_input_bindings("race_brake", PackedStringArray(["Down", "S"]))
	gs.set_plugin_enabled("a", false)
	gs.set_plugin_option("a", "f", 0.25)
	gs.set_plugin_option("a", "s", "x \"y\"\nz")
	gs.set_plugin_option("a", "d", {"k": [1, 2], 3: INF})
	gs.set_plugin_option("a", "v", Vector2(1.5, 2))
	gs.set_plugin_option("a", "c", Color(1, 0, 0, 1))
	gs.set_controller_value("bindings", {"race_brake": ["A", "B"]})
	gs.set_controller_value("rumble", false)
	gs.set_controller_value("rumble_off", ["wall"])
	var back := GameSettings.new()
	back.path = good
	back.load_file()
	var ok := back.music() == 0 and back.sound_card() == "mt" and back.window_mode() == "windowed" and back.window_size() == Vector2i(800, 600)
	ok = ok and back.input_bindings("race_brake") == PackedStringArray(["Down", "S"]) and not back.plugin_enabled("a")
	ok = ok and back.plugin_option("a", "f") == 0.25 and back.plugin_option("a", "s") == "x \"y\"\nz" and back.plugin_option("a", "d") == {"k": [1, 2], 3: INF}
	ok = ok and back.plugin_option("a", "v") == Vector2(1.5, 2) and back.plugin_option("a", "c") == Color(1, 0, 0, 1)
	ok = ok and back.controller_bindings() == {"race_brake": ["A", "B"]} and not back.controller_flag("rumble", true) and back.controller_value("rumble_off") == ["wall"]
	_check(g, "a settings file the game wrote still reads back", ok and not FileAccess.file_exists(good + ".bad"))


## Refused files report with a warning, never an engine error, and a file
## over its format's size is refused before it is read into memory.
func _refusal_cases() -> void:
	var g := "refusals"
	var dir := _root.path_join("refusals")
	DirAccess.make_dir_recursive_absolute(dir)
	var errors := errors_logged()
	var short := _bytes_file(dir.path_join("SHORT.TRK"), 1801)
	_check(g, "a 1801-byte track", Track.load_file(short) == null)
	_check(g, "an empty track", Track.load_file(_bytes_file(dir.path_join("EMPTY.TRK"), 0)) == null)
	_check(g, "a missing track", Track.load_file(dir.path_join("NONE.TRK")) == null)
	_check(g, "an empty resource file", ResFile.load_file(_bytes_file(dir.path_join("EMPTY.RES"), 0)) == null)
	_check(g, "a missing resource file", ResFile.load_file(dir.path_join("NONE.RES")) == null)
	_check(g, "a short replay", ReplayFile.load_file(_bytes_file(dir.path_join("S.RPL"), 100)) == null)
	_check(g, "a missing replay", ReplayFile.load_file(dir.path_join("NONE.RPL")) == null)
	_bytes_file(dir.path_join("CARZZZZ.RES"), 0)
	_check(g, "a car whose file is empty", CarData.load_car(dir, "ZZZZ") == null)
	_check(g, "a car whose file is missing", CarData.load_car(dir, "YYYY") == null)
	_check(g, "no engine error from a refused file", errors_logged() == errors)
	var good := Track.new()
	good.items.resize(900)
	good.terrain.resize(900)
	var trk := dir.path_join("BADTEXT.TRK")
	var f := FileAccess.open(trk, FileAccess.WRITE)
	f.store_buffer(good.to_bytes())
	f.close()
	for bytes in [PackedByteArray([0xFF, 0xFE, 0x41]), PackedByteArray([0xC0, 0x80]),
			PackedByteArray([0xED, 0xA0, 0x80]), PackedByteArray([0xE2, 0x82]), PackedByteArray([0xF4, 0x90, 0x80, 0x80])]:
		var x := FileAccess.open(Track.sidecar_path(trk), FileAccess.WRITE)
		x.store_buffer("[trx]\nformat=2\n[extra]\nk=\"".to_utf8_buffer() + bytes + "\"\n".to_utf8_buffer())
		x.close()
		errors = errors_logged()
		var track := Track.load_file(trk)
		_check(g, "a .TRX of invalid UTF-8 %s is refused" % bytes.hex_encode(),
				track != null and not track.sidecar_problem.is_empty() and errors_logged() == errors)
	var ok := FileAccess.open(Track.sidecar_path(trk), FileAccess.WRITE)
	ok.store_string("[trx]\nformat=2\n[extra]\nname=\"caf\u00e9\"\n")
	ok.close()
	_check(g, "a valid UTF-8 .TRX still reads", SidecarText.load_file(Track.sidecar_path(trk)) != null)
	# a file far over its size is refused without being read into memory
	var big := dir.path_join("BIG")
	OS.execute("truncate", ["-s", "768M", big])
	var peak := OS.get_static_memory_peak_usage()
	var swept := [Track.load_file(big), ReplayFile.load_file(big), ResFile.load_file(big)]
	var hs := HighScores.new()
	swept.append(true if hs.load(big) else null)
	_check(g, "a huge file is refused by every reader", swept.all(func(r: Variant) -> bool: return r == null))
	_check(g, "a huge file is not read into memory", OS.get_static_memory_peak_usage() - peak < 64 * 1048576)
	DirAccess.remove_absolute(big)
	_check(g, "no engine error from a huge file", errors_logged() == errors)


func _bytes_file(path: String, size: int) -> String:
	var f := FileAccess.open(path, FileAccess.WRITE)
	var b := PackedByteArray()
	b.resize(size)
	f.store_buffer(b)
	f.close()
	return path
