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
		"k={\"a\": 1", "k=[[[1]]]", "; comment\n[s]\nk=1", "# comment\n[s]\nk=1", "[s]\nk=1e999999x", "[s]\n=1", "[s]\nk=\"\\", "[s]\nk=[1,,2]"]

var _rng := RandomNumberGenerator.new()
var _bad := 0
var _cases := 0
var _failed := {}
## Readers that logged an error: their later cases are skipped, since one bad
## index can repeat thousands of times.
var _broken := {}


## Counts warnings the engine itself logs (not push_warning from scripts).
class EngineWarnings:
	extends Logger
	var n := 0
	var _lock := Mutex.new()

	func _log_error(_f: String, _file: String, _l: int, _c: String, _r: String,
			_e: bool, error_type: int, _b: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			_lock.lock()
			n += 1
			_lock.unlock()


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
		_cases += 1
		if not _same_prefix(raw):
			print("FAIL Pack and PackLayout differ on a game file")
			_bad += 1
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
	var linked := DirAccess.create_temp("stunts_links")
	var base := linked.get_current_dir()
	OS.execute("ln", ["-s", base.path_join("t"), base.path_join("MY.HIG")])
	_case("SafeWrite", "a high score file that is a link", func() -> Variant: return null if SafeWrite.is_link(base.path_join("MY.HIG")) else true, true)
	_case("HighScores", "writing through a link", func() -> Variant: return null if not HighScores.new().write_empty(base.path_join("MY.HIG")) else true, true)
	_case("ReplayFile", "writing through a link", func() -> Variant: return null if ReplayFile.write_file(base.path_join("MY.HIG"), {}, Track.new(), PackedByteArray(), 20, 0) != 0 else true, true)
	_sound_reader()
	_sound_driver()
	_sound_engine()
	for typed: String in ["", ".x", "../x", "..", "a/b", "a\\b", "c:x", "/x"]:
		_case("FileSelect", "save name '%s'" % typed, func() -> Variant: return true if FileSelect.name_ok(typed) else null, true)
	if not FileSelect.name_ok("MYRACE") or not FileSelect.name_ok("a.b_1"):
		print("FAIL FileSelect: a plain save name is refused")
		_bad += 1
	_refused_files(base)
	await _long_texts()
	_seq_count_one()
	_amplifier_cases()
	_zero_pass_header()
	_pck_cases()
	_zip_cases()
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
	var warns := EngineWarnings.new()
	OS.add_logger(warns)
	for text: String in ["[s]\nk=1e999999x", "[s]\nk=1e999999\n", "[s]\nk=[1e99999]\n",
			"[s]\nk=1e999\n", "[s]\nk=1E999\n", "[s]\nk=1e512\n", "[s]\nk=1e-512\n", "[s]\nk=1e-999\n",
			"[s]\nk=[1e999]\n", "[s]\nk={\"a\": 1e999}\n", "[s]\nk=0." + "0".repeat(55) + "1e700\n",
			"[s]\nk=1e309\n", "[s]\nk=0e999\n", "[s]\nk=00e999\n", "[s]\nk=-0e512\n", "[s]\nk=0e600\n", "[s]\nk=0.0e999\n", "[s]\nk=0.000e600\n", "[s]\nk=0.0000e520\n", "[s]\nk=[0e999]\n", "[s]\nk={\"a\": 0.0e700}\n", "[s]\nk=0e-999\n", "[s]\nk=0.0e-999\n", "[s]\nk=-0.0e-600\n",
			 "[s]\nk=1.8e308\n", "[s]\nk=1e511\n", "[s]\nk=" + "9".repeat(40) + "e300\n"]:
		var got: Variant = SidecarText.parse(text)
		if got is Dictionary and (got as Dictionary).has("s") and (got["s"] as Dictionary).has("k"):
			_bad += 1
			print("FAIL SidecarText: out-of-range float read in %s" % text.c_escape())
	OS.remove_logger(warns)
	_cases += 1
	if warns.n != 0:
		_bad += 1
		print("FAIL SidecarText: %d engine warnings for a huge exponent" % warns.n)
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
	_settings_cases()
	_reader2_files()
	_case("PluginInfo", "a script object", func() -> Variant: return SidecarText.parse("[plugin]\nname=Object(RefCounted,\"script\":Resource(\"res://x.gd\"))\n", true), true)
	_case("PluginInfo", "100000 nested [", func() -> Variant: return SidecarText.parse("[plugin]\nlayers=" + "[".repeat(100000), true), true)
	_case("ReplayFile", "64 action names", func() -> Variant: return _names_sidecar(64), true)
	_case("ReplayFile", "63 action names", func() -> Variant: return _names_sidecar(63), false)
	_case("ResFile", "a chunk past the stated end", func() -> Variant: return ResFile.parse(_short_size_archive()), true)
	_case("PluginInfo", "default_on = []", func() -> Variant: return _default_on_info("[]"), false)
	_case("PluginInfo", "a commented manifest", func() -> Variant: return SidecarText.parse("; c\n[plugin]\nid=\"a\" ; c\nlayers=[\"x\", ; c\n\"y\"]\n", true), false)
	_case("PluginInfo", "a manifest with # comments", func() -> Variant: return _hash_comments(), false)
	_text_cases()
	_text2_cases()
	_readers3_cases()
	for reader in _failed:
		print("%s: %d cases came back as failure" % [reader, _failed[reader]])
	print("%d cases, %d bad" % [_cases, _bad])
	finish(1 if _bad else 0)


## Pass count, far lines, huge glyphs and .HIG length.
func _readers3_cases() -> void:
	var deep := _nested_passes(127, 600000)
	_case("Pack", "127 nested passes of 600000 bytes", func() -> Variant: return Pack.unpack(deep), true)
	_case("PackLayout", "127 nested passes of 600000 bytes", func() -> Variant: return PackLayout.unpack_with_tail(deep, 0), true)
	var seq := _seq_chain(40000)
	_case("Pack", "nested sequence expansions", func() -> Variant: return Pack.unpack(seq), true)
	_case("PackLayout", "nested sequence expansions", func() -> Variant: return PackLayout.unpack_with_tail(seq, 0), true)
	var one := _plain_rle(Pack.MAX_SIZE)
	var two := _wrapped_rle(_plain_rle(Pack.MAX_SIZE - 24))
	_cases += 1
	if Pack.unpack(one).size() != Pack.MAX_SIZE or not _same_prefix(one):
		print("FAIL Pack: one plain RLE pass of 640 KB is refused")
		_bad += 1
	_cases += 1
	if Pack.unpack(two).size() != Pack.MAX_SIZE - 24 or not _same_prefix(two):
		print("FAIL Pack: two RLE passes at 640 KB are refused")
		_bad += 1
	var small := _nested_passes(5, 1000)
	_cases += 1
	if Pack.unpack(small).size() != 1000 or not _same_prefix(small):
		print("FAIL Pack: five small nested passes do not unpack")
		_bad += 1
	var crack := WindscreenCrack.new()
	for i in 1000:
		crack.lines.append(Vector4i(-30000, -30000, 30000, 29000 + i))
	crack.stages.append(1000)
	_timed("WindscreenCrack", "1000 lines from -30000 to 30000", func() -> void: crack.render(1000, 0, 200, Color.WHITE, Color.BLACK), 10000)
	_cases += 1
	if _line_pixels(-30000, -30000, 30000, 30000) != 200 or _line_pixels(-9000, 50, 9000, 60) != 320 or _line_pixels(160, -5000, 170, 5000) != 200:
		print("FAIL WindscreenCrack: a far line is not cut to the picture")
		_bad += 1
	for shape in [[100, 13, false], [33, 32, true]]:
		var screen := _screen_font(shape[0], shape[1], shape[2])
		_case("GameFont", "a %d row font with %d byte rows" % [shape[0], shape[1]], func() -> Variant: return true if screen._valid() else null, false)
	_cases += 1
	if _screen_font(33, 32, true).text_width("A") != 255:
		print("FAIL GameFont: the 255x33 glyph is not 255 pixels wide")
		_bad += 1
	for shape in [[10, 41, false], [201, 1, false]]:
		var over := _screen_font(shape[0], shape[1], shape[2])
		_case("GameFont", "a %d row font with %d byte rows" % [shape[0], shape[1]], func() -> Variant: return true if over._valid() else null, true)
	var many := PackedByteArray()
	many.resize(32767 * 8)
	for i in 32767:
		many.encode_s16(i * 8, -32768)
		many.encode_s16(i * 8 + 4, 32767)
		many.encode_s16(i * 8 + 6, 32767 - i % 5)
	var cinf := PackedByteArray([1, 0, 0, 0])
	cinf.encode_s16(2, 32767)
	var cracked := WindscreenCrack.parse(many, cinf)
	_timed("WindscreenCrack", "32767 lines across the picture", func() -> void: cracked.render(cracked.line_count(0, 20), 0, 200, Color.WHITE, Color.BLACK), 10000)
	var font := _shared_glyph_font()
	_case("GameFont", "256 glyphs sharing a 637500 byte bitmap", func() -> Variant: return true if font._valid() else null, true)
	var real := GameFont.load_file(OS.get_environment("STUNTS_DIR").path_join("FONTN.FNT"))
	_case("GameFont", "the real FONTN.FNT", func() -> Variant: return real, false)
	var dir := DirAccess.create_temp("stunts_hig")
	var base := dir.get_current_dir()
	for size in [364, 365, 5000]:
		var path := _hig_file(base, size)
		_cases += 1
		if not HighScores.new().load(path):
			print("FAIL HighScores: a %d byte .HIG is refused" % size)
			_bad += 1
	_case("HighScores", "a 363 byte .HIG", func() -> Variant: return true if HighScores.new().load(_hig_file(base, 363)) else null, true)


## One RLE pass with the sequence stage on that saves nothing.
func _plain_rle(size: int) -> PackedByteArray:
	var raw := PackedByteArray([1, size & 255, (size >> 8) & 255, size >> 16])
	raw.append_array(PackedByteArray([size & 255, (size >> 8) & 255, size >> 16, 0, 2, 0xFE, 0xFD]))
	var body := PackedByteArray()
	body.resize(size)
	for i in size:
		body[i] = i % 200
	return raw + body


## A literal RLE pass (sequence stage on) holding `inner`: two passes.
func _wrapped_rle(inner: PackedByteArray) -> PackedByteArray:
	var size := inner.size()
	var fin := inner[1] | (inner[2] << 8) | (inner[3] << 16)
	var raw := PackedByteArray([0x82, fin & 255, (fin >> 8) & 255, fin >> 16, 1, size & 255, (size >> 8) & 255, size >> 16])
	raw.append_array(PackedByteArray([size & 255, (size >> 8) & 255, size >> 16, 0, 2, 0xFC, 0xFB]))
	return raw + inner


## Nested RLE passes whose sequence stream expands about 10 KB into about
## 590 KB each, while each pass states only about 10 KB of output.
func _seq_chain(room: int) -> PackedByteArray:
	const G := 0x47
	var ds: Array[PackedByteArray] = [PackedByteArray()]
	ds[0].resize(16)
	var cs: Array[PackedByteArray] = []
	var hs: Array[PackedByteArray] = [PackedByteArray()]
	var es: Array[int] = [-1]
	var ks: Array[int] = [0]
	var work := 0
	var n := 0
	for j in range(1, 128):
		var prev: PackedByteArray = ds[j - 1]
		var used := {1: true, G: true}
		for x in prev:
			used[x] = true
		var e := -1
		for c in range(2, 256):
			if not used.has(c):
				e = c
				break
		if e < 0 or work + prev.size() > Pack.MAX_WORK:
			break
		var c_prev := prev.duplicate()
		if j > 1:
			c_prev = hs[j - 1] + cs[j - 2] + _seq_entries(es[j - 1], G, ks[j - 1])
		var k := (Pack.MAX_SIZE - room - prev.size()) / 65536
		var stream := c_prev + _seq_entries(e, G, 256 * k)
		var l := prev.size()
		var h := PackedByteArray([1, l & 255, (l >> 8) & 255, l >> 16, stream.size() & 255, (stream.size() >> 8) & 255, stream.size() >> 16, 0, 2, e, e])
		cs.append(c_prev)
		hs.append(h)
		es.append(e)
		ks.append(k)
		ds.append(h + stream)
		work += l
		n = j
	return PackedByteArray([0x80 | n, 0x00, 0x00, 0x0A]) + ds[n]


## `count` sequences of the one byte `value`; a count byte of 1 writes it once
## and repeats it 256 more times (the asm wrap).
func _seq_entries(esc: int, value: int, count: int) -> PackedByteArray:
	var out := PackedByteArray()
	for _i in count:
		out.append_array(PackedByteArray([esc, value, esc, 1]))
	return out


## A 320x200 font: `rows` rows of `row_bytes` bytes in each of 256 glyphs
## that share one bitmap, fixed or proportional.
func _screen_font(rows: int, row_bytes: int, proportional: bool) -> GameFont:
	var font := GameFont.new()
	font.bytes.resize(0x216 + 1 + rows * row_bytes)
	font.bytes[0x0C] = row_bytes
	font.bytes.encode_u16(0x0E, rows)
	font.bytes.encode_u16(0x10, row_bytes * 8)
	font.bytes[0x14] = 1 if proportional else 0
	font.bytes[0x216] = mini(row_bytes * 8, 255)
	for c in 256:
		font.bytes.encode_u16(0x16 + c * 2, 0x216)
	return font


## `depth` nested one-escape RLE passes around `size` zero bytes, with the
## 0x80 header naming `depth` passes and the final size.
func _nested_passes(depth: int, size: int) -> PackedByteArray:
	var payload := PackedByteArray()
	payload.resize(size)
	for _d in depth:
		var esc := 0
		while payload.has(esc):
			esc += 1
		var head := PackedByteArray([1, 0, 0, 0, 0, 0, 0, 0, 0x81, esc])
		head.encode_u16(1, payload.size())
		head[3] = payload.size() >> 16
		payload = head + payload
	return PackedByteArray([0x80 | depth, size & 0xFF, (size >> 8) & 0xFF, size >> 16]) + payload


## The pixels one line sets on a blank picture.
func _line_pixels(x1: int, y1: int, x2: int, y2: int) -> int:
	var img := Image.create(WindscreenCrack.WIDTH, WindscreenCrack.HEIGHT, false, Image.FORMAT_RGBA8)
	WindscreenCrack.line(img, x1, y1, x2, y2, Color.WHITE)
	var n := 0
	for y in img.get_height():
		for x in img.get_width():
			if img.get_pixel(x, y).a > 0:
				n += 1
	return n


## A font whose 256 glyphs all point at one 2500 x 255 byte bitmap.
func _shared_glyph_font() -> GameFont:
	var font := GameFont.new()
	font.bytes.resize(0x216 + 2500 * 255)
	font.bytes[0x0C] = 255
	font.bytes.encode_u16(0x0E, 2500)
	for c in 256:
		font.bytes.encode_u16(0x16 + c * 2, 0x216)
	return font


## An empty score table in `dir`, cut or padded with 0x1A to `size` bytes.
func _hig_file(dir: String, size: int) -> String:
	var path := dir.path_join("X%d.HIG" % size)
	HighScores.new().write_empty(path)
	var bytes := HighScores.read_file(path)
	bytes.resize(size)
	for i in range(HighScores.FILE_SIZE, size):
		bytes[i] = 0x1A
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()
	return path


## settings.cfg through SettingsText.load and GameSettings.
func _settings_cases() -> void:
	var good := "[sound]\nmusic=0\n[window]\nsize=Vector2i(800, 600)\n[plugin.a]\nd={\n\"k\": [1, 2],\n3: inf\n}\nc=Color(1, 0, 0, 1)\n"
	var path := "user://bad_settings.cfg"
	var broken := ["[s]\nk=Object(Node)", "[s]\nk=Resource(\"res://x.gd\")", "[s]\nk=Vector2i(1)", "[s]\nk=Vector2i(1, x)",
			"[s]\nk=Color(1, 2, 3)", "[s]\nk={Object(Node): 1}", "[s]\nk=" + "[".repeat(100000), "[s]\nk=" + "{1: ".repeat(100000),
			"[s]\nk=Vector2(" + "(".repeat(100000), "[s]\nk=&\"open", "[s]\nk=inf_x"]
	var texts: Array = [good]
	for cut in good.length():
		texts.append(good.substr(0, cut))
	texts.append_array(broken)
	for k in texts.size():
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_string(texts[k])
		f.close()
		var text: String = texts[k]
		_case("GameSettings", "settings file %d" % k, func() -> Variant:
			var s := GameSettings.new()
			s.path = path
			s.load_file()
			s.window_size()
			s.input_bindings("x")
			s.controller_bindings()
			var r: Variant = SettingsText.load(path)
			if k >= texts.size() - broken.size():
				# only the bad key goes; the file itself stays readable
				return null if r is Dictionary and not (r["s"] as Dictionary).has("k") else "read"
			return r, k >= texts.size() - broken.size())
		DirAccess.remove_absolute(path)
		for n in 5:
			DirAccess.remove_absolute(path + ".bad" + ("" if n == 0 else ".%d" % n))
	# a value the engine would log, change or follow with junk costs its key only
	var tail := "\nafter=7\n\"key with space\"=1\n\"a=b\"=3\n\u043a\u043b=\"\u044f\"\n"
	for v: String in ["Array[int]([\"x\"])", "Dictionary[int, String]({\"a\": 1})", "Array[Vector2]([1])",
			"Array[String]([1])", "Array[int]([1.5])", "Array[float]([true])", "PackedByteArray(1e999)", "1e999", "[1e999]", "Vector2(1e999, 1)", "-1e-999",
			"0e999", "00e999", "-0e512", "0e600", "0.0e999", "0.000e600", "0.0000e520", "[0e999]", "{\"a\": 0.0e700}", "0e-999", "0.0e-999", "-0.0e-600", "Vector2i(1.5, 2)", "PackedByteArray(300)", "PackedByteArray(-1)", "PackedInt32Array(9999999999)", "Vector2i(1e10, 1)", "Vector3i(2147483648, 0, 0)", "Rect2i(1.5, 0, 1, 1)", "Vector2(1e-50, 1)",
			"Vector2(1,2)Object(Node)", "\"x\" Object(Node)", "{\n\"a\": Object(Node),\n\"b\": 1\n}",
			"[1, 2", "Array[Node]([])", "Array(Object(Node))"]:
		var w := FileAccess.open(path, FileAccess.WRITE)
		w.store_string("[s]\nk=" + v + tail)
		w.close()
		_case("SettingsText", "value %s" % v.c_escape(), func() -> Variant:
			var gs := GameSettings.new()
			gs.path = path
			gs.load_file()
			var r: Variant = SettingsText.load(path)
			var kept: bool = r is Dictionary and r.has("s") and not (r["s"] as Dictionary).has("k")
			if v == "[1, 2":
				return null if kept else "read"
			kept = kept and r["s"].get("after") == 7 and r["s"].get("key with space") == 1
			kept = kept and r["s"].get("a=b") == 3 and r["s"].get("\u043a\u043b") == "\u044f"
			return null if kept and not FileAccess.file_exists(path + ".bad") else "read", true)
		DirAccess.remove_absolute(path)
		for n in 5:
			DirAccess.remove_absolute(path + ".bad" + ("" if n == 0 else ".%d" % n))
	# damage that cannot close leaves later keys; a big value stays whole
	var nums := PackedStringArray()
	for n in 120000:
		nums.append("1")
	for v: String in ["\"abc", "[1, 2", "Vector2(1, 2", "&\"x", "[" + ",".join(nums) + "]"]:
		var dw := FileAccess.open(path, FileAccess.WRITE)
		dw.store_string("[s]\nb=1\nk=" + v + "\nafter=7\n\"q k\"=2\nlast=8\n")
		dw.close()
		_case("SettingsText", "damaged or big value %s" % v.left(12).c_escape(), func() -> Variant:
			var r: Variant = SettingsText.load(path)
			var d: Dictionary = r["s"] if r is Dictionary and r.has("s") else {}
			var rest: bool = d.get("b") == 1 and d.get("after") == 7 and d.get("q k") == 2 and d.get("last") == 8
			return null if rest and d.has("k") == (v.length() > 100) else "read", true)
		DirAccess.remove_absolute(path)
	for bytes in [PackedByteArray([0xFF, 0xFE, 0x41]), PackedByteArray([0xC0, 0x80]), PackedByteArray([0xED, 0xA0, 0x80])]:
		var u := FileAccess.open(path, FileAccess.WRITE)
		u.store_buffer("[s]\nb=1\nk=\"".to_utf8_buffer() + bytes + "\"\nafter=7\n".to_utf8_buffer())
		u.close()
		_case("GameSettings", "invalid UTF-8 %s" % bytes.hex_encode(), func() -> Variant:
			var s := GameSettings.new()
			s.path = path
			s.load_file()
			var r: Variant = SettingsText.load(path)
			var d: Dictionary = r["s"] if r is Dictionary and r.has("s") else {}
			return null if d.get("b") == 1 and d.get("after") == 7 and not d.has("k") and not FileAccess.file_exists(path + ".bad") else "read", true)
		DirAccess.remove_absolute(path)
	# a string split by a newline, a rescanned escape and masses of [ lines
	var cases := {
		"split string": ["[s]\nb=1\nk=\"abc\ns=\"\nleading\"\nafter=7\n", "b", 1],
		"rescanned escape": ["[s]\nb=1\n\"k=eq\"=\n\"k\\\"q\"=3\nafter=7\n", "k\"q", 3],
		"many [ lines": ["[s]\nb=1\nk=(\n" + "[\n".repeat(300000) + "after=7\n", "b", 1],
	}
	for what: String in cases:
		var cw := FileAccess.open(path, FileAccess.WRITE)
		cw.store_string(cases[what][0])
		cw.close()
		_case("SettingsText", what, func() -> Variant:
			var r: Variant = SettingsText.load(path)
			var d: Dictionary = r["s"] if r is Dictionary and r.has("s") else {}
			return null if d.get(cases[what][1]) == cases[what][2] and d.get("after") == 7 else "read", true)
		DirAccess.remove_absolute(path)
	var ok := FileAccess.open(path, FileAccess.WRITE)
	ok.store_string(good)
	ok.close()
	if not SettingsText.load(path) is Dictionary:
		print("FAIL SidecarText: the sample settings cannot be read")
		_bad += 1
	DirAccess.remove_absolute(path)


## The second fuzz run's files: each must be refused without an error.
func _reader2_files() -> void:
	var big := PackedByteArray()
	big.resize(40)
	big.encode_u16(0, 65535)
	big.encode_u16(2, 65535)
	var palmap := PackedByteArray()
	palmap.resize(16)
	_case("StuntsSprite", "an EGA shape of 65535x65535", func() -> Variant: return StuntsSprite.parse_ega(big, palmap).pixels.size() == 0 or null, false)
	_case("StuntsSprite", "an EGA shape of 5 bytes", func() -> Variant: return StuntsSprite.parse_ega(PackedByteArray([1, 0, 1, 0, 0]), palmap), false)
	var path := "user://bad_race.rpl"
	for text: String in ["[race]\nhuman_opponent=\"x\"\n", "[race]\nhuman_opponent=[1]\n",
			"[ticks]\ncount=3\nbits=\"AAAAAAAA\"\n"]:
		var f := FileAccess.open(ReplayFile.sidecar_path(path), FileAccess.WRITE)
		f.store_string("[sidecar]\nformat=1\n[plugins]\nboost=\"1\"\n" + text)
		f.close()
		var replay := ReplayFile.new()
		replay.frames = 3
		_case("ReplayFile", "sidecar %s" % text.c_escape(), func() -> Variant:
			replay.read_sidecar(path)
			return replay if replay.plugins.has("?") else null, false)
	DirAccess.remove_absolute(ReplayFile.sidecar_path(path))
	var arc := PackedByteArray()
	arc.resize(18)
	arc.encode_u32(0, 18)
	arc.encode_u16(4, 1)
	arc.encode_u32(10, 100000)
	_case("ResFile", "a chunk offset past the end", func() -> Variant: return ResFile.parse(arc), true)
	var bomb := PackedByteArray([0x78, 0x9C])
	for i in 12500:
		bomb.append_array(PackedByteArray([2, 8, 32, 128, 0, 2, 8, 32, 128, 0]))
	bomb.append_array(PackedByteArray([1, 8, 0, 0xF7, 0xFF, 0, 0, 0, 0, 0, 0, 0, 0, 0, 8, 0, 1]))
	var junk := PackedByteArray([0x78, 0x9C, 0x05])
	junk.append_array(PackedByteArray([0xFF, 0xFF, 0xFF, 0x7F, 0x55, 0xAA, 0xFF, 0xFF, 0x00, 0xF0, 0xFF, 0xFF, 0xFF, 0xFF]))
	_case("Inflate", "a dynamic block of junk code lengths", func() -> Variant: return Inflate.run(junk, 600), true)
	_case("Inflate", "100000 empty blocks", func() -> Variant: return Inflate.run(bomb, 8), true)
	var cfg := "user://bad_info.cfg"
	for text: String in ["api=\"99999999999999999999\"\n", "api=1\n[options]\nk={\"type\":\"int\",\"min\":0,\"max\":5,\"step\":[1]}\n",
			"api=1\n[options]\nk={\"type\":\"int\",\"min\":0,\"max\":5,\"step\":\"99999999999999999999\"}\n"]:
		var f := FileAccess.open(cfg, FileAccess.WRITE)
		f.store_string("[plugin]\nid=\"p\"\nentry=\"a.gd\"\n" + text)
		f.close()
		_case("PluginInfo", "plugin.cfg %s" % text.c_escape(), func() -> Variant:
			var info := PluginInfo.read(cfg, "x")
			return null if info.problem != "" or info.option_spec("k").is_empty() and text.contains("[options]") else info, false)
	var long := FileAccess.open(cfg, FileAccess.WRITE)
	long.store_string("[plugin]\nid=\"p\"\nentry=\"a.gd\"\nname=\"%s\"\n" % "x".repeat(900000))
	long.close()
	_case("PluginInfo", "a 900000 character name", func() -> Variant:
		var info := PluginInfo.read(cfg, "x")
		return null if info.name.length() > PluginInfo.MAX_NAME else info, false)
	DirAccess.remove_absolute(cfg)
	_case("SidecarText", "a 25 digit integer", func() -> Variant: return SidecarText.parse("[s]\nk=9999999999999999999999999\n"), true)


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


## Files that expand far past their size, and a full-size real sidecar.
func _amplifier_cases() -> void:
	var body := PackedByteArray()
	for _i in 500:
		body.append(0xBB)
		for _k in 200:
			body.append(0x41)
		body.append(0xBB)
		body.append(1)
	var raw := PackedByteArray([1, 0xFF, 0xFF, 0x09, body.size() & 0xFF, (body.size() >> 8) & 0xFF, body.size() >> 16, 0, 2, 0xAA, 0xBB])
	raw.append_array(body)
	_case("Pack", "500 sequences repeated 256 times", func() -> Variant: return Pack.unpack(raw), true)
	_case("PackLayout", "500 sequences repeated 256 times", func() -> Variant: return PackLayout.unpack_with_tail(raw, 0), true)
	var res := PackedByteArray()
	res.resize(6 + 2000 * 8 + 200000)
	res.encode_u32(0, res.size())
	res.encode_u16(4, 2000)
	for i in 2000:
		res.encode_u32(6 + i * 4, 0x30303030 + (i % 10) + ((i / 10) % 10 << 8) + ((i / 100) % 10 << 16) + ((i / 1000) << 24))
	_case("ResFile", "2000 chunks at one offset", func() -> Variant: return ResFile.from_bytes(res), true)
	var wide := "[s]\n" + "".join(PackedStringArray(range(150000).map(func(i: int) -> String: return "k%d={}\n" % i)))
	_case("SidecarText", "150000 empty entries", func() -> Variant: return SidecarText.parse(wide), true)
	var tiles := PackedStringArray()
	for i in 900:
		tiles.append("{\"plugin\": \"boost\", \"piece\": \"pad\", \"col\": %d, \"row\": %d}" % [i % 30, i / 30])
	var full := "[trx]\nformat=2\n[pieces]\ntiles=[" + ", ".join(tiles) + "]\n"
	_case("SidecarText", "a full 30x30 track of pieces", func() -> Variant: return SidecarText.parse(full), false)
	var path := "user://wide.TRX"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("[s]\nk=\"" + "a".repeat(0x800001) + "\"\n")
	f.close()
	_case("SidecarText", "a valid file over 8 MB", func() -> Variant: return SidecarText.load_file(path), true)
	f = FileAccess.open(path, FileAccess.WRITE)
	f.store_string("[s]\nk=\"" + "a".repeat(0x7FF000) + "\"\n")
	f.close()
	_case("SidecarText", "a valid file just under 8 MB", func() -> Variant: return SidecarText.load_file(path), false)
	DirAccess.remove_absolute(path)
	_written_track_sidecar()
	var empties := PackedByteArray()
	for _i in 100000:
		empties.append_array(PackedByteArray([0xBB, 0xBB, 1]))
	var empty_seq := PackedByteArray([1, 0xFF, 0xFF, 0x09, empties.size() & 0xFF, (empties.size() >> 8) & 0xFF, empties.size() >> 16, 0, 2, 0xAA, 0xBB])
	empty_seq.append_array(empties)
	_timed("Pack", "100000 empty sequences", func() -> Variant: return Pack.unpack(empty_seq))
	_timed("PackLayout", "100000 empty sequences", func() -> Variant: return PackLayout.unpack_with_tail(empty_seq, 0))


## A full 30x30 track's sidecar, written by Track, reads back whole.
func _written_track_sidecar() -> void:
	var t := Track.new()
	t.plugins = {"boost": "1.0"}
	for i in 900:
		t.pieces.append({"plugin": "boost", "piece": "pad", "col": i % 30, "row": i / 30})
	var path := "user://full.TRK"
	var err := t.write_sidecar(path)
	var back := Track.new()
	back.read_sidecar(path)
	_cases += 1
	if err != OK or back.pieces.size() != 900 or back.sidecar_problem != "":
		print("FAIL Track: a written full 30x30 sidecar does not read back")
		_bad += 1
	DirAccess.remove_absolute(t.sidecar_path(path))


## Must return within `limit_ms` whatever it returns.
func _timed(reader: String, what: String, fn: Callable, limit_ms := 1000) -> void:
	_cases += 1
	var start := Time.get_ticks_msec()
	fn.call()
	if Time.get_ticks_msec() - start > limit_ms:
		print("FAIL %s, %s: over %d ms" % [reader, what, limit_ms])
		_bad += 1


## True when PackLayout's output starts with the bytes Pack unpacks.
func _same_prefix(raw: PackedByteArray) -> bool:
	var plain := Pack.unpack(raw)
	var laid := PackLayout.unpack_with_tail(raw, 0)
	return not plain.is_empty() and laid.size() >= plain.size() and laid.slice(0, plain.size()) == plain


## A sequence count byte of 1 repeats 256 times in the asm: both decoders agree.
func _seq_count_one() -> void:
	var raw := PackedByteArray([1, 0, 2, 0, 5, 0, 0, 0, 2, 0xAA, 0xBB, 0xBB, 0x41, 0x42, 0xBB, 1])
	var plain := Pack.unpack(raw)
	var laid := PackLayout.unpack_with_tail(raw, 0)
	_cases += 1
	if plain.size() != 512 or laid.size() < 512 or laid.slice(0, 512) != plain:
		print("FAIL Pack and PackLayout differ on a sequence count byte of 1")
		_bad += 1


## Sound.read_file: a sparse song and voice file over the sound memory.
func _sound_reader() -> void:
	var temp := DirAccess.create_temp("stunts_bad_sound")
	var dir := temp.get_current_dir()
	for name in ["HUGE.KMS", "HUGE.VCE"]:
		var f := FileAccess.open(dir.path_join(name), FileAccess.WRITE)
		f.seek(BtoVm.SOUND_MEMORY * 4)
		f.store_8(1)
		f.close()
	var sound := Sound.new(dir)
	for name in ["HUGE.KMS", "HUGE.VCE"]:
		_case("Sound", "%s over the sound memory" % name, func() -> Variant: return sound._read_file(name, false), true)
	for name in ["HUGE.KMS", "HUGE.VCE"]:
		DirAccess.remove_absolute(dir.path_join(name))


## A song or voice file that sends the driver out of its memory: it stops
## with a warning, and the case logs no engine error.
func _sound_driver() -> void:
	var data := OS.get_environment("STUNTS_DIR")
	var temp := DirAccess.create_temp("stunts_bad_sound2")
	var dir := temp.get_current_dir()
	var files := ["AD15.DRV", "ADSKIDMS.VCE", "SKIDSLCT.KMS"]
	for name in files:
		var f := FileAccess.open(dir.path_join(name), FileAccess.WRITE)
		f.store_buffer(FileAccess.get_file_as_bytes(data.path_join(name)))
		f.close()
	for hostile in [["SKIDSLCT.KMS", 100, 255], ["ADSKIDMS.VCE", 100, 255]]:
		var path := dir.path_join(hostile[0])
		var bad := FileAccess.get_file_as_bytes(path)
		for i in range(int(hostile[1]), bad.size()):
			bad[i] = int(hostile[2])
		var w := FileAccess.open(path, FileAccess.WRITE)
		w.store_buffer(bad)
		w.close()
		_case("Sound", "%s filled with 255 from 100" % hostile[0], func() -> Variant: return _play_song_in(dir), false)
		var r := FileAccess.open(path, FileAccess.WRITE)
		r.store_buffer(FileAccess.get_file_as_bytes(data.path_join(hostile[0])))
		r.close()
	for name in files:
		DirAccess.remove_absolute(dir.path_join(name))


## Engine files with no chunk, and a song cut short: each machine stops the
## driver with a warning, no engine error, within the time limit.
func _sound_engine() -> void:
	var data := OS.get_environment("STUNTS_DIR")
	var temp := DirAccess.create_temp("stunts_bad_sound3")
	var dir := temp.get_current_dir()
	var files := ["AD15.DRV", "ADENG1.VCE", "GEENG.SFX", "ADSKIDMS.VCE", "SKIDVICT.KMS"]
	for name in files:
		var f := FileAccess.open(dir.path_join(name), FileAccess.WRITE)
		f.store_buffer(FileAccess.get_file_as_bytes(data.path_join(name)))
		f.close()
	var kinds: Array[String] = [Sound.GD]
	if ClassDB.class_exists("NativeSound"):
		kinds.append(Sound.NATIVE)
	for kind in kinds:
		for hostile in [["ADENG1.VCE", 0], ["GEENG.SFX", 0], ["SKIDVICT.KMS", 2344]]:
			var path := dir.path_join(hostile[0])
			var good := FileAccess.get_file_as_bytes(data.path_join(hostile[0]))
			var w := FileAccess.open(path, FileAccess.WRITE)
			w.store_buffer(good.slice(0, int(hostile[1])))
			w.close()
			# the script VM spends close to 10 s at the step cap; a stall never ends
			_case("Sound", "%s %s cut to %d bytes" % [kind, hostile[0], hostile[1]], func() -> Variant: return _engine_in(dir, kind), false, 30000)
			var r := FileAccess.open(path, FileAccess.WRITE)
			r.store_buffer(good)
			r.close()
	for name in files:
		DirAccess.remove_absolute(dir.path_join(name))


func _engine_in(dir: String, kind: String) -> bool:
	var sound := Sound.new(dir, kind)
	sound._call("load_voice_file", [sound._sym("aEng1")])
	var voice := [sound._m.reg(0), sound._m.reg(2)]
	sound._call("load_sfx_file", [sound._sym("aEng")])
	var sfx := [sound._m.reg(0), sound._m.reg(2)]
	sound._call("audio_add_driver_timer", [])
	sound._call("audio_init_engine", [0x21, sound._sym("unk_3E7FC"), 0, voice[0], voice[1], sfx[0], sfx[1]])
	sound.play_song("skidvict", "skidms", "VICT")
	for tick in 20:
		sound.render(500)
	return sound._m.stopped()


func _play_song_in(dir: String) -> bool:
	var sound := Sound.new(dir)
	sound.play_song("skidslct", "ADSKIDMS.VCE", "SLCT")
	for tick in 20:
		sound.render(500)
	return sound._m.stopped()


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


func _case(reader: String, what: String, fn: Callable, must_fail: bool, limit_ms := LIMIT_MS) -> void:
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
	if ms > limit_ms:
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
	var odd := root.path_join("odd.pck")
	for name in ["res://res://plugins/p/plugin.cfg", "plugins/q:/plugin.cfg"]:
		var op := PCKPacker.new()
		op.pck_start(odd)
		op.add_file(name, src)
		op.flush()
		_case("archive_files", "a .pck naming " + name, func() -> Variant: return PluginHost.archive_files(odd), true)
		DirAccess.remove_absolute(odd)
	var variants := {}
	for cut in range(0, raw.size(), 7):
		variants["cut to %d" % cut] = raw.slice(0, cut)
	var far := raw.duplicate()
	far.encode_u64(32, 1 << 40)
	variants["the directory far past the end"] = far
	for field: Array in [["engine 9.0", 8, 9], ["engine 4.99", 12, 99], ["the sparse flag", 20, 4],
			["pack format 2", 4, 2], ["pack format 3", 4, 3], ["pack format 5", 4, 5]]:
		var changed := raw.duplicate()
		changed.encode_u32(field[1], field[2])
		variants[field[0]] = changed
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


func all_in(got: PackedStringArray, want: PackedStringArray) -> bool:
	for name in want:
		if not got.has(name):
			return false
	return true


## A .zip cut at every step and with bytes of its directory flipped.
func _zip_cases() -> void:
	var temp := DirAccess.create_temp("stunts_zip")
	var root := temp.get_current_dir()
	var zip := root.path_join("a.zip")
	var packer := ZIPPacker.new()
	packer.open(zip)
	packer.set_compression_level(0)
	for name: String in ["plugins/p/plugin.cfg", "plugins/p/a.txt"]:
		packer.start_file(name)
		packer.write_file("data".to_utf8_buffer())
		packer.close_file()
	packer.close()
	var raw := FileAccess.get_file_as_bytes(zip)
	_case("archive_files", "a whole .zip", func() -> Variant: return PluginHost.archive_files(zip), false)
	var tails := {"a newline": "\n".to_ascii_buffer(), "CRLF": "\r\n".to_ascii_buffer(), "512 zero bytes": PackedByteArray()}
	tails["512 zero bytes"].resize(512)
	var padded := root.path_join("t.zip")
	for what: String in tails:
		var tf := FileAccess.open(padded, FileAccess.WRITE)
		tf.store_buffer(raw + tails[what])
		tf.close()
		_case("archive_files", "a .zip with " + what + " after it", func() -> Variant: return PluginHost.archive_files(padded), false)
		var listed: Variant = PluginHost.archive_files(padded)
		var want := PackedStringArray(["plugins/p/", "plugins/p/plugin.cfg", "plugins/p/a.txt"])
		if listed == null or (listed as PackedStringArray).size() != 3 or not all_in(listed, want):
			print("FAIL archive_files, a .zip with %s after it: entries %s" % [what, listed])
			_bad += 1
		elif not ProjectSettings.load_resource_pack(padded, false):
			print("FAIL archive_files, a .zip with %s after it: not mounted" % what)
			_bad += 1
	DirAccess.remove_absolute(padded)
	var variants := {}
	for cut in range(0, raw.size() - 1, 5):
		variants["cut to %d" % cut] = raw.slice(0, cut)
	var directory := raw.decode_u32(raw.size() - 22 + 16)
	for at in range(directory, raw.size() - 22, 3):
		var flipped := raw.duplicate()
		flipped[at] ^= 0xFF
		variants["byte %d flipped" % at] = flipped
	var file := root.path_join("v.zip")
	for what: String in variants:
		var out := FileAccess.open(file, FileAccess.WRITE)
		out.store_buffer(variants[what])
		out.close()
		_case("archive_files", "a .zip, " + what, func() -> Variant: return PluginHost.archive_files(file), what.begins_with("cut"))
	var magic := raw.duplicate()
	magic.encode_u32(raw.find(0x64, 30), PluginHost.PCK_MAGIC)  # in "data"
	var out2 := FileAccess.open(file, FileAccess.WRITE)
	out2.store_buffer(magic)
	out2.close()
	_case("archive_files", "a .zip, GDPC inside an entry", func() -> Variant: return PluginHost.archive_files(file), true)
	_case("zip_holds_pack", "a .zip, GDPC inside an entry", func() -> Variant: return true if PluginHost.zip_holds_pack(file) else null, false)
	DirAccess.remove_absolute(file)
	DirAccess.remove_absolute(zip)
	for odd in ["res://plugins/p/plugin.cfg", "plugins/p/../p/plugin.cfg", "plugins/q:/plugin.cfg", "/plugins/p/plugin.cfg"]:
		var bent := root.path_join("bent.zip")
		var bp := ZIPPacker.new()
		bp.open(bent)
		bp.start_file(odd)
		bp.write_file("data".to_utf8_buffer())
		bp.close_file()
		bp.close()
		_case("archive_files", "a .zip naming " + odd, func() -> Variant: return PluginHost.archive_files(bent), true)
		DirAccess.remove_absolute(bent)
	DirAccess.remove_absolute(root)
	_zip_folder_case()
	_plugin_path_cases()


## A zipped plugin's data folder with a chunk folder: listed, read, no error.
func _zip_folder_case() -> void:
	var temp := DirAccess.create_temp("stunts_zipf")
	var dir := temp.get_current_dir()
	var zip := dir.path_join("f.zip")
	var packer := ZIPPacker.new()
	packer.open(zip)
	for name in ["plugins/zb/plugin.cfg", "plugins/zb/data/SUB.RES/a.bin", "plugins/zb/data/ONE.BIN"]:
		packer.start_file(name)
		if not name.ends_with("/"):
			packer.write_file("data".to_utf8_buffer())
		packer.close_file()
	packer.close()
	var listing: Variant = PluginHost.archive_files(zip)
	_case("archive_files", "a zip with folder entries", func() -> Variant: return listing, false)
	if listing == null or not ProjectSettings.load_resource_pack(zip, false):
		return
	for path in PluginHost.archive_phantoms(listing):
		PluginHost.phantoms[path] = true
	var info := PluginInfo.new()
	info.id = "zb"
	_case("add_folder", "a mounted zip's data folder", func() -> Variant:
		var n := GameFiles.add_folder(info, "res://plugins/zb/data", true)
		var out := PackedByteArray()
		for f in PluginHost.files_at("res://plugins/zb/data"):
			out.append_array(FileAccess.get_file_as_bytes("res://plugins/zb/data/" + f))
		for f in PluginHost.files_at("res://plugins/zb/data/SUB.RES"):
			out.append_array(FileAccess.get_file_as_bytes("res://plugins/zb/data/SUB.RES/" + f))
		GameFiles.clear_plugins()
		return out if n == 2 and out.size() == 8 else null, false)
	_case("add_folder", "the plugin folder itself", func() -> Variant:
		var a := GameFiles.add_folder(info, "res://plugins/zb", true)
		var b := GameFiles.add_folder(info, "res://plugins/zb/.", true)
		GameFiles.clear_plugins()
		return a if a == 2 and b == 2 else null, false)


## Readers of plugin paths given a phantom, a folder or an unclean path.
func _plugin_path_cases() -> void:
	var temp := DirAccess.create_temp("stunts_ppath")
	var dir := temp.get_current_dir()
	var zip := dir.path_join("p.zip")
	var packer := ZIPPacker.new()
	packer.open(zip)
	for name in ["plugins/zp/plugin.cfg", "plugins/zp/main.gd/"]:
		packer.start_file(name)
		if not name.ends_with("/"):
			packer.write_file("data".to_utf8_buffer())
		packer.close_file()
	packer.close()
	var listing: Variant = PluginHost.archive_files(zip)
	if listing == null or not ProjectSettings.load_resource_pack(zip, false):
		return
	for path in PluginHost.archive_phantoms(listing):
		PluginHost.phantoms[path] = true
	_case("PluginHost", "plugin_file_exists of a phantom", func() -> Variant: return true if PluginHost.plugin_file_exists("res://plugins/zp/main.gd") else null, true)
	_case("PluginHost", "plugin_file_exists of a dot path", func() -> Variant: return true if PluginHost.plugin_file_exists("res://plugins/zp/./plugin.cfg") else null, false)
	_case("PluginHost", "plugin_file_exists of a doubled slash", func() -> Variant: return true if PluginHost.plugin_file_exists("res://plugins/zp//plugin.cfg") else null, false)
	_case("StuntsPlugin", "read_bytes of a phantom", func() -> Variant: return StuntsPlugin.new().read_bytes("res://plugins/zp/main.gd"), true)
	_case("StuntsPlugin", "read_bytes of a dot path", func() -> Variant: return StuntsPlugin.new().read_bytes("res://plugins/zp/./plugin.cfg"), false)
	var cfg := dir.path_join("plugin.cfg")
	var w := FileAccess.open(cfg, FileAccess.WRITE)
	w.store_string("[plugin]\nid=\"zp\"\nentry=\"m.gd\"\napi=1\ndata=[\"./data\"]\n")
	w.close()
	_case("PluginInfo", "a data folder with a dot part", func() -> Variant: return null if PluginInfo.read(cfg, dir).problem != "" else true, true)
	_case("PluginHost", "archive_problem of a lone folder entry", func() -> Variant: return null if PluginHost.archive_problem(listing) != "" else true, false)
	_case("PluginHost", "archive_problem of a root x.gd", func() -> Variant: return null if PluginHost.archive_problem(PackedStringArray(["plugins/zp/plugin.cfg", "x.gd"])) != "" else true, true)
	_case("PluginHost", "archive_problem of a root LICENSE.gd", func() -> Variant: return null if PluginHost.archive_problem(PackedStringArray(["plugins/zp/plugin.cfg", "LICENSE.gd"])) != "" else true, true)


## Readers given a file of the wrong size or text: a failure and no error.
func _refused_files(base: String) -> void:
	var big := base.path_join("BIG")
	OS.execute("truncate", ["-s", "300M", big])
	var short := base.path_join("SHORT")
	var f := FileAccess.open(short, FileAccess.WRITE)
	f.store_buffer(PackedByteArray([1, 2, 3]))
	f.close()
	for path: String in [big, short, base.path_join("NONE")]:
		var name := path.get_file()
		_case("Track", "load_file of %s" % name, func() -> Variant: return Track.load_file(path), true)
		_case("ReplayFile", "load_file of %s" % name, func() -> Variant: return ReplayFile.load_file(path), true)
		_case("ResFile", "load_file of %s" % name, func() -> Variant: return ResFile.load_file(path), true)
		_case("HighScores", "load of %s" % name, func() -> Variant: return true if HighScores.new().load(path) else null, path == short or path.ends_with("NONE"))
		_case("GameFiles", "read of %s" % name, func() -> Variant: return GameFiles.read(path), path == big)
		_case("EvalScreen", "on_disk_track of %s" % name, func() -> Variant: return EvalScreen.on_disk_track(path), path == big)
		_case("GameFont", "load_file of %s" % name, func() -> Variant: return GameFont.load_file(path), true)
		_case("TrackEditor", "_oversize of %s" % name, func() -> Variant: return true if not TrackEditor._oversize(path) else null, path == big)
		if path != short:
			_case("SidecarText", "load_file of %s" % name, func() -> Variant: return SidecarText.load_file(path), true)
	var bad := FileAccess.open(base.path_join("BAD.TRX"), FileAccess.WRITE)
	bad.store_buffer(PackedByteArray([0x5B, 0xFF, 0xFE, 0x5D]))
	bad.close()
	_case("SidecarText", "load_file of invalid UTF-8", func() -> Variant: return SidecarText.load_file(base.path_join("BAD.TRX")), true)
	DirAccess.remove_absolute(big)


## The replay whose sidecar lists `count` action names; null when refused.
func _names_sidecar(count: int) -> Variant:
	var path := "user://bad_names.rpl"
	var list := PackedStringArray()
	for i in count:
		list.append("\"a%d\"" % i)
	var f := FileAccess.open(ReplayFile.sidecar_path(path), FileAccess.WRITE)
	f.store_string("[sidecar]\nformat=1\n[actions]\nnames=PackedStringArray(%s)\n" % ", ".join(list))
	f.close()
	var replay := ReplayFile.new()
	replay.read_sidecar(path)
	DirAccess.remove_absolute(ReplayFile.sidecar_path(path))
	return null if replay.action_names.is_empty() else replay


## An archive stating less than its real length with a chunk past that end.
func _short_size_archive() -> PackedByteArray:
	var arc := PackedByteArray()
	arc.resize(114)
	arc.encode_u32(0, 24)
	arc.encode_u16(4, 1)
	arc.encode_u32(10, 50)
	return arc


func _default_on_info(value: String) -> Variant:
	return _info_of("default_on=%s\n" % value)


## plugin.cfg's [plugin] section with `body` after id and entry, read.
func _info_of(body: String, tail := "") -> Variant:
	var path := "user://bad_cfg/plugin.cfg"
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("[plugin]\nid=\"a\"\nentry=\"a.gd\"\napi=1\n%s%s" % [body, tail])
	f.close()
	var info := PluginInfo.read(path, "user://bad_cfg")
	DirAccess.remove_absolute(path)
	return info


## A 640 KB text through the opponent wrap, the description lines, a dialog and
## a plugin.cfg choice list: each returns within LIMIT_MS.
func _long_texts() -> void:
	var font := GameFont.load_file(OS.get_environment("STUNTS_DIR").path_join("FONTN.FNT"))
	var word := "w".repeat(Pack.MAX_SIZE)
	_case("EvalScreen", "a 640000 character opponent word", func() -> Variant: return EvalScreen.wrap_words([word, word, word], font, 200), false)
	_case("Menus", "a 640000 character description", func() -> Variant: return Menus.bracket_lines("x]".repeat(Pack.MAX_SIZE / 2)), false)
	var start := Time.get_ticks_msec()
	await _dialog_of(font, word)
	_cases += 1
	if Time.get_ticks_msec() - start > LIMIT_MS:
		print("FAIL Dialog, a 640000 character line: %d ms" % (Time.get_ticks_msec() - start))
		_bad += 1
	_case("PluginInfo", "2000 choices and a 640000 character one", func() -> Variant: return _choices_of(word), true)


func _dialog_of(font: GameFont, text: String) -> int:
	var screen := MenuScreen.new()
	screen.font = font
	screen.input = InputRouter.new()
	var shown := await Dialog.show(screen, 0, false, text, -1, -1, Dialog.BORDER_COLOUR)
	screen.input.free()
	screen.free()
	return shown


## null when the long choice is refused, as it must be.
func _choices_of(word: String) -> Variant:
	var choices := []
	for i in 2000:
		choices.append("c%d" % i)
	var info := PluginInfo.new()
	info.add_option("a", {"type": "choice", "choices": choices})
	return null if info.add_option("b", {"type": "choice", "choices": [word]}) != "" else true


## A manifest with # comments, as ConfigFile writes them; null unless every
## value survives and a # inside a string stays.
func _hash_comments() -> Variant:
	var cfg: Variant = SidecarText.parse("# c\n[plugin]\nid=\"a\" # c\nname=\"#1\"\nlayers=[\"x\", # c\n\"y\"]\n", true)
	if cfg == null or SidecarText.value(cfg, "plugin", "name", "") != "#1" or SidecarText.value(cfg, "plugin", "layers", []) != ["x", "y"]:
		return null
	return cfg


func _expect(what: String, ok: bool) -> void:
	_cases += 1
	if not ok:
		print("FAIL %s" % what)
		_bad += 1


## Trailing commas, bad NodePaths, U+FFFD in valid text, a Latin-1 manifest.
func _text_cases() -> void:
	var uni: Variant = SidecarText.parse("[\u00e9]\n\u00e9=1\n")
	_expect("a bare non-ASCII key and section load", uni is Dictionary and uni["\u00e9"] == {"\u00e9": 1})
	_expect("a bare DEL key stays refused", SidecarText.parse("[s]\n\u007fk=1\n") == null)
	var pinfo: Variant = _info_of("\u00e9=1\n", "[\u00e9]\nk=2\n")
	_expect("plugin.cfg with a non-ASCII key and section loads", pinfo.problem == "")
	for want: String in ["a/", "./a", "a//", "a/./"]:
		pinfo = _info_of("data=[\"%s\"]\ndata_below=[\"%s\"]\n" % [want, want])
		_expect("data folder %s loads as a" % want, pinfo.problem == "" and pinfo.data == PackedStringArray(["a"]) and pinfo.data_below == PackedStringArray(["a"]))
	for here: String in [".", "./", "a/..", "./a/..", "a/../"]:
		pinfo = _info_of("data=[\"%s\"]\ndata_below=[\"%s\"]\n" % [here, here])
		_expect("data folder %s is the plugin folder" % here, pinfo.problem == "" and pinfo.data == PackedStringArray(["."]) and pinfo.data_below == PackedStringArray(["."]))
	pinfo = _info_of("data=[\"a/../b\"]\n")
	_expect("data folder a/../b loads as b", pinfo.problem == "" and pinfo.data == PackedStringArray(["b"]))
	for bad: String in ["../a", "/", "/a", "res://a", "a\\\\b", "", "a/../..", "..", "../"]:
		pinfo = _info_of("data=[\"%s\"]\n" % bad)
		_expect("data folder %s stays refused" % bad.c_escape(), pinfo.problem != "")
	var one: Variant = SidecarText.parse("[a]\nl=[1, 2,]\n", true)
	_expect("one-line array trailing comma", SidecarText.value(one, "a", "l") == [1, 2])
	var many: Variant = SidecarText.parse("[a]\nl=[\n1,\n2,\n]\nd={\n\"k\": 1,\n\"j\": 2,\n}\n", true)
	_expect("multi-line array trailing comma", SidecarText.value(many, "a", "l") == [1, 2])
	_expect("multi-line dictionary trailing comma", SidecarText.value(many, "a", "d") == {"k": 1, "j": 2})
	_expect("a bare comma stays refused", SidecarText.parse("[a]\nl=[,]\n", true) == null)
	var errors := errors_logged()
	var paths: Variant = SettingsText.parse("[s]\nbad=NodePath(\":::\")\nbad2=NodePath(\"a::b\")\nok=NodePath(\"a/b:c\")\nafter=7\n")
	_expect("malformed NodePath costs only its value", paths is Dictionary and paths["s"] == {"ok": NodePath("a/b:c"), "after": 7})
	_expect("malformed NodePath logs no engine error", errors_logged() == errors)
	var sym := "\uFFFD"
	var good: Variant = SettingsText.parse("[s]\nk=\"a%sb\"\n\"k%s\"=1\n[t%s]\nz=2\n" % [sym, sym, sym])
	_expect("U+FFFD string and key survive", good is Dictionary and good["s"] == {"k": "a" + sym + "b", "k" + sym: 1} and good.has("t" + sym))
	var path := "user://bad_fffd.cfg"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer("[s]\nok=\"a\"\nv=\"\uFFFD\"\nbad=\"".to_utf8_buffer() + PackedByteArray([0xFF]) + "\"\nlast=1\n".to_utf8_buffer())
	f.close()
	var file: Variant = SettingsText.load(path)
	DirAccess.remove_absolute(path)
	_expect("file: U+FFFD kept, invalid byte drops its entry", file is Dictionary and file["s"] == {"ok": "a", "v": sym, "last": 1})
	var cfg := "user://bad_cfg2/plugin.cfg"
	DirAccess.make_dir_recursive_absolute(cfg.get_base_dir())
	f = FileAccess.open(cfg, FileAccess.WRITE)
	f.store_buffer("[plugin]\nid=\"a\"\nname=\"caf".to_utf8_buffer() + PackedByteArray([0xE9]) + "\"\n".to_utf8_buffer())
	f.close()
	var info := PluginInfo.read(cfg, "user://bad_cfg2")
	DirAccess.remove_absolute(cfg)
	_expect("Latin-1 plugin.cfg problem text", info.problem == "plugin.cfg is not UTF-8")
	var six := "[s]\nk=\"".to_utf8_buffer()
	for code in SettingsText.BAD_CHARS:
		six.append_array(char(code).to_utf8_buffer())
	six.append_array("\"\nb=\"".to_utf8_buffer() + PackedByteArray([0xFF]) + "\"\n".to_utf8_buffer())
	path = "user://bad_six.cfg"
	f = FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(six)
	f.close()
	var all_six: Variant = SettingsText.load(path)
	DirAccess.remove_absolute(path)
	_expect("all six stand-ins plus an invalid byte: unreadable", all_six == null)
	_expect("all six stand-ins in valid text alone read", SettingsText.parse("[s]\nk=1\n" + "".join(SettingsText.BAD_CHARS.map(func(c): return char(c)))) is Dictionary)


## PackedStringArray trailing commas, a NUL in plugin.cfg and the sidecars,
## and the escapes settings.cfg strings are written with.
func _text2_cases() -> void:
	for t: String in ["PackedStringArray(\"a\",)", "PackedStringArray(\"a\", \"b\" ,\n)"]:
		var want: Variant = str_to_var(t)
		var got: Variant = SidecarText.value(SidecarText.parse("[a]\nl=" + t + "\n", true), "a", "l")
		_expect("PackedStringArray trailing comma %s" % t.c_escape(), got == want and got is PackedStringArray)
	_expect("PackedStringArray bare comma refused", SidecarText.parse("[a]\nl=PackedStringArray(,)\n", true) == null)
	var dir := "user://text2"
	DirAccess.make_dir_recursive_absolute(dir)
	var nul := PackedByteArray([0x0A, 0, 0x0A])
	var cfg := dir.path_join("plugin.cfg")
	var f := FileAccess.open(cfg, FileAccess.WRITE)
	f.store_buffer("[plugin]\nid=\"a\"\nentry=\"a.gd\"\n; c".to_utf8_buffer() + nul + "requires=PackedStringArray(\"b\",)\n".to_utf8_buffer())
	f.close()
	_expect("NUL in plugin.cfg: clear problem", PluginInfo.read(cfg, dir).problem == "plugin.cfg holds a NUL byte")
	f = FileAccess.open(cfg, FileAccess.WRITE)
	f.store_string("[plugin]\nid=\"a\"\napi=%d\nentry=\"a.gd\"\nafter=PackedStringArray(\"b\",)\n" % PluginHost.API_VERSION)
	f.close()
	var info := PluginInfo.read(cfg, dir)
	_expect("plugin.cfg with a trailing comma reads", info.problem == "" and info.after == PackedStringArray(["b"]))
	DirAccess.remove_absolute(cfg)
	var trk := dir.path_join("T.TRK")
	f = FileAccess.open(Track.sidecar_path(trk), FileAccess.WRITE)
	f.store_buffer("[trx]\nformat=1\n".to_utf8_buffer() + nul)
	f.close()
	var track := Track.new()
	track.read_sidecar(trk)
	_expect("NUL in .TRX: cannot be read", track.sidecar_problem.ends_with("cannot be read"))
	DirAccess.remove_absolute(Track.sidecar_path(trk))
	var rpl := dir.path_join("R.RPL")
	f = FileAccess.open(ReplayFile.sidecar_path(rpl), FileAccess.WRITE)
	f.store_buffer("[sidecar]\nformat=1\n".to_utf8_buffer() + nul)
	f.close()
	var replay := ReplayFile.new()
	replay.read_sidecar(rpl)
	_expect("NUL in .RPX: refused", replay.plugins.has("?"))
	DirAccess.remove_absolute(ReplayFile.sidecar_path(rpl))
	for e: String in ["\\t", "\\n", "\\r", "\\b", "\\f", "\\u0041", "\\U000041", "\\\"", "\\\\"]:
		var lit := "\"a%sb\"" % e
		var parsed: Variant = SettingsText.parse("[s]\nk=%s\nm=[%s,]\nafter=1\n" % [lit, lit])
		var v: Variant = str_to_var(lit)
		_expect("settings escape %s reads as the engine reads it" % e, parsed is Dictionary and parsed["s"] == {"k": v, "m": [v], "after": 1})
	for one: String in ["\\uE000", "\\uFFFF", "\\U00E000", "\\U01F600", "\\U10FFFF", "\\U00D7FF", "\\uFFFD"]:
		var forms := {"alone": "\"%s\"" % one, "in an array": "[\"a%sb\"]" % one}
		for form: String in forms:
			var lit: String = forms[form]
			var want: Variant = str_to_var(lit)
			var got: Variant = SettingsText.parse("[s]\nk=%s\nafter=1\n" % lit)
			_expect("settings escape %s %s" % [one, form], want != null and got is Dictionary and got["s"] == {"k": want, "after": 1})
			var sc: Variant = SidecarText.value(SidecarText.parse("[a]\nk=%s\n" % lit, true), "a", "k")
			_expect("sidecar escape %s %s" % [one, form], want != null and sc == want)
	var pair := "\\ud83d\\ude00"
	var pair_forms := {"alone": "\"%s\"" % pair, "in a longer string": "\"ab%scd\\n\"" % pair, "in an array": "[\"%s\", \"x\"]" % pair}
	for form: String in pair_forms:
		var lit: String = pair_forms[form]
		var want: Variant = str_to_var(lit)
		var got: Variant = SettingsText.parse("[s]\nk=%s\nafter=1\n" % lit)
		_expect("settings surrogate pair %s" % form, want != null and got is Dictionary and got["s"] == {"k": want, "after": 1})
		var sc: Variant = SidecarText.value(SidecarText.parse("[a]\nk=%s\n" % lit, true), "a", "k")
		_expect("sidecar surrogate pair %s" % form, want != null and sc == want)
	for mix: String in ["\\U00D83D\\U00DE00", "\\ud83d\\U00DE00", "\\U00D83D\\ude00"]:
		var lit := "[\"a%sb\"]" % mix
		var want: Variant = str_to_var(lit)
		var got: Variant = SettingsText.parse("[s]\nk=%s\nafter=1\n" % lit)
		_expect("settings pair %s" % mix, want != null and got is Dictionary and got["s"] == {"k": want, "after": 1})
		var sc: Variant = SidecarText.value(SidecarText.parse("[a]\nk=%s\n" % lit, true), "a", "k")
		_expect("sidecar pair %s" % mix, want != null and sc == want)
	for bad: String in ["\\U00D800", "\\U00DE00", "\\U00D83D\\u0041", "\\ud83d\\U00D83D", "\\ud83d", "\\ude00", "\\ude00\\ud83d", "\\ud83dx", "\\ud83d\\u0041", "\\ud83d\\ud83d", "\\ud83d\\u+e00", "\\ud83d\\u-e00", "\\ud83d\\U+0DE00", "\\ud83d\\U-0DE00"]:
		var lit := "\"a%sb\"" % bad
		var got: Variant = SettingsText.parse("[s]\nk=%s\nafter=1\n" % lit)
		_expect("settings lone surrogate %s refused" % bad, got is Dictionary and got["s"] == {"after": 1})
		_expect("sidecar lone surrogate %s refused" % bad, SidecarText.parse("[a]\nk=%s\n" % lit, true) == null)
	var odd: Variant = SettingsText.parse("[s]\nk=Vector2i(1)\nz=PackedStringArray(\"x\",)\n")
	_expect("settings: a bad value still drops, a trailing comma keeps", odd is Dictionary and odd["s"] == {"z": PackedStringArray(["x"])})
