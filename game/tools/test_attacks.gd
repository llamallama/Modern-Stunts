extends HeadlessTool
## Hostile plugins, archives, game files and sidecars, built in a temporary
## folder: each must be refused with a message, without an error or a crash.

## The one hang limit, shared with the bad files test.
const LIMIT_MS: int = preload("res://tools/test_bad_files.gd").LIMIT_MS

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
	_zip_cases()
	_sprite_and_number_cases()
	_driver_memory_cases()
	_endless_song_cases()
	_twin_song_cases()
	_idle_fade_cases()
	await _stopped_clock_cases()
	_silenced_chip_cases()
	_refusal_cases()
	_sidecar_and_size_cases()
	_file_cap_cases()
	_name_cases()
	await _zip_data_cases()
	_settings_cases()
	_best_row_case()
	_native_layout_cases()
	await _menu_owner_cases()
	await _plugin_api_cases()

	print("%d cases, %d failed" % [_cases, _bad])
	finish(1 if _bad > 0 else 0)


## `passed` is true when the game handled the case as it should: it refused a
## hostile input, or read a good one.
func _check(group: String, what: String, passed: bool) -> void:
	_cases += 1
	if not passed:
		_bad += 1
		print("FAIL %s: %s" % [group, what])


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
	var over := _empty_seq_file(Pack.MAX_SIZE + 256)  # a pass over MAX_SIZE
	var limit := HostileFiles.plain_rle(Pack.MAX_SIZE)
	_check("readers", "Pack: a sequence pass over MAX_SIZE", Pack.unpack(over).is_empty())
	_check("readers", "Pack: that pass costs no more than one at MAX_SIZE", HostileFiles.steps_like(
			func() -> void: Pack.unpack_gd(over), func() -> void: Pack.unpack_gd(limit),
			func() -> int: return Pack.steps))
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
	for bad: Array in [[0xC0, 0x80], [0xE0, 0x80, 0x80], [0xED, 0xA0, 0x80], [0xF4, 0x90, 0x80, 0x80], [0xE2, 0x82]]:
		_check("readers", "UTF-8 %s" % [bad], not SidecarText.utf8_ok(PackedByteArray(bad)))
	var top := SidecarText.utf8_ok(PackedByteArray([0xF4, 0x8F, 0xBF, 0xBF]))
	_check("readers", "UTF-8 U+10FFFF is accepted", top)
	_check("readers", "_all_hex: a non-hex digit", not TextScan._all_hex("00G1"))
	_check("readers", "hex_code: a plain code point", TextScan.hex_code("00e9") == 0xE9)
	_check("readers", "_all_hex: another non-hex digit", not TextScan._all_hex("DC0G"))
	_check("readers", "low_surrogate_at: a low surrogate", TextScan.low_surrogate_at("\\uDC00", 0) == 0xDC00)


## The inputs that attacks and bad_files shared run in test_bad_files.gd only;
## this .HIG case is not one of them.
func _best_row_case() -> void:
	var base := _root.path_join("hig3")
	DirAccess.make_dir_recursive_absolute(base)
	_check("readers3", "HighScores: a new best time heads the written table", _best_row_reads_back(base))


## A new fastest entry is inserted and written; the file's first row reads back.
func _best_row_reads_back(dir: String) -> bool:
	var path := dir.path_join("BEST.HIG")
	var table := HighScores.new()
	table.write_empty(path)
	table.load(path)
	var entry := PackedByteArray()
	entry.resize(HighScores.ENTRY_SIZE)
	entry.encode_u8(0x00, "A".unicode_at(0))
	entry.encode_u8(0x11, "C".unicode_at(0))
	entry[0x29] = 1
	entry.encode_u8(0x2A, "O".unicode_at(0))
	entry.encode_u16(HighScores.TIME, 500)
	table.insert(500, entry)
	if table.highlight != 0 or not table.write():
		return false
	var read := HighScores.new()
	return read.load(path) and read.time_of(0) == 500 and read.columns(0) == PackedStringArray(["A", "C", "(O)", GameFont.format_time(500, HighScores.FPS, true)])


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
	_check("links", "track sidecar removed through a link", Track.new().write_sidecar(trk) == 0 and kept.call() and not SafeWrite.is_link(side))
	var rtrk := dir.path_join("B.RPL")
	_put(rtrk, "x")
	link.call("B.RPX")
	err = ReplayFile.write_sidecar(rtrk, {"a": "1"}, PackedStringArray(), PackedInt64Array(), 0)
	_check("links", "replay sidecar written through a link", err != 0 and kept.call())
	var vrpl := dir.path_join("V.RPL")
	_put(vrpl, "old")
	OS.execute("ln", ["-s", target, dir.path_join("V.RPX")])
	err = ReplayFile.write_file(vrpl, {}, Track.new(), PackedByteArray(), 20, 0)
	err += ReplayFile.write_sidecar(vrpl, {}, PackedStringArray(), PackedInt64Array(), 0)
	_check("links", "vanilla replay beside a linked .RPX", err == 0 and kept.call() and FileAccess.file_exists(vrpl) and not FileAccess.file_exists(dir.path_join("V.RPX")))
	var vtrk := dir.path_join("V.TRK")
	_put(vtrk, "x")
	OS.execute("ln", ["-s", target, dir.path_join("V.TRX")])
	_check("links", "vanilla track beside a linked .TRX", Track.new().write_sidecar(vtrk) == 0 and kept.call() and FileAccess.file_exists(vtrk) and not FileAccess.file_exists(dir.path_join("V.TRX")))
	var big := "yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy\n".repeat(200000)
	var t0 := Time.get_ticks_msec()
	var bounded := Menus.bounded_lines(big)
	_check("refusal", "a huge problem text is bounded", bounded.size() == Menus.PROBLEM_LINES and Time.get_ticks_msec() - t0 < LIMIT_MS)
	_check("refusal", "a short problem text is kept", Menus.bounded_lines("A: On\nB: Off") == PackedStringArray(["A: On", "B: Off"]))
	var many := PackedStringArray()
	for i in 100:
		many.append("piece%d" % i)
	var more := Menus.fit_room(Menus.bounded_lines("\n".join(many)), 5, 100)
	_check("refusal", "the more count covers every line", more.ends_with("and 96 more]"))
	_check("refusal", "a short list shows all lines", Menus.fit_room(PackedStringArray(["a", "b"]), 5) == "a]b]")
	var long_line := "L".repeat(9000)
	var mixed := [long_line]
	for i in 99:
		mixed.append("s%d" % i)
	var mixed_text := "\n".join(mixed)
	var mixed_out := Menus.fit_room(Menus.bounded_lines(mixed_text), 16, mixed_text.count("\n") + 1)
	_check("refusal", "one long line then 99 short shows main's 15 lines", mixed_out.count("]") == 16 and mixed_out.ends_with("and 85 more]") and mixed_out.begins_with("L".repeat(38) + "]s0]"))
	var tens := [long_line, long_line, long_line, long_line, long_line, long_line, long_line, long_line, long_line, long_line]
	var tens_text := "\n".join(tens)
	var tens_out := Menus.fit_room(Menus.bounded_lines(tens_text), 16, tens_text.count("\n") + 1)
	_check("refusal", "ten long lines all show", tens_out.count("]") == 10 and not tens_out.contains("more"))
	_check("refusal", "a trailing newline gives an empty last line", Menus.bounded_lines("a\n") == PackedStringArray(["a", ""]))
	_check("refusal", "an empty text is one empty line", Menus.bounded_lines("") == PackedStringArray([""]))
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
	var saved := _root.path_join("saved.txt")
	var writer := DriveRecorder.new()
	for step: Array in [[0, 0], [0, 0], [3, 0], [3, 5], [3, 5], [0, 5]]:
		writer.add_input(step[0], step[1])
	writer.add_event("c")
	writer.save({"record": saved})
	_check(g, "a recording keeps only the changes", FileAccess.get_file_as_string(saved) == "# stunts recording v1, 20 ticks per second\ni 0 0 0\ni 2 3 0\ni 3 3 5\ni 5 0 5\ne 0 c\nend 6\n")
	var wide := _root.path_join("wide.txt")
	var wf := FileAccess.open(wide, FileAccess.WRITE)
	wf.store_string("i 0 3 %d\ni 2 0 0\nend 4\n" % (1 << 40))
	wf.close()
	var wide_rec := DriveRecorder.new()
	wide_rec.load_replay(wide)
	_check(g, "a recording keeps a plugin bit past 32", wide_rec.replay_bits.size() == 4 and wide_rec.replay_bits[1] == 1 << 40 and wide_rec.replay_bits[2] == 0)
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


## A zip of stored entries, built here so each header can be bent.
func _zip_bytes(names: Array) -> PackedByteArray:
	var path := _root.path_join("base.zip")
	var packer := ZIPPacker.new()
	packer.open(path)
	for name: String in names:
		packer.start_file(name)
		packer.write_file("data".to_utf8_buffer())
		packer.close_file()
	packer.close()
	return FileAccess.get_file_as_bytes(path)


## Where central entry `which` starts in `zip`.
func _central_at(zip: PackedByteArray, which: int) -> int:
	var at := zip.decode_u32(zip.size() - 22 + 16)
	for i in which:
		at += 46 + zip.decode_u16(at + 28) + zip.decode_u16(at + 30) + zip.decode_u16(at + 32)
	return at


## True when the game's listing of `bytes` as a .zip refuses it.
func _zip_refused(bytes: PackedByteArray, label: String) -> bool:
	var path := _root.path_join(label + ".zip")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()
	return PluginHost.archive_files(path) == null


## Zips whose directory the engine mounts differently from ZIPReader.
func _zip_cases() -> void:
	var g := "zip"
	var good := _zip_bytes(["plugins/plug/plugin.cfg", "plugins/plug/a.txt"])
	_check(g, "a plain zip lists", not _zip_refused(good, "good"))
	var two := _zip_bytes(["plugins/plug/plugin.cfg", "v".repeat(48)])
	var second := _central_at(two, 2)  # [0] is the plugins/plug/ folder
	var gap := two.duplicate()
	for off in [28, 30, 32]:
		gap.encode_u16(second + off, 0xFFFF)
	var target := "sim/x.gd".to_utf8_buffer()
	for i in target.size():
		gap[second + 46 + i] = target[i]
	gap[second + 46 + target.size()] = 0
	_check(g, "an entry with 0xFFFF lengths ending in a NUL", _zip_refused(gap, "gap"))
	var plain := two.duplicate()
	plain.encode_u16(plain.size() - 22 + 10, 4)
	plain.encode_u16(plain.size() - 22 + 8, 4)
	_check(g, "an end record counting more entries", _zip_refused(plain, "more"))
	var fewer := two.duplicate()
	fewer.encode_u16(fewer.size() - 22 + 10, 1)
	fewer.encode_u16(fewer.size() - 22 + 8, 1)
	_check(g, "an end record counting fewer entries", _zip_refused(fewer, "fewer"))
	var long := two.duplicate()
	long.encode_u16(second + 28, 5000)
	_check(g, "an entry running past the directory", _zip_refused(long, "long"))
	for bad: int in [0, 0xFF]:
		var named := good.duplicate()
		var local := named.decode_u32(_central_at(named, 0) + 42)
		named[_central_at(named, 0) + 46 + 8] = bad
		named[local + 30 + 8] = bad
		_check(g, "a name with byte %d inside" % bad, _zip_refused(named, "name%d" % bad))
	var local_only := good.duplicate()
	local_only[30 + 8] = "q".unicode_at(0)
	_check(g, "a local header naming another file", _zip_refused(local_only, "local"))
	var dup := _zip_bytes(["plugins/plug/aa.txt", "plugins/plug/ab.txt"])
	var dup_at := _central_at(dup, 2)
	dup[dup_at + 46 + 14] = "a".unicode_at(0)
	dup[dup.decode_u32(dup_at + 42) + 30 + 14] = "a".unicode_at(0)
	_check(g, "a name that repeats", _zip_refused(dup, "dup"))
	_check(g, "a zip cut short", _zip_refused(good.slice(0, good.size() - 30), "cut"))
	_check(g, "a zip cut inside its directory", _zip_refused(good.slice(0, good.size() - 60), "cut2"))
	var lead := PackedByteArray([1, 2, 3])
	lead.append_array(good)
	_check(g, "bytes in front of the zip", _zip_refused(lead, "lead"))
	var padded := good.duplicate()
	padded.encode_u16(padded.size() - 2, 4)
	padded.append_array("GDPC".to_ascii_buffer())
	_check(g, "a comment ending in GDPC", _zip_refused(padded, "gdpc"))
	for sig: int in [0x07064b50, 0x06064b50]:
		var wide := good.duplicate()
		wide.encode_u16(wide.size() - 2, 4)
		var mark := PackedByteArray([0, 0, 0, 0])
		mark.encode_u32(0, sig)
		wide.append_array(mark)
		_check(g, "a zip64 record %x in the comment" % sig, _zip_refused(wide, "wide"))
	var fake := good.duplicate()
	var rec := two.slice(two.size() - 22)
	fake.encode_u16(fake.size() - 2, 22)
	fake.append_array(rec)
	_check(g, "a second end record in the comment", _zip_refused(fake, "fake"))
	var after := good.duplicate()
	after.append_array(rec)
	_check(g, "a second end record after the end record", _zip_refused(after, "after"))
	var after_pck := good.duplicate()
	after_pck.append_array("\n".to_ascii_buffer() + "GDPC".to_ascii_buffer() + PackedByteArray([0, 0]))
	_check(g, "GDPC after the end record", _zip_refused(after_pck, "afterpck"))
	var after_wide := good.duplicate()
	after_wide.append_array(PackedByteArray([0x50, 0x4b, 6, 7, 0, 0]))
	_check(g, "a zip64 locator after the end record", _zip_refused(after_wide, "afterwide"))
	var after_nl := good.duplicate()
	after_nl.append_array("\r\n".to_ascii_buffer())
	_check(g, "a trailing CRLF after the end record lists", not _zip_refused(after_nl, "afternl"))
	var stale := good.duplicate()
	stale.encode_u16(stale.size() - 22 + 20, 9)
	_check(g, "a comment longer than the file", _zip_refused(stale, "stale"))
	var enc := good.duplicate()
	enc.encode_u16(_central_at(enc, 0) + 8, 1)
	_check(g, "an encrypted entry", _zip_refused(enc, "enc"))
	_check(g, "an empty file named .zip", _zip_refused(PackedByteArray(), "empty"))
	_zip_magic_cases()
	_zip_name_cases()
	_check(g, "a zip holding GDPC is named as such", PluginHost.zip_holds_pack(_root.path_join("gdpc.zip")))
	_check(g, "a plain zip holds no pack", not PluginHost.zip_holds_pack(_root.path_join("good.zip")))
	_pck_hostile_cases()
	_zip_folder_cases()
	_zip_phantom_cases()
	_zip_extra_cases()


## A zip of `names` (a trailing slash is a folder entry as written).
func _zip_named(path: String, names: Array) -> void:
	var packer := ZIPPacker.new()
	packer.open(path)
	for name: String in names:
		packer.start_file(name)
		if not name.ends_with("/"):
			packer.write_file("data".to_utf8_buffer())
		packer.close_file()
	packer.close()


## Every file and folder under `dir` as the engine's mounted tree shows it.
func _walk(dir: String, files: Array, folders: Array) -> void:
	for f in DirAccess.get_files_at(dir):
		files.append(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		folders.append(dir.path_join(d))
		_walk(dir.path_join(d), files, folders)


## Folder entries: the engine also mounts a file named like each.
func _zip_folder_cases() -> void:
	var g := "zip"
	var work := _root.path_join("zfold")
	DirAccess.make_dir_recursive_absolute(work)
	var names := ["plugins/zq/plugin.cfg", "plugins/zq/data/SUB.RES/a.bin", "plugins/zq/ghost"]
	var zip := work.path_join("f.zip")
	_zip_named(zip, names)
	var listing: Variant = PluginHost.archive_files(zip)
	_check(g, "a zip with folder entries lists", listing != null and PluginHost.archive_problem(listing) == "")
	_check(g, "a mounted zip with folder entries", ProjectSettings.load_resource_pack(zip, false))
	# both ways: every listed file mounts, nothing else does
	var want := {}
	for entry in listing as PackedStringArray:
		want["res://" + entry.trim_suffix("/")] = true
	for path in PluginHost.archive_phantoms(listing):
		want[path] = true
	var files := []
	var folders := []
	_walk("res://plugins/zq", files, folders)
	files.append("res://plugins/zq")
	for path: String in files:
		_check(g, "the mounted " + path + " is listed", want.has(path))
	for entry in listing as PackedStringArray:
		if not entry.ends_with("/"):
			_check(g, "the listed " + entry + " mounts", files.has("res://" + entry))
	_check(g, "the packer wrote folder entries", (listing as PackedStringArray).has("plugins/zq/data/SUB.RES/"))
	for path in PluginHost.archive_phantoms(listing):
		PluginHost.phantoms[path] = true
	PluginHost.phantoms["res://plugins/zq/ghost"] = true  # a folder entry, no folder
	_check(g, "the engine lists a folder entry's file", DirAccess.get_files_at("res://plugins/zq/data").has("SUB.RES"))
	_check(g, "a folder named like a file is no file", PluginHost.files_at("res://plugins/zq/data").is_empty())
	_check(g, "a folder entry with no folder is no file", not PluginHost.files_at("res://plugins/zq").has("ghost"))
	_check(g, "a file under that folder still lists", PluginHost.files_at("res://plugins/zq/data/SUB.RES") == PackedStringArray(["a.bin"]))
	_check(g, "a real file still lists", PluginHost.files_at("res://plugins/zq").has("plugin.cfg"))
	var clash := work.path_join("c.zip")
	_zip_named(clash, ["plugins/zc/plugin.cfg", "plugins/zc/x/", "plugins/zc/x"])
	var cl: Variant = PluginHost.archive_files(clash)
	_check(g, "a folder and a file of one name", cl == null or PluginHost.archive_problem(cl) != "")
	_check(g, "folder and file entries of one name, listed", PluginHost.archive_problem(PackedStringArray(["plugins/z/x/", "plugins/z/x"])) != "")


## A zip of empty stored entries, each written once (ZIPPacker repeats a
## folder entry; zip -r does not).
func _zip_raw(path: String, names: Array) -> void:
	var body := StreamPeerBuffer.new()
	var central := StreamPeerBuffer.new()
	for name: String in names:
		var raw := name.to_utf8_buffer()
		central.put_u32(0x02014b50)
		for v in [20, 20, 0, 0, 0, 0]:
			central.put_u16(v)
		for v in [0, 0, 0]:
			central.put_u32(v)
		central.put_u16(raw.size())
		for v in [0, 0, 0, 0]:
			central.put_u16(v)
		central.put_u32(0)
		central.put_u32(body.get_size())
		central.put_data(raw)
		body.put_u32(0x04034b50)
		for v in [20, 0, 0, 0, 0]:
			body.put_u16(v)
		for v in [0, 0, 0]:
			body.put_u32(v)
		body.put_u16(raw.size())
		body.put_u16(0)
		body.put_data(raw)
	var out := FileAccess.open(path, FileAccess.WRITE)
	out.store_buffer(body.data_array)
	out.store_buffer(central.data_array)
	out.store_32(0x06054b50)
	out.store_32(0)
	out.store_16(names.size())
	out.store_16(names.size())
	out.store_32(central.get_size())
	out.store_32(body.get_size())
	out.store_16(0)
	out.close()


## Zip extras: inert files mount, anything else outside plugins/<folder>/ not.
func _zip_extra_cases() -> void:
	var g := "zip"
	var work := _root.path_join("zextra")
	DirAccess.make_dir_recursive_absolute(work)
	var zip := work.path_join("e.zip")
	var names := ["plugins/ze/plugin.cfg", "plugins/ze/empty/", "README.md", "license.TXT", "__MACOSX/plugins/ze/._plugin.cfg", ".DS_Store", "plugins/ze/.DS_Store"]
	_zip_raw(zip, names)
	var listing: Variant = PluginHost.archive_files(zip)
	_check(g, "a zip with inert extras lists", listing != null)
	if listing == null:
		return
	_check(g, "a zip with inert extras mounts", PluginHost.archive_problem(listing) == "" and ProjectSettings.load_resource_pack(zip, false))
	_check(g, "an empty folder entry is a phantom", PluginHost.archive_phantoms(listing).has("res://plugins/ze/empty"))
	var host := PluginHost.new(null, null)
	host._mount(zip)
	_check(g, "the extras' archive is not refused", host.found.all(func(i: PluginInfo) -> bool: return not i.problem.contains("not mounted")))
	for bad in [["plugins/ze/plugin.cfg", "x.gd"], ["plugins/ze/plugin.cfg", "LICENSE.gd"], ["plugins/ze/plugin.cfg", "sub/README.md"], ["plugins/ze/plugin.cfg", "README/"], ["plugins/ze/plugin.cfg", "__MACOSX2/a"]]:
		_check(g, "refused: " + str(bad[1]), PluginHost.archive_problem(PackedStringArray(bad)) != "")

	for twin in [["plugins/ze/plugin.cfg", "plugins/Ze/.DS_Store"], ["plugins/ze/plugin.cfg", "plugins/ZE/__MACOSX/a"]]:
		_check(g, "case twin refused: " + str(twin[1]), PluginHost.archive_problem(PackedStringArray(twin)).contains("case"))
	_check(g, "a .DS_Store in the same folder is fine", PluginHost.archive_problem(PackedStringArray(["plugins/ze/plugin.cfg", "plugins/ze/.DS_Store"])) == "")
	_check(g, "a .DS_Store under plugins/ is fine", PluginHost.archive_problem(PackedStringArray(["plugins/ze/plugin.cfg", "plugins/.DS_Store"])) == "")
	_zip_raw(work.path_join("c.zip"), ["plugins/zc/plugin.cfg", "plugins/zc/main.gd", "plugins/ZC/.DS_Store"])
	var cl: Variant = PluginHost.archive_files(work.path_join("c.zip"))
	_check(g, "a case-twin zip lists", cl != null)
	if cl != null:
		_check(g, "a case-twin zip is refused", PluginHost.archive_problem(cl).contains("case"))
	_dotted_folder_cases()


## add_folder under a plugins folder spelled with dot parts or a doubled slash.
func _dotted_folder_cases() -> void:
	var g := "zip"
	var base := _root.path_join("zdot")
	DirAccess.make_dir_recursive_absolute(base.path_join("plugins/pp/data"))
	DirAccess.make_dir_recursive_absolute(base.path_join("a"))
	var w := FileAccess.open(base.path_join("plugins/pp/data/PP.BIN"), FileAccess.WRITE)
	w.store_string("abc")
	w.close()
	var info := PluginInfo.new()
	info.id = "pp"
	for spelled in [base.path_join("a/../plugins/pp/data"), base + "//plugins/pp/data", base.path_join("plugins/./pp/data")]:
		_check(g, "add_folder reads " + spelled.trim_prefix(base), GameFiles.add_folder(info, spelled, true) == 1)
		GameFiles.clear_plugins()
	_check(g, "add_folder refuses a climbing path", GameFiles.add_folder(info, "res://../data", true) == 0)
	GameFiles.clear_plugins()


## Phantom files and unclean paths must not pass as plugin files.
func _zip_phantom_cases() -> void:
	var g := "zip"
	var lone := PackedStringArray(["plugins/zm/plugin.cfg", "plugins/zm/main.gd/"])
	_check(g, "a lone folder entry is no refusal", PluginHost.archive_problem(lone) == "")
	_check(g, "a folder entry holding a file is fine", PluginHost.archive_problem(PackedStringArray(["plugins/zm/plugin.cfg", "plugins/zm/d/", "plugins/zm/d/a"])) == "")
	var work := _root.path_join("zphan")
	DirAccess.make_dir_recursive_absolute(work)
	var zip := work.path_join("p.zip")
	_zip_named(zip, ["plugins/zm/plugin.cfg", "plugins/zm/main.gd/"])
	_check(g, "a mounted lone folder entry", ProjectSettings.load_resource_pack(zip, false))
	var main := "res://plugins/zm/main.gd"
	_check(g, "the engine opens a phantom as a file", FileAccess.file_exists(main))
	PluginHost.phantoms[main] = true
	_check(g, "a phantom entry script is no file", not PluginHost.plugin_file_exists(main))
	_check(g, "a real file is a file", PluginHost.plugin_file_exists("res://plugins/zm/plugin.cfg"))
	_check(g, "a path with a dot part is a file", PluginHost.plugin_file_exists("res://plugins/zm/./plugin.cfg"))
	_check(g, "a path with a doubled slash is a file", PluginHost.plugin_file_exists("res://plugins/zm//plugin.cfg"))
	_check(g, "a path with a dot-dot part that stays inside is a file", PluginHost.plugin_file_exists("res://plugins/x/../zm/plugin.cfg"))
	_check(g, "a path that climbs out is no file", not PluginHost.plugin_file_exists("res://../zm/plugin.cfg"))
	_check(g, "a dotted phantom is no file", not PluginHost.plugin_file_exists("res://plugins/zm/./main.gd"))
	_check(g, "a folder is no file", not PluginHost.plugin_file_exists(work))
	var datas := ["x/../../data", "", "/abs", "res://x", "a\\b", "../data", "a:b"]
	for bad: String in datas:
		for key in ["data", "data_below"]:
			var dir := _root.path_join("zdata_" + str((key + bad).hash()))
			DirAccess.make_dir_recursive_absolute(dir)
			var w := FileAccess.open(dir.path_join("plugin.cfg"), FileAccess.WRITE)
			w.store_string("[plugin]\nid=\"zd\"\nentry=\"m.gd\"\napi=1\n%s=[%s]\n" % [key, JSON.stringify(bad)])
			w.close()
			_check(g, "%s %s in plugin.cfg" % [key, JSON.stringify(bad)], PluginInfo.read(dir.path_join("plugin.cfg"), dir).problem != "")


## A zip with explicit folder entries, as zip -r writes them, gives its data.
func _zip_data_cases() -> void:
	var g := "zipdata"
	var work := _root.path_join("zdatafolders")
	DirAccess.make_dir_recursive_absolute(work)
	var packer := ZIPPacker.new()
	packer.open(work.path_join("zd.zip"))
	var entries := {
		"plugins/zdf/plugin.cfg": "[plugin]\nid=\"zdf\"\nentry=\"m.gd\"\napi=1\ndata=[\"data\"]\n",
		"plugins/zdf/m.gd": "extends StuntsPlugin\n", "plugins/zdf/data/ZDF.BIN": "abc",
		"plugins/zdf/data/sub/a.bin": "x"}
	for name: String in entries:
		packer.start_file(name)
		if not name.ends_with("/"):
			packer.write_file((entries[name] as String).to_utf8_buffer())
		packer.close_file()
	packer.close()
	var listing: Variant = PluginHost.archive_files(work.path_join("zd.zip"))
	_check(g, "the packer wrote the folder entries", listing != null and (listing as PackedStringArray).has("plugins/zdf/data/sub/"))
	var game := _new_game()
	var host := game.plugins
	GameFiles.setup(_root)
	var errors := errors_logged()
	host.discover(PackedStringArray([work]))
	var info: PluginInfo = null
	for i in host.found:
		if i.id == "zdf":
			info = i
	if info != null:
		await host.switch(info, true)
	_check(g, "a zip with folder entries is found", info != null and info.problem == "")
	_check(g, "it loads", info != null and info.plugin != null and info.failed.is_empty())
	_check(g, "its data file is a layer file", GameFiles.exists(_root.path_join("ZDF.BIN")))
	_check(g, "its data subfolder is a layer folder", GameFiles.has_chunks(_root.path_join("sub")))
	_check(g, "no engine error", errors_logged() == errors)
	GameFiles.clear_plugins()
	game.input.queue_free()


## Entry names the engine would mount away from where they are listed.
func _zip_name_cases() -> void:
	var g := "zipname"
	var names := {
		"a res:// prefix": "res://plugins/skf1/plugin.cfg",
		"a colon": "plugins/sk:f/plugin.cfg",
		"a leading slash": "/plugins/skf1/plugin.cfg",
		"a double slash": "plugins//skf1/plugin.cfg",
		"a dot part": "plugins/./skf1/plugin.cfg",
		"a dot-dot part": "plugins/skf1/../skf1/plugin.cfg",
		"a backslash": "plugins\\skf1\\plugin.cfg",
	}
	var work := _root.path_join("zname")
	DirAccess.make_dir_recursive_absolute(work)
	var src := work.path_join("src.txt")
	_write(src, "[plugin]\nid=\"skf1\"\n")
	var ok_names := ["plugins/skf1/plugin.cfg", "plugins/skf1/sub/main.gd"]
	var okzip := _zip_bytes(ok_names)
	var okfile := work.path_join("ok.zip")
	_put_bytes(okfile, okzip)
	var listed: Variant = PluginHost.archive_files(okfile)
	_check(g, "a clean zip still lists", listed != null)
	for what: String in names:
		var zip := _zip_bytes(["plugins/skf1/x.txt", names[what]])
		_check(g, "a zip with " + what, _zip_refused(zip, "n_zip"))
		var pck := work.path_join("n.pck")
		_put_bytes(pck, _pck_named(("res://" if what == "a res:// prefix" else "") + names[what], src, work))
		_check(g, "a .pck with " + what, PluginHost.archive_files(pck) == null)
	var res_pck := work.path_join("r.pck")
	var rp := PCKPacker.new()
	rp.pck_start(res_pck)
	rp.add_file("res://plugins/skf1/plugin.cfg", src)
	rp.flush()
	_check(g, "a .pck with res:// names still lists", PluginHost.archive_files(res_pck) != null)
	# every accepted archive lists the paths that mount
	for file: String in [okfile, res_pck]:
		var want := PluginHost.archive_files(file) as PackedStringArray
		var copy := work.path_join("m_" + file.get_file())
		_put_bytes(copy, FileAccess.get_file_as_bytes(file))
		_check(g, "an accepted archive mounts", ProjectSettings.load_resource_pack(copy, false))
		for entry in want:
			var path := "res://" + entry.trim_prefix("res://")
			_check(g, "the listed " + entry + " mounts there", FileAccess.file_exists(path))


## A .pck whose one entry is named `name` (the packer would clean it up, so
## a placeholder is packed and its name replaced).
func _pck_named(name: String, src: String, work: String) -> PackedByteArray:
	var pck := work.path_join("ph.pck")
	var packer := PCKPacker.new()
	packer.pck_start(pck)
	packer.add_file("res://plugins/p/plugin.cfg", src)
	packer.flush()
	var raw := FileAccess.get_file_as_bytes(pck)
	var at := raw.decode_u64(32) as int + 4
	var old_len := raw.decode_u32(at)
	var bytes := name.to_utf8_buffer()
	while bytes.size() % 4 != 0:
		bytes.append(0)
	var head := raw.slice(0, at)
	head.resize(at + 4)
	head.encode_u32(at, bytes.size())
	return head + bytes + raw.slice(at + 4 + old_len)


## A zip of one stored entry of `size` bytes with "GDPC" inside it at `at`
## (-1 for none), as the executable's pck section would be found by the engine.
func _stored_zip(size: int, at: int) -> PackedByteArray:
	var data := PackedByteArray()
	data.resize(size)
	if at >= 0:
		data.encode_u32(at, PluginHost.PCK_MAGIC)
	var path := _root.path_join("stored.zip")
	var packer := ZIPPacker.new()
	packer.open(path)
	packer.set_compression_level(0)
	packer.start_file("plugins/plug/plugin.cfg")
	packer.write_file(data)
	packer.close_file()
	packer.close()
	return FileAccess.get_file_as_bytes(path)


## A header the engine finds at its embedded offset, which no scan of the
## walk's listing would show.
func _zip_magic_cases() -> void:
	var g := "zip"
	_check(g, "a 5 MB stored zip without GDPC", not _zip_refused(_stored_zip(5 << 20, -1), "s0"))
	for at: int in [0, 1000, 70000, (1 << 22) - 40, (1 << 22) - 2, 1 << 22, (5 << 20) - 4]:
		_check(g, "GDPC at byte %d of stored entry data" % at, _zip_refused(_stored_zip(5 << 20, at), "s%d" % at))


## Directory entries of a .pck the engine would take but the game must not.
func _pck_hostile_cases() -> void:
	var g := "pck"
	var src := _root.path_join("h_src.txt")
	_write(src, "x")
	var pck := _root.path_join("h.pck")
	var packer := PCKPacker.new()
	packer.pck_start(pck)
	packer.add_file("res://plugins/p/plugin.cfg", src)
	packer.add_file("res://plugins/p/b.txt", src)
	packer.flush()
	var raw := FileAccess.get_file_as_bytes(pck)
	_check(g, "a plain .pck lists", PluginHost.archive_files(pck) != null)
	var older := raw.duplicate()
	older.encode_u32(8, 4)
	older.encode_u32(12, 0)
	var older_file := _root.path_join("older.pck")
	_put_bytes(older_file, older)
	_check(g, "an older engine's .pck still lists", PluginHost.archive_files(older_file) != null)
	var based := raw.duplicate()
	based.encode_u32(20, 2)
	_put_bytes(older_file, based)
	_check(g, "a .pck with the relative file base flag lists", PluginHost.archive_files(older_file) != null)
	var dir := raw.decode_u64(32) as int
	var first := dir + 4
	var first_len := raw.decode_u32(first)
	var meta := first + 4 + first_len
	var variants := {}
	for flag: int in [1, 2, 4]:
		var flagged := raw.duplicate()
		flagged.encode_u32(meta + 8 + 8 + 16, flag)
		variants["an entry with flag %d" % flag] = flagged
	for field: Array in [["major 9", 8, 9], ["minor 99", 12, 99], ["flag 4 (sparse)", 20, 4], ["flag 8", 20, 8], ["flag 3", 20, 3]]:
		var changed := raw.duplicate()
		changed.encode_u32(field[1], field[2])
		variants["a header with " + field[0]] = changed
	var past := raw.duplicate()
	past.encode_u64(meta + 8, 1 << 40)
	variants["an entry sized past the file"] = past
	var nul := raw.duplicate()
	nul[first + 4 + 3] = 0
	variants["a name with a NUL inside"] = nul
	var bad := raw.duplicate()
	bad[first + 4 + 3] = 0xFF
	variants["a name that is not UTF-8"] = bad
	var second := meta + 8 + 8 + 16 + 4
	var same := raw.duplicate()
	for i in first_len:
		same[second + 4 + i] = raw[first + 4 + i]
	variants["a name that repeats"] = same
	for what: String in variants:
		var file := _root.path_join("hv.pck")
		var out := FileAccess.open(file, FileAccess.WRITE)
		out.store_buffer(variants[what])
		out.close()
		_check(g, what, PluginHost.archive_files(file) == null)


## True when `fn` returns true and logs no engine or script error.
func _quiet(fn: Callable) -> bool:
	var before := errors_logged()
	var result: Variant = fn.call()
	return errors_logged() == before and result == true


## A replay read from a sidecar made of `text`; null when it did not read.
func _replay_of(text: String, name: String) -> ReplayFile:
	var path := _root.path_join(name + ".RPL")
	_write(ReplayFile.sidecar_path(path), text)
	var replay := ReplayFile.new()
	replay.frames = 3
	replay.read_sidecar(path)
	return replay


## Sprites, replay sidecars, archives and numbers that were not checked.
func _sprite_and_number_cases() -> void:
	var g := "readers2"
	var chunk := PackedByteArray()
	chunk.resize(40)
	chunk.encode_u16(0, 8000)
	chunk.encode_u16(2, 8000)
	var palmap := PackedByteArray()
	palmap.resize(16)
	_check(g, "an EGA shape of 8000x8000 in 40 bytes", _quiet(func() -> bool: return StuntsSprite.parse_ega(chunk, palmap).pixels.size() == 0))
	var huge := chunk.duplicate()
	huge.encode_u16(0, 65535)
	huge.encode_u16(2, 65535)
	_check(g, "an EGA shape of 65535x65535 in 40 bytes", _quiet(func() -> bool: return StuntsSprite.parse_ega(huge, palmap).pixels.size() == 0))
	var tiny := PackedByteArray([1, 0, 1, 0, 0])
	_check(g, "an EGA shape of 5 bytes", _quiet(func() -> bool: return StuntsSprite.parse_ega(tiny, palmap).pixels.size() == 0))
	_check(g, "an empty EGA shape", _quiet(func() -> bool: return StuntsSprite.parse_ega(PackedByteArray(), palmap).pixels.size() == 0))

	var head := "[sidecar]\nformat=1\n[plugins]\nboost=\"1\"\n"
	for v: String in ["\"yes\"", "[1]", "1", "1.5", "{}", "PackedStringArray()"]:
		_check(g, "human_opponent = " + v, _quiet(func() -> bool:
			var r := _replay_of(head + "[race]\nhuman_opponent=%s\n" % v, "opp")
			return r.plugins.has("?") and r.bits.size() >= 3))
	_check(g, "human_opponent = true still reads", _quiet(func() -> bool:
		var r := _replay_of(head + "[race]\nhuman_opponent=true\n", "opp_ok")
		return r.human_opponent and not r.plugins.has("?")))
	var good := Marshalls.raw_to_base64(PackedInt64Array([5, 6, 7]).to_byte_array().compress(FileAccess.COMPRESSION_DEFLATE))
	_check(g, "valid tick bits still read", _quiet(func() -> bool:
		var r := _replay_of(head + "[ticks]\ncount=3\nbits=\"%s\"\n" % good, "bits_ok")
		return not r.plugins.has("?") and r.bits[2] == 7))
	var zeros := PackedByteArray()
	zeros.resize(65535 * 8)
	var long := Marshalls.raw_to_base64(zeros.compress(FileAccess.COMPRESSION_DEFLATE))
	_check(g, "65535 compressed ticks still read", _quiet(func() -> bool:
		var r := _replay_of(head + "[ticks]\ncount=65535\nbits=\"%s\"\n" % long, "bits_long")
		return not r.plugins.has("?") and r.bits.size() == 65535))
	for what: String in ["AAAA", "/////w==", "Zm9vYmFyYmF6", good.substr(0, good.length() / 2)]:
		_check(g, "tick bits %s" % what.left(12), _quiet(func() -> bool:
			var r := _replay_of(head + "[ticks]\ncount=3\nbits=\"%s\"\n" % what, "bits_bad")
			return r.plugins.get("?", "") == "unreadable tick bits"))
	_check(g, "tick bits of the wrong size", _quiet(func() -> bool:
		var r := _replay_of(head + "[ticks]\ncount=4\nbits=\"%s\"\n" % good, "bits_size")
		return r.plugins.get("?", "") == "unreadable tick bits"))
	for level: int in [0, 1, 2]:
		var mixed := PackedByteArray()
		for i in 3000:
			mixed.append((i * 7 + i / 13) & 0xFF if level == 0 else (i % 5 if level == 1 else 0))
		_check(g, "Inflate reads what compress writes (%d)" % level, Inflate.run(mixed.compress(FileAccess.COMPRESSION_DEFLATE), mixed.size()) == mixed)

	var arc := PackedByteArray()
	arc.resize(6 + 8 + 4)
	arc.encode_u32(0, arc.size())
	arc.encode_u16(4, 1)
	arc.encode_u32(6, 0x30303030)
	arc.encode_u32(10, 100000)
	_check(g, "an archive chunk offset past its end", _quiet(func() -> bool: return ResFile.parse(arc) == null))
	arc.encode_u32(10, 0)
	_check(g, "an archive chunk at its start still reads", _quiet(func() -> bool: return ResFile.parse(arc) != null))

	for n: String in ["99999999999999999999", "-99999999999999999999", "9223372036854775808", "-9223372036854775809", "1" + "0".repeat(400)]:
		_check(g, "the integer " + n.left(24), _quiet(func() -> bool: return SidecarText.parse("[s]\nk=" + n + "\n") == null))
	_check(g, "the largest 64-bit integers still read", _quiet(func() -> bool:
		var r: Variant = SidecarText.parse("[s]\na=9223372036854775807\nb=-9223372036854775808\nc=007\n")
		return r != null and r["s"]["a"] == 9223372036854775807 and r["s"]["b"] == -9223372036854775808 and r["s"]["c"] == 7))
	var info := _root.path_join("opt.cfg")
	_write(info, "[plugin]\nid=\"p\"\nentry=\"a.gd\"\ndefault_on=\"no\"\n")
	_check(g, "plugin.cfg default_on of the wrong type", _quiet(func() -> bool: return PluginInfo.read(info, "x").default_on))

	var noisy := PackedByteArray()
	noisy.resize(65535 * 8)
	var seed := 12345
	for i in noisy.size():
		seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF
		noisy[i] = (seed >> 16) & 15
	var packed := noisy.compress(FileAccess.COMPRESSION_DEFLATE)
	_check(g, "the longest replay's noisy bits decode", Inflate.run(packed, noisy.size()) == noisy)

	var bomb := _block_bomb(100000)
	var noise := noisy.slice(0, 2 * bomb.size())  # compresses to about the bomb's size
	var like := noise.compress(FileAccess.COMPRESSION_DEFLATE)
	_check(g, "100000 empty blocks before a stored one", _quiet(func() -> bool: return Inflate.run(bomb, 8).is_empty()))
	_check(g, "100000 empty blocks cost no more than noisy bits", HostileFiles.steps_like(
			func() -> void: Inflate.run(bomb, 8), func() -> void: Inflate.run(like, noise.size()),
			func() -> int: return Inflate.steps))
	_check(g, "100000 empty blocks in a sidecar", _quiet(func() -> bool:
		var r := _replay_of(head + "[ticks]\ncount=1\nbits=\"%s\"\n" % Marshalls.raw_to_base64(bomb), "bits_bomb")
		return r.plugins.get("?", "") == "unreadable tick bits"))
	_check(g, "eight empty blocks before a stored one still read", _quiet(func() -> bool: return Inflate.run(_block_bomb(8, 40000), 40000).size() == 40000))

	for case: Array in [["15-bit literals", 15, 0], ["10-bit literals", 10, 0], ["15-bit length-3 matches", 15, 1]]:
		var made := _slow_stream(case[1], case[2] == 1)
		_check(g, "a valid stream of %s decodes" % case[0], Inflate.run(made[0], made[1].size()) == made[1])
		_check(g, "%s cost no more than noisy bits" % case[0], HostileFiles.steps_like(
				func() -> void: Inflate.run(made[0], made[1].size()), func() -> void: Inflate.run(packed, noisy.size()),
				func() -> int: return Inflate.steps))

	var cfg := _root.path_join("num.cfg")
	var head_cfg := "[plugin]\nid=\"p\"\nentry=\"a.gd\"\n"
	for api: String in ["\"99999999999999999999\"", "\"-99999999999999999999\"", "1e30", "[1]", "{}", "\"1e3\""]:
		_write(cfg, head_cfg + "api=" + api + "\n")
		_check(g, "plugin.cfg api = " + api, _quiet(func() -> bool: return PluginInfo.read(cfg, "x").problem != ""))
	_write(cfg, head_cfg + "api=\"1\"\n")
	_check(g, "plugin.cfg api = \"1\" still loads", _quiet(func() -> bool: return PluginInfo.read(cfg, "x").problem == ""))
	var base := "{\"type\":\"int\",\"min\":0,\"max\":5,%s}"
	for part: String in ["\"step\":[1]", "\"step\":{}", "\"step\":\"99999999999999999999\"", "\"step\":1e30", "\"default\":[2]", "\"default\":\"99999999999999999999\"", "\"default\":1e30"]:
		_write(cfg, head_cfg + "api=1\n[options]\nk=" + base % part + "\n")
		_check(g, "an int option with " + part, _quiet(func() -> bool:
			var o := PluginInfo.read(cfg, "x").option_spec("k")
			return o.is_empty() or (int(o["step"]) >= 1 and int(o["default"]) >= 0 and int(o["default"]) <= 5)))
	for part: String in ["\"min\":\"99999999999999999999\"", "\"max\":1e30", "\"min\":[0]"]:
		_write(cfg, head_cfg + "api=1\n[options]\nk={\"type\":\"int\",\"min\":0,\"max\":5," + part + "}\n")
		_check(g, "an int option with " + part, _quiet(func() -> bool: return PluginInfo.read(cfg, "x").option_spec("k").is_empty()))
	_write(cfg, head_cfg + "api=1\n[options]\nk=" + base % "\"step\":\"2\",\"default\":3" + "\n")
	_check(g, "an int option with a step still reads", _quiet(func() -> bool:
		var o := PluginInfo.read(cfg, "x").option_spec("k")
		return o.get("step", 0) == 2 and o.get("default", 0) == 3))


## A zlib stream of `n` (a multiple of 8) empty fixed blocks, then a last
## stored block of `size` zeros.
func _block_bomb(n: int, size := 8) -> PackedByteArray:
	var out := PackedByteArray([0x78, 0x9C])
	for i in n / 8:
		out.append_array(PackedByteArray(_EMPTY_BLOCKS))
	out.append(1)
	var head := PackedByteArray([0, 0, 0, 0])
	head.encode_u16(0, size)
	head.encode_u16(2, size ^ 0xFFFF)
	out.append_array(head)
	var zeros := PackedByteArray()
	zeros.resize(size)
	out.append_array(zeros)
	var b := size % 65521
	out.append_array(PackedByteArray([b >> 8, b & 255, 0, 1]))
	return out


var _wb := PackedByteArray()
var _wacc := 0
var _wn := 0


func _wput(v: int, n: int) -> void:
	_wacc |= v << _wn
	_wn += n
	while _wn >= 8:
		_wb.append(_wacc & 255)
		_wacc >>= 8
		_wn -= 8


## Canonical codes of `lens`, bit-reversed for writing.
func _canon(lens: PackedInt32Array) -> PackedInt32Array:
	var count := PackedInt32Array()
	count.resize(17)
	for l in lens:
		count[l] += 1
	count[0] = 0
	var next := PackedInt32Array()
	next.resize(17)
	var code := 0
	for l in range(1, 16):
		code = (code + count[l - 1]) << 1
		next[l] = code
	var out := PackedInt32Array()
	out.resize(lens.size())
	for i in lens.size():
		if lens[i] == 0:
			continue
		var c := next[lens[i]]
		next[lens[i]] += 1
		var r := 0
		for b in lens[i]:
			r = (r << 1) | ((c >> b) & 1)
		out[i] = r
	return out


## [zlib stream, its output] of one dynamic block of 524280 bytes whose literal
## codes (and length 3 code, with matches) are all `bits` long.
func _slow_stream(bits: int, matches: bool) -> Array:
	var lit := PackedInt32Array()
	lit.resize(286)
	var dist := PackedInt32Array([1])
	for i in 257:
		lit[i] = bits
	if matches:
		lit[257] = bits
	var total := 524280
	var data := PackedByteArray()
	data.resize(total)
	data.fill(65)
	var codes := _canon(lit)
	var dcode := _canon(dist)
	var clens := PackedInt32Array()
	clens.resize(19)
	clens.fill(5)
	var ccodes := _canon(clens)
	_wb = PackedByteArray([0x78, 0x9C])
	_wacc = 0
	_wn = 0
	_wput(1, 1)
	_wput(2, 2)
	_wput(29, 5)
	_wput(0, 5)
	_wput(15, 4)
	for i in 19:
		_wput(5, 3)
	for l in lit:
		_wput(ccodes[l], 5)
	_wput(ccodes[1], 5)
	var at := 0
	while at < total:
		if matches and at >= 3:
			_wput(codes[257], bits)
			_wput(dcode[0], 1)
			at += 3
		else:
			_wput(codes[65], bits)
			at += 1
	_wput(codes[256], bits)
	_wput(0, 7)
	var sum := Inflate._adler(data)
	_wb.append_array(PackedByteArray([sum >> 24, (sum >> 16) & 255, (sum >> 8) & 255, sum & 255]))
	return [_wb, data]


## Eight empty fixed blocks, ten bits each: only bit 1 of each is set.
const _EMPTY_BLOCKS := [0x02, 0x08, 0x20, 0x80, 0x00, 0x02, 0x08, 0x20, 0x80, 0x00]


## Songs and voices that make the driver read or write outside its memory: it
## stops with a warning, no engine error.
func _driver_memory_cases() -> void:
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


## A driver stopped mid-song, even with release rate 0 voices, leaves the chip
## silent and sends every MIDI channel pedal off and all-notes-off.
func _silenced_chip_cases() -> void:
	var g := "sound4"
	var data := OS.get_environment("STUNTS_DIR")
	var dir := _root.path_join("sound4")
	DirAccess.make_dir_recursive_absolute(dir)
	for name in ["AD15.DRV", "ADENG1.VCE", "GEENG.SFX", "ADSKIDMS.VCE", "SKIDTITL.KMS"]:
		_put_bytes(dir.path_join(name), FileAccess.get_file_as_bytes(data.path_join(name)))
	var voices := FileAccess.get_file_as_bytes(data.path_join("ADSKIDMS.VCE"))
	for rec in range(0xCE, voices.size() - 85, 100):
		voices[rec + 85] = 0  # operator release rate
	_put_bytes(dir.path_join("HOSTILE.VCE"), voices)
	var kinds: Array[String] = [Sound.GD]
	if ClassDB.class_exists("NativeSound"):
		kinds.append(Sound.NATIVE)
	for kind in kinds:
		for voice in ["ADSKIDMS.VCE", "HOSTILE.VCE"]:
			_sound4_stop(g, dir, kind, voice)


func _sound4_stop(g: String, dir: String, kind: String, voice: String) -> void:
	var label := "%s %s" % [kind, voice]
	var sound := Sound.new(dir, kind)
	if not sound.ok:
		_check(g, "%s sound starts" % label, false)
		return
	sound.play_song("skidtitl", voice, "TITL")
	var loud := 0.0
	for tick in 20:
		for frame in sound.render(500):
			loud = maxf(loud, absf(frame.x))
	_check(g, "%s the song sounds before the stop" % label, loud > 0.01)
	sound.log_ports(true)
	sound._m.set_max_steps(50)
	sound.stop_song()
	_check(g, "%s the driver is stopped" % label, sound._m.stopped())
	var log := sound.port_log()
	var keyoffs := 0
	var cuts := 0
	var pedals := 0
	for i in range(0, log.size() - 5, 3):
		if log[i + 1] == 0x388 and log[i + 2] >= 0xB0 and log[i + 2] <= 0xB8 and log[i + 5] == 0:
			keyoffs += 1
		if log[i + 1] == 0x330 and log[i + 2] == 0xB0 and log[i + 5] == 0x7B:
			cuts += 1
		if log[i + 1] == 0x330 and log[i + 2] == 0xB0 and log[i + 5] == 0x40:
			pedals += 1
	_check(g, "%s every OPL voice keyed off" % label, keyoffs == 9)
	_check(g, "%s the pedal is released" % label, pedals >= 1)
	for tick in 300:  # the released notes die away
		sound.render(500)
	var quiet := 0.0
	for tick in 10:
		for frame in sound.render(500):
			quiet = maxf(quiet, absf(frame.x))
	print("%s peak before %f after %f, cuts %d" % [label, loud, quiet, cuts])
	_check(g, "%s no tone after the stop" % label, quiet < 0.001)


## Engine files the sound code cannot use, and a song that never ends: the
## driver stops with a warning in both machines, within its step cap.
func _endless_song_cases() -> void:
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
		# the script VM spends most of 10 s at the step cap; a stall never ends
		_check(g, "%s a cut song stops it within 30 s (%d ms)" % [kind, took], took < 30000)
		_put_bytes(dir.path_join("SKIDVICT.KMS"), whole)
		var fine := Sound.new(dir, kind)
		fine.play_song("skidvict", "skidms", "VICT")
		_start_engine(fine)
		for tick in 10:
			fine.render(500)
		_check(g, "%s the original song and engine files still play" % kind, fine.ok and not fine._m.stopped())


## Given the same songs, both sound machines write the same card ports at the
## same samples, with an engine start and a song fade-out.
func _twin_song_cases() -> void:
	var g := "sound5"
	if not ClassDB.class_exists("NativeSound"):
		return
	var data := OS.get_environment("STUNTS_DIR")
	for song in [["skidtitl", "TITL"], ["skidslct", "SLCT"], ["skidvict", "VICT"]]:
		var logs := {}
		for kind in [Sound.GD, Sound.NATIVE]:
			var sound := Sound.new(data, kind, true)
			if not sound.ok:
				continue
			_start_engine(sound)
			sound.play_song(song[0], "skidms", song[1])
			for tick in 60:
				sound.render(500)
			sound.stop_song()
			for tick in 40:
				sound.render(500)
			logs[kind] = sound.port_log()
		_check(g, "%s plays on both machines" % song[0], logs.size() == 2 and logs[Sound.GD].size() > 0)
		_check(g, "%s writes the same ports on both machines" % song[0], logs.size() == 2 and logs[Sound.GD] == logs[Sound.NATIVE])


## With no audio thread pulling the stream, the frame clock ends a song's fade.
func _idle_fade_cases() -> void:
	var g := "sound6"
	var kinds: Array[String] = [Sound.GD]
	if ClassDB.class_exists("NativeSound"):
		kinds.append(Sound.NATIVE)
	for kind in kinds:
		var sound := Sound.new(OS.get_environment("STUNTS_DIR"), kind)
		if not sound.ok:
			continue
		sound.play_song("skidtitl", "skidms", "TITL")
		sound.started(null)  # as a playing stream sets it: the waits take time
		sound.stop_song()
		var frames := 0
		while sound.busy() and frames < 600:
			sound.advance_timer_if_idle(1.0 / 60.0)
			frames += 1
		_check(g, "%s the fade ends by the frame clock (%d frames)" % [kind, frames], frames > 0 and frames < 600)
		_check(g, "%s the driver still runs" % kind, not sound._m.stopped())


## A stopped driver freezes the race clock's counter: the race must step by
## frame time (-1) even while the audio stream is still pulled.
func _stopped_clock_cases() -> void:
	var g := "sound7"
	var data := OS.get_environment("STUNTS_DIR")
	var dir := _root.path_join("sound7")
	DirAccess.make_dir_recursive_absolute(dir)
	for name in ["AD15.DRV", "ADENG1.VCE", "GEENG.SFX", "ADSKIDMS.VCE"]:
		_put_bytes(dir.path_join(name), FileAccess.get_file_as_bytes(data.path_join(name)))
	var whole := FileAccess.get_file_as_bytes(data.path_join("SKIDVICT.KMS"))
	_put_bytes(dir.path_join("SKIDVICT.KMS"), whole.slice(0, 2344))
	var kinds: Array[String] = [Sound.GD]
	if ClassDB.class_exists("NativeSound"):
		kinds.append(Sound.NATIVE)
	for kind in kinds:
		var sound := Sound.new(dir, kind)
		_start_engine(sound)
		sound.play_song("skidvict", "skidms", "VICT")
		for tick in 20:
			sound.render(500)
		_check(g, "%s the cut song stopped the driver" % kind, sound.ok and sound._m.stopped())
		sound._racing = true
		sound._race_ref = Race.new(null, CarData.load_car(data, "COUN"))
		var player: AudioStreamPlayer = null
		if kind == Sound.NATIVE:
			player = AudioStreamPlayer.new()
			player.stream = sound.stream()
			await process_frame  # the tree is not running inside _init
			root.add_child(player)
			player.play()
			var waited := 0
			while not sound._m.is_pulled() and waited < 600:
				await process_frame
				waited += 1
			_check(g, "%s the stopped driver's stream is pulled" % kind, sound._m.is_pulled())
		_check(g, "%s a stopped driver gives no race clock" % kind, sound.tick_clock() == -1)
		if player != null:
			player.stop()
			player.free()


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
var _warns: EngineWarnings


## Counts warnings the engine itself logs (not push_warning from scripts).
class EngineWarnings:
	extends Logger
	var n := 0
	var _lock := Mutex.new()

	func _log_error(_f: String, file: String, _l: int, _c: String, _r: String,
			_e: bool, error_type: int, _b: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING and not file.ends_with("variant_utility.cpp"):
			_lock.lock()
			n += 1
			_lock.unlock()


func _settings_cases() -> void:
	_warns = EngineWarnings.new()
	OS.add_logger(_warns)
	_settings_cases_run()
	OS.remove_logger(_warns)
	_check("settings", "no engine warning logged while the reader ran", _warns.n == 0)


func _settings_cases_run() -> void:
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
		_check(g, "settings.cfg with " + what, not FileAccess.file_exists(marker) and not FileAccess.file_exists(path + ".bad") and s.music() == kept_music and s.sound_card() == GameSettings.default_card() and not s.has_value("plugin.a", "k"))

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
	var many := []
	for i in GameSettings.MAX_BINDINGS + 6:
		many.append("k%d" % i)
	many.insert(3, 7)
	bound.set_controller_value("bindings", {"race_brake": many})
	bound.set_input_bindings("race_accelerate", PackedStringArray(many.filter(func(k: Variant) -> bool: return k is String)))
	var capped := bound.controller_bindings()["race_brake"] as Array
	_check(g, "pad bindings stop at the cap", capped.size() == GameSettings.MAX_BINDINGS and capped[3] == "k3")
	_check(g, "key bindings stop at the cap", bound.input_bindings("race_accelerate").size() == GameSettings.MAX_BINDINGS)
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
		bw.store_buffer("[plugin.a]\nk=\"".to_utf8_buffer() + bytes + "\"\n[sound]\nmusic=0\n".to_utf8_buffer())
		bw.close()
		var bs := GameSettings.new()
		bs.path = bp
		bs.load_file()
		_check(g, "settings.cfg of invalid UTF-8 %s loses only its entry" % bytes.hex_encode(), not FileAccess.file_exists(bp + ".bad") and bs.music() == 0 and not bs.has_value("plugin.a", "k"))
		_check(g, "no engine error from invalid UTF-8", errors_logged() == errors)
		DirAccess.remove_absolute(bp)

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

	# a big value is kept, or dropped alone; one that cannot close costs its key
	var big_pba := PackedByteArray()
	big_pba.resize(150000)
	var big_ints := []
	big_ints.resize(120000)
	big_ints.fill(7)
	var bigs := GameSettings.new()
	bigs.path = _root.path_join("bigs.cfg")
	bigs.set_music(0)
	bigs.set_plugin_option("big", "bytes", big_pba)
	bigs.set_plugin_option("big", "ints", big_ints)
	bigs.set_plugin_option("big", "after", 5)
	var bigr := GameSettings.new()
	bigr.path = bigs.path
	bigr.load_file()
	_check(g, "a 150000-byte array and 120000 ints load", bigr.music() == 0 and bigr.plugin_option("big", "bytes") == big_pba and bigr.plugin_option("big", "ints") == big_ints and bigr.plugin_option("big", "after") == 5 and not FileAccess.file_exists(bigs.path + ".bad"))
	var huge := _root.path_join("huge.cfg")
	var hw := FileAccess.open(huge, FileAccess.WRITE)
	hw.store_string("[sound]\nmusic=0\n[plugin.a]\nk=[" + "1,".repeat(1100000) + "1]\nafter=7\n")
	hw.close()
	var hs := GameSettings.new()
	hs.path = huge
	hs.load_file()
	_check(g, "a value of 1100000 parts is dropped alone", hs.music() == 0 and not hs.has_value("plugin.a", "k") and hs.plugin_option("a", "after") == 7 and not FileAccess.file_exists(huge + ".bad"))
	var damage := {
		"an unterminated string": "k=\"abc\n",
		"an unclosed [": "k=[1, 2\n",
		"an unclosed Vector2(": "k=Vector2(1, 2\n",
		"an unclosed &\"": "k=&\"x\n",
		"an unclosed {": "k={\"a\": 1,\n",
	}
	for what: String in damage:
		var dp := _root.path_join("damage.cfg")
		var dw := FileAccess.open(dp, FileAccess.WRITE)
		dw.store_string("[plugin.a]\nbefore=1\n" + damage[what] + "after=7\n\"quoted key\"=2\n\"q2\"=\"s\"\nlast=8\n[plugin.b]\nz=9\n")
		dw.close()
		var ds := GameSettings.new()
		ds.path = dp
		ds.load_file()
		_check(g, what + " costs only its key", not ds.has_value("plugin.a", "k") and ds.plugin_option("a", "before") == 1 and ds.plugin_option("a", "after") == 7 and ds.plugin_option("a", "quoted key") == 2 and ds.plugin_option("a", "q2") == "s" and ds.plugin_option("a", "last") == 8 and ds.plugin_option("b", "z") == 9 and not FileAccess.file_exists(dp + ".bad"))
	var multi := GameSettings.new()
	multi.path = _root.path_join("multi.cfg")
	multi.set_plugin_option("a", "d", {"k": [1, 2], "n": {"x": "a\nb"}, 3: INF})
	multi.set_plugin_option("a", "s", "l1\nafter=9\n[plugin.z]")
	multi.set_plugin_option("a", "arr", [[1, 2], [3]])
	var multir := GameSettings.new()
	multir.path = multi.path
	multir.load_file()
	_check(g, "multi-line values the game writes still read", multir.plugin_option("a", "d") == {"k": [1, 2], "n": {"x": "a\nb"}, 3: INF} and multir.plugin_option("a", "s") == "l1\nafter=9\n[plugin.z]" and multir.plugin_option("a", "arr") == [[1, 2], [3]])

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
	var edge := {"big": 1e308, "max": 1.7976931348623157e+308, "tiny": 1e-307, "min": 2.2250738585072014e-308}
	for key: String in edge:
		gs.set_plugin_option("e", key, edge[key])
	gs.set_plugin_option("e", "arr", [1e308])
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
	for key: String in edge:
		var got: Variant = back.plugin_option("e", key)
		# the engine reads 1e-307's printed text as 0.0, a different value: dropped
		if key == "tiny":
			ok = ok and got == null
		else:
			ok = ok and got is float and got == edge[key]
	ok = ok and back.plugin_option("e", "arr") == [1e308]
	var x := 1e-307
	var forms := {"f1": [x], "f2": {"a": x}, "f3": {x: 1}, "f4": [[x], {"k": [x]}],
			"f5": PackedFloat64Array([x]), "f6": Array([x], TYPE_FLOAT, "", null),
			"f7": Dictionary({"a": x}, TYPE_STRING, "", null, TYPE_FLOAT, "", null)}
	for key: String in forms:
		gs.set_plugin_option("e", key, forms[key])
	back.load_file()
	for key: String in forms:
		var fv: Variant = back.plugin_option("e", key)
		ok = ok and fv == null
	_check(g, "a settings file the game wrote still reads back", ok and not FileAccess.file_exists(good + ".bad"))

	# a typed form of the wrong element type, a value the engine would change,
	# and junk after a value: the key goes, no engine error, the rest stays
	var tail := "\nafter=7\n\"key with space\"=1\n\"a=b\"=3\n\u043a\u043b=\"\u044f\"\n"
	var errs := errors_logged()
	for v: String in ["Array[int]([\"x\"])", "Dictionary[int, String]({\"a\": 1})", "Array[Vector2]([1])",
			"Array[String]([1])", "Array[int]([1.5])", "Array[float]([true])", "PackedByteArray(1e999)",
			"0e999", "00e999", "-0e512", "0e600", "0.0e999", "0.000e600", "0.0000e520", "[0e999]", "{\"a\": 0.0e700}", "0e-999", "0.0e-999", "-0.0e-600", "Vector2i(1.5, 2)", "PackedByteArray(300)", "PackedByteArray(-1)", "PackedInt32Array(9999999999)", "Vector2i(1e10, 1)", "Vector3i(2147483648, 0, 0)", "Rect2i(1.5, 0, 1, 1)", "Vector2(1e-50, 1)",
			"Vector2(1e39, 1)", "PackedFloat32Array(1e39)", "PackedFloat32Array(3.5e38)", "Color(1e39, 0, 0, 1)", "PackedVector3Array(0, 0, 1e39)", "Vector2(1e308, 1)", "Vector2(1.0000000000000000000000e300, 1)", "Color(1e308, 0, 0, 1)", "[1e-320]", "[1.5e-320]", "[1.5e-310]", "[1.00e-307]", "[1.000000000e-307]", "[9.9999999999999999e-307]", "Vector2(1.0000000000000e-300, 1)", "Vector2(1.5e-320, 1)", "Color(1.00e-307, 0, 0, 1)",
			"Vector2(1,2)Object(Node)", "\"x\" Object(Node)", "{\n\"a\": Object(Node),\n\"b\": 1\n}"]:
		var jp := _root.path_join("junk_%d.cfg" % v.hash())
		var jw := FileAccess.open(jp, FileAccess.WRITE)
		jw.store_string("[plugin.a]\nk=" + v + tail)
		jw.close()
		var js := GameSettings.new()
		js.path = jp
		js.load_file()
		var jkept: bool = js.plugin_option("a", "after") == 7 and js.plugin_option("a", "key with space") == 1
		jkept = jkept and js.plugin_option("a", "a=b") == 3 and js.plugin_option("a", "\u043a\u043b") == "\u044f"
		_check(g, "settings.cfg value %s costs only its key" % v.c_escape(), jkept and not js.has_value("plugin.a", "k") and not FileAccess.file_exists(jp + ".bad"))
	_check(g, "no engine error from a wrong typed form", errors_logged() == errs)
	var typed := _root.path_join("typed.cfg")
	var ts := GameSettings.new()
	ts.path = typed
	var typed_values := {"ai": Array([1, 2], TYPE_INT, "", null), "as": Array(["x"], TYPE_STRING, "", null),
			"av": Array([Vector2(1, 2)], TYPE_VECTOR2, "", null), "dis": Dictionary({1: "a"}, TYPE_INT, "", null, TYPE_STRING, "", null)}
	for key: String in typed_values:
		ts.set_plugin_option("a", key, typed_values[key])
	var tb := GameSettings.new()
	tb.path = typed
	tb.load_file()
	var typed_same := true
	for key: String in typed_values:
		var got: Variant = tb.plugin_option("a", key, "missing")
		typed_same = typed_same and typeof(got) == typeof(typed_values[key]) and got.is_same_typed(typed_values[key]) and got == typed_values[key]
	_check(g, "typed Arrays and Dictionaries keep their type", typed_same)
	# nesting: 40 deep read as ConfigFile read it, 70 deep dropped alone
	var deep: Variant = 5
	for n in 40:
		deep = [deep]
	var deeper: Variant = 5
	for n in 70:
		deeper = {"k": deeper}
	var dp := _root.path_join("deep.cfg")
	var ds := GameSettings.new()
	ds.path = dp
	ds.set_plugin_option("a", "deep", deep)
	ds.set_plugin_option("a", "deeper", deeper)
	ds.set_plugin_option("a", "plain", 3)
	var db := GameSettings.new()
	db.path = dp
	db.load_file()
	_check(g, "a 40 deep Array reads back", db.plugin_option("a", "deep") == deep)
	_check(g, "a 70 deep Dictionary is dropped alone", not db.has_value("plugin.a", "deeper") and db.plugin_option("a", "plain") == 3 and not FileAccess.file_exists(dp + ".bad"))
	_check(g, "no engine error from nesting", errors_logged() == errs)
	_settings_damage_cases(g)


## One damaged value never moves the file aside or hides later keys; a scan
## is linear; invalid UTF-8 costs only the entries that hold it.
func _settings_damage_cases(g: String) -> void:
	var gs := "[plugin.a]\nbefore=1\nk=\"abc\ns=\"\nleading\"\nafter=7\n"
	var r: Variant = SettingsText.parse(gs)
	var a: Dictionary = r.get("plugin.a", {}) if r is Dictionary else {}
	_check(g, "a string split by a newline costs no other key", r is Dictionary and a.get("before") == 1 and a.get("after") == 7)
	var sp := _root.path_join("split.cfg")
	var sw := FileAccess.open(sp, FileAccess.WRITE)
	sw.store_string(gs)
	sw.close()
	var ss := GameSettings.new()
	ss.path = sp
	ss.load_file()
	_check(g, "a string split by a newline is not set aside", not FileAccess.file_exists(sp + ".bad") and ss.plugin_option("a", "after") == 7)
	var junk: Variant = SettingsText.parse("[plugin.a]\nbefore=1\n[x y\n;c\nfoo bar\n[b] z\n=3\nafter=7\nk=1 2\nlast=8\n")
	a = junk.get("plugin.a", {}) if junk is Dictionary else {}
	_check(g, "junk lines are skipped to the next entry", junk is Dictionary and a.get("before") == 1 and a.get("after") == 7 and a.get("last") == 8 and not a.has("k"))
	var sweep := true
	var written := GameSettings.new()
	written.path = _root.path_join("sweep.cfg")
	written.set_music(0)
	written.set_plugin_option("a", "s", "x \"y\"\nz")
	written.set_plugin_option("a", "d", {"k": [1, 2], 3: INF})
	written.set_plugin_option("a", "v", Vector2(1.5, 2))
	var wf := FileAccess.open(written.path, FileAccess.READ)
	var wt := wf.get_as_text()
	wf.close()
	for at in wt.length():
		for dam in [wt.substr(0, at) + wt.substr(at + 1), wt.substr(0, at) + "\"" + wt.substr(at), wt.substr(0, at) + "\n" + wt.substr(at)]:
			sweep = sweep and SettingsText.parse(dam) is Dictionary
	_check(g, "no single damage of a written file is unreadable", sweep)
	var esc: Variant = SettingsText.parse("[plugin.a]\n\"k=eq\"=\n\"k\\\"q\"=3\nafter=7\n")
	a = esc.get("plugin.a", {}) if esc is Dictionary else {}
	_check(g, "a quoted key with an escape survives a rescan", a.get("k\"q") == 3 and a.get("after") == 7)
	var errs := errors_logged()
	var bad := "[plugin.a]\nbefore=1\nk=\"a".to_utf8_buffer() + PackedByteArray([0xFF, 0xC0, 0x80]) + "b\"\nj=\"ok\"\n\u00e9=\"\u00e9\"\nafter=7\n[plugin.pl\u00e9]\nz=1\n".to_utf8_buffer() + PackedByteArray([0xED, 0xA0, 0x80]) + "=2\nw=3\n".to_utf8_buffer()
	var up := _root.path_join("utf8_one.cfg")
	var uw := FileAccess.open(up, FileAccess.WRITE)
	uw.store_buffer(bad)
	uw.close()
	var us := GameSettings.new()
	us.path = up
	us.load_file()
	_check(g, "invalid UTF-8 in one value costs only its entry", not FileAccess.file_exists(up + ".bad") and us.plugin_option("a", "before") == 1 and not us.has_value("plugin.a", "k") and us.plugin_option("a", "j") == "ok" and us.plugin_option("a", "\u00e9") == "\u00e9" and us.plugin_option("a", "after") == 7 and us.has_value("plugin.pl\u00e9", "z") and us.has_value("plugin.pl\u00e9", "w"))
	_check(g, "no engine error from invalid UTF-8 in a value", errors_logged() == errs)
	var many := PackedByteArray()
	many.resize(SettingsText.MAX_INVALID + 10)
	many.fill(0xFF)
	var mp := _root.path_join("utf8_many.cfg")
	var mw := FileAccess.open(mp, FileAccess.WRITE)
	mw.store_buffer("[plugin.a]\nk=1\n".to_utf8_buffer() + many)
	mw.close()
	var vp := _root.path_join("utf8_valid.cfg")  # as many bytes, all valid
	_write(vp, "[plugin.a]\nk=\"" + "\u00e9".repeat(many.size() / 2 - 1) + "\"\n")
	_check(g, "masses of invalid bytes cost no more than valid ones", HostileFiles.steps_like(
			func() -> void: SettingsText.load(mp), func() -> void: SettingsText.load(vp),
			func() -> int: return SettingsText.steps))
	var ms := GameSettings.new()
	ms.path = mp
	ms.load_file()
	_check(g, "a file of masses of invalid bytes is set aside", FileAccess.file_exists(mp + ".bad"))
	var worst := {
		"[": "[\n".repeat(3900000),
		"k=( then [": "k=(\n" + "[\n".repeat(3900000),
		"k=\" then [a": "k=\"\n" + "[a\n".repeat(2600000),
		"quoted keys": "\"k\\\"\n".repeat(1200000),
		"k=[": "k=[\n".repeat(1500000),
		"k=\"x\" y": "k=\"x\" y\n".repeat(900000),
		"k=1": "k=1\n".repeat(2000000),
		"=": "=\n".repeat(4000000),
		"spaces": "k=" + " ".repeat(7900000),
		"digits": "k=" + "1".repeat(7900000),
		"escapes": "k=\"" + "\\\\".repeat(3900000) + "\"",
		"[1,": "k=[" + "1,".repeat(3900000),
	}
	for name: String in worst:
		var text: String = worst[name]
		var started := Time.get_ticks_msec()
		var timed: Variant = SettingsText.parse("[plugin.a]\nbefore=1\n" + text + "\nafter=7\n")
		var took := Time.get_ticks_msec() - started
		_check(g, "a %d byte file of %s lines reads in %d ms" % [text.length(), name, took], timed is Dictionary and took < LIMIT_MS)
	var huge := {
		"k=1e999": "k=1e999\n".repeat(1000000),
		"k=[1e999]": "k=[1e999]\n".repeat(800000),
		"k=Vector2(1e999, 1)": "k=Vector2(1e999, 1)\n".repeat(400000),
		"k=-1e-999": "k=-1e-999\n".repeat(800000),
		"k=0.1e99999999999": "k=0.1e99999999999\n".repeat(400000),
	}
	for name: String in huge:
		var before := _warns.n
		var started := Time.get_ticks_msec()
		var hr: Variant = SettingsText.parse("[plugin.a]\nbefore=1\n" + huge[name] + "after=7\n")
		var took := Time.get_ticks_msec() - started
		var kept: bool = hr is Dictionary and not hr.get("plugin.a", {}).has("k")
		_check(g, "8 MB of %s lines read in %d ms, no warning" % [name, took], kept and took < LIMIT_MS and _warns.n == before)
	var fl: Variant = SettingsText.parse("[s]\na=inf\nb=inf_neg\nc=nan\nd=1e+300\ne=-2.5e-05\n")
	_check(g, "inf, nan and in-range exponents still read", fl is Dictionary and fl["s"].size() == 5 and is_nan(fl["s"]["c"]) and fl["s"]["d"] == 1e300)
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var doubles: Array[float] = [-3.9565286636352536e-07]
	for k in 2000:
		doubles.append(rng.randf_range(-10.0, 10.0) * pow(10.0, rng.randi_range(-12, 12)))
	var cf := ConfigFile.new()
	for k in doubles.size():
		cf.set_value("s", "v%d" % k, doubles[k])
	var cf_text := cf.encode_to_text()
	var back := ConfigFile.new()
	back.parse(cf_text)
	var full: Variant = SettingsText.parse(cf_text)
	var full_ok: bool = full is Dictionary and full.get("s", {}).size() == doubles.size()
	for k in doubles.size():
		var key := "v%d" % k
		full_ok = full_ok and full.get("s", {}).has(key) and full["s"][key] == back.get_value("s", key)
	_check(g, "full-precision doubles ConfigFile writes are kept", full_ok)
	var comp := "[s]\na=Vector2(1.0, 2.0)\nb=Color(1.0, 0.5, 0.0, 1.0)\nc=PackedFloat32Array(1.0, 2.5)\nd=Vector2(1e5, 0)\ne=Vector3(0.5, 0.25, 0.0)\nf=PackedFloat64Array(1.0, 2.0)\ng=Rect2(0.0, 0.0, 10.0, 10.0)\n"
	var cb := ConfigFile.new()
	cb.parse(comp)
	var cr: Variant = SettingsText.parse(comp)
	var comp_ok: bool = cr is Dictionary and cr.get("s", {}).size() == 7
	for key: String in ["a", "b", "c", "d", "e", "f", "g"]:
		comp_ok = comp_ok and cr.get("s", {}).has(key) and cr["s"][key] == cb.get_value("s", key)
	_check(g, "whole-number decimals inside vectors, colors and arrays are kept", comp_ok)
	var f32_whole := "[s]\na=Vector2(1.0000000000000002, 1)\nb=Vector2(1.0000000000001, 1)\nc=Vector2(5.0000000000001, 1)\n"
	var f32_back := ConfigFile.new()
	f32_back.parse(f32_whole)
	var f32_read: Variant = SettingsText.parse(f32_whole)
	var f32_ok: bool = f32_read is Dictionary and f32_read.get("s", {}).size() == 3
	for key: String in ["a", "b", "c"]:
		f32_ok = f32_ok and f32_read.get("s", {}).has(key) and f32_read["s"][key] == f32_back.get_value("s", key)
	_check(g, "float32 components that print as whole numbers are kept", f32_ok)
	var int_frac := "[s]\na=Vector2i(100000000.5, 0)\nb=PackedInt64Array(16777216.9)\nc=PackedInt32Array(3.0000001)\nd=PackedByteArray(3.0000001)\n"
	var int_read: Variant = SettingsText.parse(int_frac)
	var int_ok: bool = int_read is Dictionary and int_read.get("s", {}).is_empty()
	_check(g, "fractions of integer components are refused at any size", int_ok)
	var spelled := "[s]\na=PackedInt64Array(1e15)\nb=PackedInt64Array(9.2e18)\nc=Vector2i(-2147483648.0, 0)\n"
	var spelled_back := ConfigFile.new()
	spelled_back.parse(spelled)
	var spelled_read: Variant = SettingsText.parse(spelled)
	var spelled_ok: bool = spelled_read is Dictionary and spelled_read.get("s", {}).size() == 3
	for key: String in ["a", "b", "c"]:
		spelled_ok = spelled_ok and spelled_read.get("s", {}).has(key) and spelled_read["s"][key] == spelled_back.get_value("s", key)
	_check(g, "decimal spellings of integer components are kept", spelled_ok)
	var wide := "[s]\na=Vector2(0.30000000000000004, 1)\nb=Color(0.30000000000000004,0,0,1)\nc=PackedFloat32Array(0.30000000000000004)\nd=Rect2(0.1000000000000000055, 0, 1, 1)\ne=0.30000000000000004\nf=Quaternion(0.30000000000000004, 0, 0, 1)\n"
	var wide_back := ConfigFile.new()
	wide_back.parse(wide)
	var wide_read: Variant = SettingsText.parse(wide)
	var wide_ok: bool = wide_read is Dictionary and wide_read.get("s", {}).size() == 6
	for key: String in ["a", "b", "c", "d", "e", "f"]:
		wide_ok = wide_ok and wide_read.get("s", {}).has(key) and wide_read["s"][key] == wide_back.get_value("s", key)
	_check(g, "float32 components with more digits than float32 holds are kept", wide_ok)
	_check(g, "a scalar double is still read at full precision", wide_read is Dictionary and wide_read.get("s", {}).get("e", 0.0) == 0.30000000000000004)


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
	_check(g, "a huge .HIG reads only its first 364 bytes", HighScores.new().load(big))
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


## Sidecars with too many or repeated action names, archives whose stated
## size disagrees with the real one, and a manifest with a non-bool default_on.
func _sidecar_and_size_cases() -> void:
	var g := "replay2"
	var dir := _root.path_join("replay2")
	DirAccess.make_dir_recursive_absolute(dir)
	var rpl := dir.path_join("A.RPL")
	var names := ["[sidecar]\nformat=1\n[plugins]\nboost=\"1\"\n[actions]\nnames=PackedStringArray(%s)\n"]
	var many := PackedStringArray()
	for i in 90000:
		many.append("\"a%d\"" % i)
	var cases := {
		"90000 action names": ", ".join(many),
		"64 action names": ", ".join(many.slice(0, 64)),
		"a name twice": "\"a\", \"b\", \"a\"",
	}
	for what: String in cases:
		var f := FileAccess.open(ReplayFile.sidecar_path(rpl), FileAccess.WRITE)
		f.store_string(names[0] % cases[what])
		f.close()
		var replay := ReplayFile.new()
		replay.frames = 1410
		var errors := errors_logged()
		replay.read_sidecar(rpl)
		_check(g, "a sidecar with " + what, replay.plugins.has("?") and replay.action_names.is_empty()
				and errors_logged() == errors)
	var hostile := _root.path_join("NAMES.RPL")
	_write(ReplayFile.sidecar_path(hostile), names[0] % ", ".join(many))
	var benign := _root.path_join("KEPT.RPL")  # as many names as there are bits
	_write(ReplayFile.sidecar_path(benign), names[0] % ", ".join(many.slice(0, InputRouter.PLUGIN_BITS)))
	_check(g, "90000 action names cost no more than a full list", HostileFiles.steps_like(
			func() -> void: ReplayFile.new().read_sidecar(hostile), func() -> void: ReplayFile.new().read_sidecar(benign),
			func() -> int: return ReplayFile.steps))
	var ok := FileAccess.open(ReplayFile.sidecar_path(rpl), FileAccess.WRITE)
	ok.store_string(names[0] % ", ".join(many.slice(0, 63)))
	ok.close()
	var fine := ReplayFile.new()
	fine.frames = 2
	fine.read_sidecar(rpl)
	_check(g, "63 action names are still kept", fine.action_names.size() == 63)
	# stated size smaller than the real length, a chunk between the two
	var arc := PackedByteArray()
	arc.resize(6 + 8 + 100)
	arc.encode_u32(0, 6 + 8 + 10)
	arc.encode_u16(4, 1)
	arc.encode_u32(10, 50)
	var errors := errors_logged()
	_check(g, "an archive with a chunk past its stated end", ResFile.parse(arc) == null and errors_logged() == errors)
	arc.encode_u32(0, 6 + 8 + 100)
	arc.encode_u32(10, 500)
	_check(g, "an archive with a chunk past its real end", ResFile.parse(arc) == null and errors_logged() == errors)
	var good := ResFile.new()
	good.chunks["AAAA"] = PackedByteArray([1, 2, 3])
	var back := ResFile.parse(good.to_bytes())
	_check(g, "a valid archive is still read", back != null and back.chunks["AAAA"].size() == 3)
	for what: Variant in ["[]", "\"yes\"", "{}", "0"]:
		var cfg := dir.path_join("plugin.cfg")
		var c := FileAccess.open(cfg, FileAccess.WRITE)
		c.store_string("[plugin]\nid=\"a\"\nentry=\"a.gd\"\ndefault_on=%s\n" % what)
		c.close()
		errors = errors_logged()
		var info := PluginInfo.read(cfg, dir)
		_check(g, "default_on = " + what, info != null and errors_logged() == errors)


## Files longer than the reader's cap are never read whole: an editor track,
## the track a replay names, and a game folder file no plugin layer covers.
func _file_cap_cases() -> void:
	var g := "caps2"
	var dir := _root.path_join("caps2")
	DirAccess.make_dir_recursive_absolute(dir)
	var exact := _bytes_file(dir.path_join("EXACT.TRK"), Track.FILE_SIZE)
	var over := _bytes_file(dir.path_join("OVER.TRK"), Track.FILE_SIZE + 1)
	var huge := _bytes_file(dir.path_join("HUGE.BIN"), Pack.MAX_SIZE + 1)
	var limit := _bytes_file(dir.path_join("LIMIT.BIN"), Pack.MAX_SIZE)
	var errors := errors_logged()
	_check(g, "editor: a track-sized file is kept", not TrackEditor._oversize(exact))
	_check(g, "editor: a file one byte over is refused", TrackEditor._oversize(over))
	_check(g, "editor: a missing file is not oversize", not TrackEditor._oversize(dir.path_join("NONE.TRK")))
	_check(g, "eval: a track-sized file is read", EvalScreen.on_disk_track(exact).size() == Track.FILE_SIZE)
	_check(g, "eval: a file one byte over is absent", EvalScreen.on_disk_track(over).is_empty())
	_check(g, "GameFiles.read: a file over MAX_SIZE is empty", GameFiles.read(huge).is_empty())
	_check(g, "GameFiles.read: a file of MAX_SIZE is read", GameFiles.read(limit).size() == Pack.MAX_SIZE)
	_check(g, "no engine error was logged", errors_logged() == errors)


## Long texts from plugin.cfg: capped when read, and fitted to the label.
func _name_cases() -> void:
	var g := "names"
	var dir := _root.path_join("names")
	DirAccess.make_dir_recursive_absolute(dir)
	var big := "x".repeat(150000)
	var cfg := dir.path_join("plugin.cfg")
	var f := FileAccess.open(cfg, FileAccess.WRITE)
	f.store_string("[plugin]\nid=\"a\"\nentry=\"a.gd\"\napi=1\nname=\"%s\"\nversion=\"%s\"\ndescription=\"%s\"\n[options]\nk={\"type\":\"choice\",\"label\":\"%s\",\"choices\":[\"a\",\"b\"]}\nj={\"type\":\"choice\",\"choices\":[\"%s\",\"b\"]}\n" % [big, big, big, big, big])
	f.close()
	var errors := errors_logged()
	var info := PluginInfo.read(cfg, "x")
	_check(g, "a 150000 character name is cut", info.name.length() == PluginInfo.MAX_NAME)
	_check(g, "a 150000 character version is cut", info.version.length() == PluginInfo.MAX_VERSION)
	_check(g, "a 150000 character description is cut", info.description.length() == PluginInfo.MAX_DESCRIPTION)
	var spec := info.option_spec("k")
	_check(g, "an option label is cut", not spec.is_empty() and str(spec["label"]).length() == PluginInfo.MAX_LABEL)
	_check(g, "a choice over the limit drops its option", info.option_spec("j").is_empty())
	_check(g, "a choice keeps its full value", spec["choices"] == PackedStringArray(["a", "b"]))
	_choice_cases(dir)
	var font := GameFont.load_file(OS.get_environment("STUNTS_DIR").path_join("FONTN.FNT"))
	if font == null:
		_check(g, "FONTN.FNT loads", false)
		return
	var start := Time.get_ticks_msec()
	var shown := PluginsPage.fit(font, "y".repeat(1 << 20))
	_check(g, "fit of a 1 MB name returns", Time.get_ticks_msec() - start < LIMIT_MS)
	_check(g, "fit of a 1 MB name still fits", font.text_width(shown) <= PluginsPage.LABEL_WIDTH and shown.ends_with("..."))
	_check(g, "fit keeps a short name", PluginsPage.fit(font, "Boost 1.0") == "Boost 1.0")
	_check(g, "no engine error was logged", errors_logged() == errors)


## Choices that differ only past the label limit, and one at it.
func _choice_cases(dir: String) -> void:
	var g := "names"
	var near := "x".repeat(PluginInfo.MAX_LABEL)
	var many := []
	for i in PluginInfo.MAX_CHOICES + 5:
		many.append("c%d" % i)
	var info := PluginInfo.new()
	var twins := {"type": "choice", "choices": [near + "1", near + "2"]}
	_check(g, "choices alike up to the limit are not made equal", info.add_option("t", twins) != "" and info.option_spec("t").is_empty())
	_check(g, "a choice of the limit is kept whole", info.add_option("m", {"type": "choice", "choices": [near]}) == "" and info.option_spec("m")["choices"][0] == near)
	_check(g, "choices over the count are cut", info.add_option("n", {"type": "choice", "choices": many}) == "" and info.option_spec("n")["choices"].size() == PluginInfo.MAX_CHOICES)


## A plugin can make the native VM classes: bad layouts and a program set
## before any layout are refused.
func _native_layout_cases() -> void:
	var g := "native"
	for cls in ["NativeSound", "NativeTrack"]:
		if not ClassDB.class_exists(cls):
			continue
		var program := PackedInt32Array()
		program.resize(NativeProgram.RECORD)
		var natives := PackedStringArray()
		var fresh: Object = ClassDB.instantiate(cls)
		_check(g, cls + " program before a layout", fresh.set_program(program, natives) != "")
		for record in [0, 5, -1, NativeProgram.RECORD + 1, 1 << 40]:
			var bad := NativeProgram.layout()
			bad["record"] = record
			_check(g, "%s record %d" % [cls, record], fresh.set_layout(bad) != "")
		_check(g, cls + " program after a refused layout", fresh.set_program(program, natives) != "")
		var cases := {
			"a missing key": func(d: Dictionary) -> void: d.erase("end"),
			"a string": func(d: Dictionary) -> void: d["stack_top"] = "x",
			"a negative address": func(d: Dictionary) -> void: d["far_target"] = -4,
			"a huge segment": func(d: Dictionary) -> void: d["code_seg"] = 1 << 40,
			"a gap over the stack": func(d: Dictionary) -> void: d["interrupt_gap"] = d["stack_top"] + 1,
			"a far pointer at the top": func(d: Dictionary) -> void: d["far_target"] = 0xFFFF,
		}
		for what in cases:
			var bad := NativeProgram.layout()
			cases[what].call(bad)
			_check(g, "%s layout with %s" % [cls, what], fresh.set_layout(bad) != "")
		_check(g, cls + " program still refused", fresh.set_program(program, natives) != "")
		_check(g, cls + " takes BtoVm's layout", fresh.set_layout(NativeProgram.layout()) == "")
		_check(g, cls + " takes a program after it", fresh.set_program(program, natives) == "")


## An entry spec's "option" key never makes its callables run as another
## plugin: they run as the plugin that added the entry.
func _menu_owner_cases() -> void:
	var g := "menu owner"
	var game := _new_game()
	var host := game.plugins
	var dir := _root.path_join("menu_owner")
	var cfg := "[plugin]\nid=\"%s\"\nname=\"%s\"\nversion=\"1.0\"\napi=1\nentry=\"main.gd\"\ndefault_on=false\n"
	var main := "extends StuntsPlugin\nvar kept_menus: Object\nfunc _menus_ready(menus: MenusApi) -> void:\n\tkept_menus = menus\n"
	for id in ["menu_victim", "menu_attacker"]:
		DirAccess.make_dir_recursive_absolute(dir.path_join(id))
		_write(dir.path_join(id).path_join("plugin.cfg"), cfg % [id, id])
		_write(dir.path_join(id).path_join("main.gd"), main)
	host.discover(PackedStringArray([dir]))
	var infos := {}
	for info in host.found:
		infos[info.id] = info
	var screen := MenuScreen.new()
	var reg := Menus.new(screen, game)
	host.menus = reg
	await host.switch(infos["menu_victim"], true)
	await host.switch(infos["menu_attacker"], true)
	var menus: StuntsPlugin.MenusApi = infos["menu_attacker"].plugin.kept_menus
	var seen := []
	var spy := func() -> String:
		seen.append(PluginHost.acting)
		return "x"
	var spec := {"label": spy, "run": spy, "greyed": spy, "option": {"owner": "menu_victim"}}
	_check(g, "an entry added with an option owner", menus.add_entry("extras", "menu.evil", spec))
	var entry: Dictionary = reg.extras[-1]
	reg.entry_call(entry, "label")
	reg.entry_call(entry, "greyed")
	await reg.entry_run(entry, "run")
	_check(g, "its callables ran as the attacker", seen.size() == 3 and seen.all(func(a: String) -> bool: return a == "menu_attacker"))
	var forged := {"label": "x", "core": true, "mop": 3}
	menus.add_entry("options", "menu.forged", forged)
	var at := reg.options_buttons.find_custom(func(b: Dictionary) -> bool: return b["id"] == "menu.forged")
	var kept: Dictionary = reg.options_buttons[at] if at >= 0 else {"core": true}
	_check(g, "an entry with core and mop", not kept.has("core") and not kept.has("mop") and Menus.plugin_option(kept))
	# the startup state: _menus_ready runs before the game adds its Plugins button
	reg.options_buttons = reg.options_buttons.filter(func(b: Dictionary) -> bool: return b.get("id", "") != "plugins")
	for core_id in ["plugins", "extras"]:
		_check(g, "an entry with the game's id " + core_id, not menus.add_entry("options", core_id, {"label": "x"}))
	game.input.queue_free()
	screen.free()


const API_CFG := "[plugin]\nid=\"api_x\"\nname=\"api_x\"\nversion=\"1.0\"\napi=1\nentry=\"main.gd\"\ndefault_on=false\n"


## A plugin's calls into settings, views and files: hostile values and names.
func _plugin_api_cases() -> void:
	var g := "pluginapi"
	var dir := _root.path_join("api_plugins/api_x")
	DirAccess.make_dir_recursive_absolute(dir.path_join("sub"))
	_write(dir.path_join("plugin.cfg"), API_CFG)
	_write(dir.path_join("main.gd"), "extends StuntsPlugin\n")
	for name in ["ghost.gd", "sub/ghost.gd"]:
		_write(dir.path_join(name), "extends RefCounted\n")
	_write(dir.path_join("sub/real.txt"), "r")
	var game := _new_game()
	var host := game.plugins
	host.discover(PackedStringArray([_root.path_join("api_plugins")]))
	var info: PluginInfo = null
	for i in host.found:
		if i.id == "api_x":
			info = i
	if info == null:
		_check(g, "the test plugin is found", false)
		game.input.queue_free()
		return
	await host.switch(info, true)
	var api: StuntsPlugin = info.plugin
	var cyclic := []
	cyclic.append(cyclic)
	_check(g, "a cyclic array as a setting", not api.settings.set_value("k", cyclic))
	var deep := []
	for i in 10000:
		deep = [deep]
	_check(g, "a 10000 deep array as a setting", not api.settings.set_value("k", deep))
	var shallow := []
	for i in StuntsPlugin.SettingsApi.MAX_EQUAL_DEPTH - 1:
		shallow = [shallow]
	_check(g, "an array at the depth limit is kept", api.settings.set_value("k", shallow))
	_check(g, "an array just over the depth limit", not api.settings.set_value("k", [shallow]))
	var files: StuntsPlugin.FilesApi = info.plugin.files
	PluginHost.phantoms[dir.path_join("ghost.gd")] = true
	PluginHost.phantoms[dir.path_join("sub/ghost.gd")] = true
	for folder in ["sub", "sub/", "sub//"]:
		_check(g, "list(%s) hides a phantom" % folder, not files.list(folder).has("ghost.gd") and files.list(folder).has("real.txt"))
	_check(g, "list() hides a phantom", not files.list("").has("ghost.gd"))
	for name in ["ghost.gd", "sub/ghost.gd"]:
		_check(g, "has on phantom " + name, not files.has(name))
		_check(g, "read_bytes on phantom " + name, files.read_bytes(name).is_empty())
		_check(g, "read_text on phantom " + name, files.read_text(name) == "")
		_check(g, "load_script on phantom " + name, files.load_script(name) == null)
	PluginHost.phantoms.erase(dir.path_join("ghost.gd"))
	PluginHost.phantoms.erase(dir.path_join("sub/ghost.gd"))
	await host.switch(info, false)
	game.input.queue_free()


## A game without a window, with its input and a plugin host that keeps its
## data in a temporary folder; free game.input when done.
func _new_game() -> Game:
	var game := Game.new()
	game.settings.path = ""
	game.input = InputRouter.new(game.settings)
	root.add_child(game.input)
	game.sounds.game = game
	ViewRegistry.current = game.views
	game.plugins = PluginHost.new(game, game.settings)
	game.plugins.use_temp_data()
	game.input.host = game.plugins
	return game
