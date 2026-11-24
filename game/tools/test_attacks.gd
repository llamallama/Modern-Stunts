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
	_zip_cases()

	_sound2_cases()

	_sound3_cases()
	_refusal_cases()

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
	var stale := good.duplicate()
	stale.encode_u16(stale.size() - 22 + 20, 9)
	_check(g, "a comment longer than the file", _zip_refused(stale, "stale"))
	var enc := good.duplicate()
	enc.encode_u16(_central_at(enc, 0) + 8, 1)
	_check(g, "an encrypted entry", _zip_refused(enc, "enc"))
	_check(g, "an empty file named .zip", _zip_refused(PackedByteArray(), "empty"))
	_zip_magic_cases()
	_check(g, "a zip holding GDPC is named as such", PluginHost.zip_holds_pack(_root.path_join("gdpc.zip")))
	_check(g, "a plain zip holds no pack", not PluginHost.zip_holds_pack(_root.path_join("good.zip")))
	_pck_hostile_cases()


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
