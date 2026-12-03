extends HeadlessTool
## NativePack against Pack.unpack_gd, byte for byte: every file of STUNTS_DIR,
## its truncations, random bytes and HostileFiles' inputs; then the caches.

const CASES := 300

var _rng := RandomNumberGenerator.new()
var _cases := 0
var _bad := 0
var _read := 0


func _init() -> void:
	if not ClassDB.class_exists("NativePack"):
		print("FAIL the native library has no NativePack")
		finish(1)
		return
	var dir := OS.get_environment("STUNTS_DIR")
	var names := DirAccess.get_files_at(dir)
	if names.is_empty():
		print("cannot list STUNTS_DIR")
		finish(2)
		return
	_rng.seed = 1
	for name in names:
		var raw := FileAccess.get_file_as_bytes(dir.path_join(name))
		_compare(name, raw)
		if not Pack.unpack_gd(raw).is_empty():
			for cut in [1, 3, 4, 5, 8, 9, 16, raw.size() / 2, raw.size() - 1]:
				_compare("%s cut to %d" % [name, cut], raw.slice(0, cut))
	for i in CASES:
		_compare("garbage %d" % i, _garbage())
	_compare("127 nested passes of 600000 bytes", HostileFiles.nested_passes(127, 600000))
	_compare("five small nested passes", HostileFiles.nested_passes(5, 1000))
	_compare("nested sequence expansions", HostileFiles.seq_chain(40000))
	_compare("one RLE pass at MAX_SIZE", HostileFiles.plain_rle(Pack.MAX_SIZE))
	_compare("one RLE pass over MAX_SIZE", HostileFiles.plain_rle(Pack.MAX_SIZE + 1))
	_compare("two RLE passes", HostileFiles.wrapped_rle(HostileFiles.plain_rle(Pack.MAX_SIZE - 24)))
	_compare("sequences repeated 256 times", _sequences(HostileFiles.seq_entries(0xBB, 0x41, 2000)))
	_compare("a sequence count byte of 1", PackedByteArray([1, 0, 2, 0, 5, 0, 0, 0, 2, 0xAA, 0xBB, 0xBB, 0x41, 0x42, 0xBB, 1]))
	_caches(dir)
	print("%d cases (%d unpacked), %d bad" % [_cases, _read, _bad])
	finish(1 if _bad else 0)


func _compare(what: String, raw: PackedByteArray) -> void:
	_cases += 1
	var gd := Pack.unpack_gd(raw)
	var native: PackedByteArray = ClassDB.class_call_static("NativePack", "unpack", raw, Pack.MAX_SIZE, Pack.MAX_WORK, Pack.MAX_SEQ_WORK)
	if not gd.is_empty():
		_read += 1
	if native != gd:
		print("FAIL %s: native gives %d bytes, GDScript %d" % [what, native.size(), gd.size()])
		_bad += 1


## Random bytes, mostly with a packed file's lead byte and a small stated size.
func _garbage() -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(_rng.randi_range(1, 2048))
	for i in out.size():
		out[i] = _rng.randi() & 0xFF
	out[0] = [1, 2, 0x81, 0x82, 0x83, out[0]][_rng.randi_range(0, 5)]
	var at := 4 if out[0] & 0x80 else 0
	if at + 4 <= out.size():
		if at == 4:
			out[4] = [1, 2][_rng.randi_range(0, 1)]
		out[at + 3] = 0
		out[at + 2] = _rng.randi() & 0x0F
	return out


## One RLE pass of `body` as its sequence stream (escape 0xBB), over MAX_SIZE.
func _sequences(body: PackedByteArray) -> PackedByteArray:
	var raw := PackedByteArray([1, 0xFF, 0xFF, 0x09, body.size() & 0xFF, (body.size() >> 8) & 0xFF, body.size() >> 16, 0, 2, 0xAA, 0xBB])
	return raw + body


## Cached results equal uncached ones, and writing to an argument or a result
## changes no later result.
func _caches(dir: String) -> void:
	var raw := FileAccess.get_file_as_bytes(dir.path_join("SDMAIN.PVS"))
	var want := Pack.unpack_uncached(raw)
	var first := Pack.unpack(raw)
	first[0] ^= 0xFF
	raw[0] ^= 0xFF
	raw[0] ^= 0xFF
	var second := Pack.unpack(raw)
	raw[1] ^= 0xFF
	Pack.unpack(raw)
	raw[1] ^= 0xFF
	_check("Pack's cache", not want.is_empty() and second == want and Pack.unpack(raw) == want)
	var opp := FileAccess.get_file_as_bytes(dir.path_join("OPP1.PRE"))
	var laid := PackLayout.unpack_with_tail_uncached(opp, 256)
	var once := PackLayout.unpack_with_tail(opp, 256)
	once[0] ^= 0xFF
	_check("PackLayout's cache", not laid.is_empty() and PackLayout.unpack_with_tail(opp, 256) == laid
			and PackLayout.unpack_with_tail(opp, 0) == PackLayout.unpack_with_tail_uncached(opp, 0))


func _check(what: String, ok: bool) -> void:
	_cases += 1
	if not ok:
		print("FAIL %s" % what)
		_bad += 1
