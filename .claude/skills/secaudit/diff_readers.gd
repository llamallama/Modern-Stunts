extends HeadlessTool
## The reader probe of diff_readers.sh: runs every input of
## $INPUTS/manifest.json through its reader and logs one JSON line each to
## $RESULTS, after a "S <i>" line. Env: INPUTS, RESULTS, START (first index).

var _inputs := ""
var _log: FileAccess
var _sound: Sound
var _classic: StuntsShape
var _palmap := PackedByteArray()


func _init() -> void:
	_inputs = OS.get_environment("INPUTS")
	var results := OS.get_environment("RESULTS")
	var start := int(OS.get_environment("START"))
	var manifest: Array = JSON.parse_string(FileAccess.get_file_as_string(_inputs.path_join("manifest.json")))
	_log = FileAccess.open(results, FileAccess.READ_WRITE if FileAccess.file_exists(results) else FileAccess.WRITE)
	_log.seek_end()
	_line("BEGIN %d" % start)
	for i in 256:
		_palmap.append(i)
	_sound = Sound.new(OS.get_environment("STUNTS_DIR"))
	_classic = _find_classic()
	for e: Dictionary in manifest:
		var i := int(e["i"])
		if i < start:
			continue
		_line("S %d" % i)
		var before := errors_logged()
		var t0 := Time.get_ticks_msec()
		var out := _run(str(e["reader"]), _inputs.path_join(str(e["file"])))
		var ms := Time.get_ticks_msec() - t0
		var errors := errors_logged() - before
		var status := "error" if errors > 0 else ("refused" if out[0] else "ok")
		_line(JSON.stringify({"i": i, "reader": e["reader"], "file": e["file"], "status": status,
				"hash": _hash(_c(out[1])), "ms": ms, "errors": errors}))
	_line("DONE")
	quit(0)


func _line(text: String) -> void:
	_log.store_line(text)
	_log.flush()


func _find_classic() -> StuntsShape:
	for id in ["COUN", "ANSX", "AUDI"]:
		var s := StuntsData.load_car_chunk(OS.get_environment("STUNTS_DIR"), id, "car0")
		if s != null and s.verts.size() >= 32:
			return s
	return null


# Each reader returns [refused, what it read].
func _run(reader: String, path: String) -> Array:
	match reader:
		"trk":
			var t := Track.load_file(path)
			return [t == null, t]
		"rpl":
			var r := ReplayFile.load_file(path)
			return [r == null, r]
		"trx":
			var t := Track.new()
			t.read_sidecar(_fake(path, "TRK", "trk"))
			return [t.sidecar_problem != "", t]
		"rpx":
			var r := ReplayFile.new()
			r.frames = 100
			var zeros := PackedByteArray()
			zeros.resize(Track.FILE_SIZE)
			r.track = Track.from_bytes(zeros)
			r.read_sidecar(_fake(path, "RPL", "rpl"))
			return [r.plugins.has("?"), r]
		"res":
			var res := ResFile.load_file(path)
			return [res == null, res]
		"pack":
			var raw := FileAccess.get_file_as_bytes(path)
			var a := Pack.unpack(raw)
			var b := PackLayout.unpack_with_tail(raw, 64)
			return [a.is_empty() and b.is_empty(), [a, b]]
		"sprite", "shape":
			return _chunks(reader, path)
		"font":
			var f := GameFont.load_file(path)
			if f == null:
				return [true, null]
			return [false, [f.bytes, f.height(), f.colour(), f.text_width("Stunts 0123 AZ")]]
		"hig":
			var h := HighScores.new()
			var ok := h.load(path)
			return [not ok, [ok, h.entries, h.order]]
		"car":
			var c := CarData.load_car(path.get_base_dir(), "TST")
			return [c == null, c]
		"h3d":
			var shapes := []
			for name in ["car0", "car1", "car2", "zzzz"]:
				shapes.append(StuntsData.load_h3d_shape(path.get_base_dir(), "TST", name, _classic))
			return [shapes.all(func(s: Variant) -> bool: return s == null), shapes]
		"sound":
			return _sound_file(path)
		"settings":
			return _settings(path)
		"plugin_cfg":
			var info := PluginInfo.read(path, "diff-source")
			return [info.problem != "", info]
		"archive":
			return _archive(path)
	return [true, "unknown reader"]


func _fake(path: String, upper: String, lower: String) -> String:
	var ext := path.get_extension()
	return path.get_basename() + "." + (upper if ext == ext.to_upper() else lower)


func _chunks(reader: String, path: String) -> Array:
	var res := ResFile.load_file(path)
	if res == null:
		return [true, null]
	var out := {}
	var ega := path.get_extension().to_upper() == "PES"
	for id: String in res.chunks:
		var bytes: PackedByteArray = res.chunks[id]
		if reader == "shape":
			out[id] = StuntsShape.parse(bytes)
		elif ega:
			out[id] = StuntsSprite.parse_ega(bytes, _palmap)
		else:
			out[id] = StuntsSprite.parse(bytes)
	return [false, out]


func _sound_file(path: String) -> Array:
	var name := path.get_file()
	_sound._dir = path.get_base_dir()
	_sound._names = {name.to_upper(): name}
	var plain: PackedByteArray = _sound._read_file(name, false)
	var packed: PackedByteArray = _sound._read_file(name, true)
	return [plain.is_empty() and packed.is_empty(), [plain, packed]]


func _settings(path: String) -> Array:
	var dir := "user://diff_settings"
	DirAccess.make_dir_recursive_absolute(dir)
	var file := dir.path_join("settings.cfg")
	var f := FileAccess.open(file, FileAccess.WRITE)
	f.store_buffer(FileAccess.get_file_as_bytes(path))
	f = null
	var g := GameSettings.new()
	g.path = file
	g.load_file()
	var sections := {}
	for s in g._cfg.get_sections():
		var keys := {}
		for k in g._cfg.get_section_keys(s):
			keys[k] = g._cfg.get_value(s, k)
		sections[s] = keys
	var kept := FileAccess.file_exists(file)
	for name in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(name))
	return [not kept or g._no_save, [sections, kept, g._no_save]]


func _archive(path: String) -> Array:
	var host: Variant = PluginHost
	var listing: Variant = host.archive_files(path)
	if listing == null:
		return [true, null]
	var why := ""
	if host.has_method("archive_problem"):
		why = host.archive_problem(listing)
	return [why != "", listing]


# A string that is the same for the same value; objects by script variables.
func _c(v: Variant, depth := 0) -> String:
	match typeof(v):
		TYPE_NIL:
			return "null"
		TYPE_BOOL, TYPE_INT:
			return str(v)
		TYPE_STRING, TYPE_STRING_NAME:
			return var_to_str(str(v))
		TYPE_CALLABLE, TYPE_SIGNAL, TYPE_RID:
			return "opaque"
		TYPE_ARRAY:
			var parts := PackedStringArray()
			for x in v:
				parts.append(_c(x, depth + 1))
			return "[" + ",".join(parts) + "]"
		TYPE_DICTIONARY:
			var items: Array[String] = []
			for k in v:
				items.append(_c(k, depth + 1) + ":" + _c(v[k], depth + 1))
			items.sort()
			return "{" + ",".join(items) + "}"
		TYPE_PACKED_BYTE_ARRAY:
			return "B%d:%s" % [v.size(), _bytes_hash(v)]
		TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, \
		TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, \
		TYPE_PACKED_COLOR_ARRAY, TYPE_PACKED_VECTOR4_ARRAY:
			var raw: PackedByteArray = v.to_byte_array()
			return "P%d:%d:%s" % [typeof(v), raw.size(), _bytes_hash(raw)]
		TYPE_PACKED_STRING_ARRAY:
			var parts := PackedStringArray()
			for x in v:
				parts.append(var_to_str(x))
			return "S[" + ",".join(parts) + "]"
		TYPE_OBJECT:
			return _object(v, depth)
	return var_to_str(v)


func _object(v: Object, depth: int) -> String:
	if v == null or not is_instance_valid(v):
		return "null"
	if v is Image:
		var image: Image = v
		return "IMG:%d:%d:%d:%s" % [image.get_width(), image.get_height(), image.get_format(), _bytes_hash(image.get_data())]
	if v.get_script() == null or depth > 6:
		return v.get_class()
	var names: Array[String] = []
	for p in v.get_property_list():
		if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE and p["name"] != "classic":
			names.append(p["name"])
	names.sort()
	var parts := PackedStringArray()
	for n in names:
		parts.append(n + "=" + _c(v.get(n), depth + 1))
	return "(" + ",".join(parts) + ")"


func _bytes_hash(b: PackedByteArray) -> String:
	if b.is_empty():
		return "empty"
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(b)
	return ctx.finish().hex_encode().left(16)


func _hash(s: String) -> String:
	return s.sha256_text().left(16)
