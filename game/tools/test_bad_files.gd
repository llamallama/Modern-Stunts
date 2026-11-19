extends HeadlessTool
## Bad file check: feeds truncated copies of the game's own files and random garbage (fixed seed) to
## Pack.unpack, PackLayout.unpack_with_tail, ResFile.from_bytes and SidecarText.parse (the .TRX / .RPX
## reader). Each call must come back within LIMIT_MS without an engine or script error (an index past
## the input, a loop that never ends: run_tests.sh's time limit catches one that never comes back, and
## the case printed last is the one; a pass of random bytes can state an output of up to 16 MB, which
## takes a few seconds); a reader's first case with an error ends its cases. A sidecar
## with a broken line must come back from SidecarText as failure (random bytes can unpack to something).
## Prints each case before it runs, then how many of each reader's came back as failure. Env: STUNTS_DIR
## (trailing slash), CASES (random buffers per reader, default 200), SEED (default 1).

const LIMIT_MS := 10000
## Files of the game folder that are packed (Pack's input), and resource archives.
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
## Readers that logged an error: their later cases are skipped (one bad index can repeat thousands of times).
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
	for i in count:
		var junk := _garbage()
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
	for reader in _failed:
		print("%s: %d cases came back as failure" % [reader, _failed[reader]])
	print("%d cases, %d bad" % [_cases, _bad])
	finish(1 if _bad else 0)


## The lengths a file of `size` bytes is cut to: its first bytes one by one, then a few up to the last.
func _cuts(size: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for n in [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 12, 16, 24, 32, 64, size / 4, size / 2, size * 3 / 4, size - 1]:
		if n < size and not out.has(n):
			out.append(n)
	return out


## Random bytes, 4 to 2048 of them, mostly starting as a packed file does (type 1 or 2, or passes with
## bit 7) with a stated size under 64 KiB, so that a reader that works through them stays quick.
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
