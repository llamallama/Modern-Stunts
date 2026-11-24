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

	_flag_cases()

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
	pass


## Symbolic links where the game writes or removes a file.
func _link_cases() -> void:
	pass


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
