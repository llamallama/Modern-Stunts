extends HeadlessTool
## Truncated game files and random bytes through the file readers: each must
## return within LIMIT_MS without an error; a hang's case is the last printed.

const LIMIT_MS := 10000
## Packed files of the game folder (Pack's input), and resource archives.
const PACKED := ["GAME1.P3S", "SDMAIN.PVS", "CITY.PVS", "GAME.PRE"]
const ARCHIVES := ["CARCOUN.RES", "CRED.RES"]
## A sidecar as Track.write_sidecar writes one (docs/formats.md).
const SIDECAR := "[pieces]\n\n\"0,0\"=\"boost:pad\"\n\"3,4\"=\"boost:ramp\"\n\n[plugins]\n\nboost=\"1.2\"\n\n[options]\n\nboost={\n\"strength\": 3,\n\"names\": [\"a\", \"b\"],\n\"on\": true\n}\nlist=PackedStringArray(\"x\", \"y\")\n"
const BROKEN_SIDECARS := ["[pieces", "key=Object(Node)", "key=Resource(\"res://x.tres\")", "k=\"open", "k=[1, 2",
		"k={\"a\": 1", "k=[[[1]]]", "; comment\n[s]\nk=1", "[s]\nk=1e999999x", "[s]\n=1", "[s]\nk=\"\\", "[s]\nk=[1,,2]"]

var _rng := RandomNumberGenerator.new()
var _bad := 0
var _cases := 0
var _failed := {}
## Readers that logged an error: their later cases are skipped, since one bad
## index can repeat thousands of times.
var _broken := {}


func _init() -> void:
	var dir := OS.get_environment("STUNTS_DIR")
	_rng.seed = int(OS.get_environment("SEED")) if OS.get_environment("SEED") != "" else 1
	var count := int(OS.get_environment("CASES")) if OS.get_environment("CASES") != "" else 200
	var packed: Array[PackedByteArray] = []
	for name: String in PACKED:
		var raw := FileAccess.get_file_as_bytes(dir + name)
		if raw.is_empty():
			print("cannot read %s in STUNTS_DIR" % name)
			finish(2)
			return
		packed.append(raw)
	var archives: Array[PackedByteArray] = []
	for name: String in ARCHIVES:
		archives.append(FileAccess.get_file_as_bytes(dir + name))
	for raw in packed:
		var huge := raw.duplicate()
		var at := 4 if huge[0] & 0x80 else 0  # the first pass's own 24-bit size
		huge[at + 1] = 0xFF
		huge[at + 2] = 0xFF
		huge[at + 3] = 0x0F
		_case("PackLayout", "a pass stating 1 MB", func() -> Variant: return PackLayout.unpack_with_tail(huge, 255), at == 4)
		for cut in _cuts(raw.size()):
			var part := raw.slice(0, cut)
			_case("Pack", "truncated to %d" % cut, func() -> Variant: return Pack.unpack(part), false)
			if cut >= 4:
				_case("PackLayout", "truncated to %d" % cut, func() -> Variant: return PackLayout.unpack_with_tail(part, 255), false)
			_case("ResFile", "packed, truncated to %d" % cut, func() -> Variant: return ResFile.from_bytes(part), false)
	for raw in archives:
		for cut in _cuts(raw.size()):
			var part := raw.slice(0, cut)
			_case("ResFile", "truncated to %d" % cut, func() -> Variant: return ResFile.from_bytes(part), false)
	_inner_readers(dir)
	for typed: String in ["", ".x", "../x", "..", "a/b", "a\\b", "c:x", "/x"]:
		_case("FileSelect", "save name '%s'" % typed, func() -> Variant: return true if FileSelect.name_ok(typed) else null, true)
	if not FileSelect.name_ok("MYRACE") or not FileSelect.name_ok("a.b_1"):
		print("FAIL FileSelect: a plain save name is refused")
		_bad += 1
	_seq_count_one()
	_zero_pass_header()
	_pck_cases()
	var massless := PackedByteArray()
	massless.resize(CarData.SIMD_SIZE)
	_case("CarData", "mass 0", func() -> Variant: return CarData.parse(massless), true)
	for i in count:
		var junk := _garbage()
		_case("StuntsSprite", "garbage %d" % i, func() -> Variant: return StuntsSprite.parse(junk), false)
		_case("StuntsShape", "garbage %d" % i, func() -> Variant: return StuntsShape.parse(junk), false)
		_case("WindscreenCrack", "garbage %d" % i, func() -> Variant: return WindscreenCrack.parse(junk, junk).line_count(5, 20) >= 0, false)
		_case("Pack", "garbage %d" % i, func() -> Variant: return Pack.unpack(junk), false)
		_case("PackLayout", "garbage %d" % i, func() -> Variant: return PackLayout.unpack_with_tail(junk, 255), false)
		_case("ResFile", "garbage %d" % i, func() -> Variant: return ResFile.from_bytes(junk), false)
		var text := junk.get_string_from_ascii()
		_case("SidecarText", "garbage %d" % i, func() -> Variant: return SidecarText.parse(text), false)
	if SidecarText.parse(SIDECAR) == null:
		print("FAIL SidecarText: the sample sidecar cannot be read")
		_bad += 1
	for cut in SIDECAR.length():
		var part := SIDECAR.substr(0, cut)
		_case("SidecarText", "truncated to %d" % cut, func() -> Variant: return SidecarText.parse(part), false)
	for text: String in BROKEN_SIDECARS:
		_case("SidecarText", "broken %s" % text.c_escape(), func() -> Variant: return SidecarText.parse(text), true)
	for deep: String in ["[", "{\"a\": ", "PackedStringArray("]:
		var text := "[s]\nk=" + deep.repeat(100000)
		_case("SidecarText", "%s nested 100000 deep" % deep, func() -> Variant: return SidecarText.parse(text), true)
	var escapes := "[s]\nk=\"" + "\\n".repeat(500000) + "\"\n"
	_case("SidecarText", "500000 escapes in one string", func() -> Variant: return SidecarText.parse(escapes), false)
	var strings := "[s]\nk=[" + "\"a\",".repeat(160000) + "\"a\"]\n"
	_case("SidecarText", "160000 strings", func() -> Variant: return SidecarText.parse(strings), false)
	for bad_escape: String in ["\\u-001", "\\ud800", "\\U110000", "\\u0000"]:
		var text := "[s]\nk=\"%s\"\n" % bad_escape
		_case("SidecarText", "escape %s" % bad_escape.c_escape(), func() -> Variant: return SidecarText.parse(text), true)
	_tick_bits_cases()
	_case("PluginInfo", "a script object", func() -> Variant: return SidecarText.parse("[plugin]\nname=Object(RefCounted,\"script\":Resource(\"res://x.gd\"))\n", true), true)
	_case("PluginInfo", "100000 nested [", func() -> Variant: return SidecarText.parse("[plugin]\nlayers=" + "[".repeat(100000), true), true)
	_case("PluginInfo", "a commented manifest", func() -> Variant: return SidecarText.parse("; c\n[plugin]\nid=\"a\" ; c\nlayers=[\"x\", ; c\n\"y\"]\n", true), false)
	for reader in _failed:
		print("%s: %d cases came back as failure" % [reader, _failed[reader]])
	print("%d cases, %d bad" % [_cases, _bad])
	finish(1 if _bad else 0)


## A sidecar with damaged tick bits is refused, never played with zeros.
func _tick_bits_cases() -> void:
	var path := "user://bad_bits.rpl"
	for ticks: String in ["[ticks]\ncount=3\nbits=\"!!!\"\n", "[ticks]\ncount=0\nbits=\"AAAA\"\n",
			"[ticks]\ncount=99999\nbits=\"AAAA\"\n"]:
		var f := FileAccess.open(ReplayFile.sidecar_path(path), FileAccess.WRITE)
		f.store_string("[sidecar]\nformat=1\n[plugins]\nboost=\"1\"\n" + ticks)
		f.close()
		var replay := ReplayFile.new()
		replay.frames = 3
		_case("ReplayFile", "damaged bits %s" % ticks.c_escape(), func() -> Variant:
			replay.read_sidecar(path)
			return replay, false)
		if not replay.plugins.has("?"):
			print("FAIL ReplayFile, damaged bits: not refused")
			_bad += 1
	DirAccess.remove_absolute(ReplayFile.sidecar_path(path))


## Sprite, shape, font and crack readers on truncated real chunks.
func _inner_readers(dir: String) -> void:
	var chunks := {}
	for name: String in ["SDMAIN.PVS", "GAME1.P3S"]:
		var res := ResFile.from_bytes(Pack.unpack(FileAccess.get_file_as_bytes(dir + name)))
		if res != null:
			chunks[name] = res.chunks
	for name: String in chunks:
		for id in chunks[name]:
			var raw: PackedByteArray = chunks[name][id]
			for cut in _cuts(raw.size()):
				var part := raw.slice(0, cut)
				if name == "SDMAIN.PVS":
					_case("StuntsSprite", "%s truncated to %d" % [id, cut], func() -> Variant: return StuntsSprite.parse(part), false)
				else:
					_case("StuntsShape", "%s truncated to %d" % [id, cut], func() -> Variant: return StuntsShape.parse(part), false)
			break
	var pre := ResFile.from_bytes(Pack.unpack(FileAccess.get_file_as_bytes(dir + "GAME.PRE")))
	if pre != null and pre.chunks.has("cinf") and pre.chunks.has("crak"):
		var cinf: PackedByteArray = pre.chunks["cinf"]
		for cut in _cuts(cinf.size()):
			var part := cinf.slice(0, cut)
			_case("WindscreenCrack", "cinf truncated to %d" % cut, func() -> Variant: return WindscreenCrack.parse(pre.chunks["crak"], part).line_count(30, 20) >= 0, false)
	var font := FileAccess.get_file_as_bytes(dir + "FONTN.FNT")
	for cut in _cuts(font.size()):
		var part := font.slice(0, cut)
		_case("GameFont", "truncated to %d" % cut, func() -> Variant:
			var f := GameFont.new()
			f.bytes = part
			return f if f._valid() else null, false)
	var good := GameFont.new()
	good.bytes = font
	if not good._valid():
		print("FAIL GameFont: FONTN.FNT is refused")
		_bad += 1


## The lengths a file of `size` bytes is cut to.
func _cuts(size: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for n in [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 12, 16, 24, 32, 64, size / 4, size / 2, size * 3 / 4, size - 1]:
		if n < size and not out.has(n):
			out.append(n)
	return out


## Random bytes, mostly with a packed file's lead byte and a stated size under
## 64 KiB, so a reader that works through them stays quick.
func _garbage() -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(_rng.randi_range(4, 2048))
	for i in out.size():
		out[i] = _rng.randi() & 0xFF
	var lead: int = [1, 2, 0x81, 0x82, 0x83, out[0]][_rng.randi_range(0, 5)]
	out[0] = lead
	var at := 4 if lead & 0x80 else 0
	if at + 4 <= out.size():
		if at == 4:
			out[4] = [1, 2][_rng.randi_range(0, 1)]
		out[at + 3] = 0
		out[at + 2] = 0
	return out


## A sequence count byte of 1 repeats 256 times in the asm: both decoders agree.
func _seq_count_one() -> void:
	var raw := PackedByteArray([1, 0, 2, 0, 5, 0, 0, 0, 2, 0xAA, 0xBB, 0xBB, 0x41, 0x42, 0xBB, 1])
	var plain := Pack.unpack(raw)
	var laid := PackLayout.unpack_with_tail(raw, 0)
	_cases += 1
	if plain.size() != 512 or laid.size() < 512 or laid.slice(0, 512) != plain:
		print("FAIL Pack and PackLayout differ on a sequence count byte of 1")
		_bad += 1


## A multi-pass header of 0x80 still runs one pass in both decoders.
func _zero_pass_header() -> void:
	var body := PackedByteArray([1, 0, 2, 0, 5, 0, 0, 0, 2, 0xAA, 0xBB, 0xBB, 0x41, 0x42, 0xBB, 1])
	var raw := PackedByteArray([0x80, 0, 2, 0])  # header states the 512 bytes
	raw.append_array(body)
	var plain := Pack.unpack(raw)
	var laid := PackLayout.unpack_with_tail(raw, 0)
	_cases += 1
	if plain.size() != 512 or laid.size() < 512 or laid.slice(0, 512) != plain:
		print("FAIL Pack and PackLayout differ on a 0x80 header")
		_bad += 1


func _case(reader: String, what: String, fn: Callable, must_fail: bool) -> void:
	if _broken.has(reader):
		return
	_cases += 1
	print("%s %s" % [reader, what])
	var errors := errors_logged()
	var start := Time.get_ticks_msec()
	var result: Variant = fn.call()
	var ms := Time.get_ticks_msec() - start
	if errors_logged() > errors:
		print("FAIL %s, %s: errors (above); its other cases skipped" % [reader, what])
		_broken[reader] = true
		_bad += 1
		return
	var failed: bool = result == null or (result is PackedByteArray and (result as PackedByteArray).is_empty())
	if failed:
		_failed[reader] = int(_failed.get(reader, 0)) + 1
	if ms > LIMIT_MS:
		print("FAIL %s, %s: %d ms" % [reader, what, ms])
		_bad += 1
	elif must_fail and not failed:
		print("FAIL %s, %s: read as if it were good" % [reader, what])
		_bad += 1


## A format 4 .pck cut short and with its directory pointed away.
func _pck_cases() -> void:
	var temp := DirAccess.create_temp("stunts_pck")
	var root := temp.get_current_dir()
	var src := root.path_join("a.txt")
	var w := FileAccess.open(src, FileAccess.WRITE)
	w.store_string("x")
	w.close()
	var pck := root.path_join("a.pck")
	var packer := PCKPacker.new()
	packer.pck_start(pck)
	packer.add_file("res://plugins/p/plugin.cfg", src)
	packer.flush()
	var raw := FileAccess.get_file_as_bytes(pck)
	_case("archive_files", "a whole format 4 .pck", func() -> Variant: return PluginHost.archive_files(pck), false)
	var variants := {}
	for cut in range(0, raw.size(), 7):
		variants["cut to %d" % cut] = raw.slice(0, cut)
	var far := raw.duplicate()
	far.encode_u64(32, 1 << 40)
	variants["the directory far past the end"] = far
	var many := raw.duplicate()
	many.encode_u32(many.decode_u64(32) as int, 0x7FFFFFFF)
	variants["a count of 2 billion"] = many
	for what: String in variants:
		var file := root.path_join("v.pck")
		var out := FileAccess.open(file, FileAccess.WRITE)
		out.store_buffer(variants[what])
		out.close()
		_case("archive_files", "a format 4 .pck, " + what, func() -> Variant: return PluginHost.archive_files(file), true)
	DirAccess.remove_absolute(root.path_join("v.pck"))
	DirAccess.remove_absolute(pck)
	DirAccess.remove_absolute(src)
	DirAccess.remove_absolute(root)
