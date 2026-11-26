class_name SidecarText
extends RefCounted
## Reads .TRX/.RPX sidecars (docs/formats.md) without ConfigFile, whose parser
## builds Objects from untrusted files; anything the writers never write fails.

const MAX_DEPTH := 2
## Far above the largest real sidecar: a 30x30 track of pieces is under 100 KB,
## and a replay's tick bits stay under 1 MB.
const MAX_BYTES := 0x800000
## Sections, keys and values together; a full track has about 5000.
const MAX_ENTRIES := 100000

var _s := ""
var _n := 0
var _i := 0
var _bad := false
var _entries := 0
## ; and # comments run to the end of the line (plugin.cfg, not the sidecars).
var _comments := false
## The next backslash at or after _i, _n when there is none: one search per
## backslash for the whole file, so many strings stay linear.
var _bs := -1


## {section: {key: value}} in file order, a repeated key's last value winning
## as in ConfigFile; null when unreadable.
static func load_file(path: String, comments := false) -> Variant:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() > MAX_BYTES:
		return null
	var bytes := f.get_buffer(f.get_length())
	if bytes.is_empty() and FileAccess.get_open_error() != OK:
		return null
	if bytes.has(0) or not utf8_ok(bytes):  # a NUL would cut the text there
		return null
	return parse(bytes.get_string_from_utf8(), comments)


## True when `b` is well-formed UTF-8 (no overlong, surrogate or >10FFFF).
static func utf8_ok(b: PackedByteArray) -> bool:
	var i := 0
	var n := b.size()
	while i < n:
		var c := b[i]
		if c < 0x80:
			i += 1
			continue
		var len := TextScan.seq_len(b, i, n)
		if len == 0:
			return false
		i += len
	return true


## `path` with its `from_ext` extension swapped for `to_ext` (in the same case
## as the original), else `.to_ext` appended.
static func path_beside(path: String, from_ext: String, to_ext: String) -> String:
	var ext := path.get_extension()
	if ext.to_lower() != from_ext:
		return path + "." + to_ext
	return path.get_basename() + "." + (to_ext.to_upper() if ext == ext.to_upper() else to_ext)


## The file `own` names in either case (DOS names), "" when there is none.
static func find_beside(own: String) -> String:
	if FileAccess.file_exists(own):
		return own
	var dir := own.get_base_dir()
	var want := own.get_file().to_lower()
	if DirAccess.dir_exists_absolute(dir):
		for f in DirAccess.get_files_at(dir):
			if f.to_lower() == want:
				return dir.path_join(f)
	return ""


## The plugins' race option values of the [options.<id>] sections of `cfg`.
static func read_options(cfg: Dictionary) -> Dictionary:
	var options := {}
	for section: String in cfg:
		if section.begins_with("options.") and section.length() > 8:
			options[section.substr(8)] = (cfg[section] as Dictionary).duplicate()
	return options


## Writes `options` as [options.<id>] sections.
static func write_options(cfg: ConfigFile, options: Dictionary) -> void:
	for id: String in options:
		for key: String in options[id]:
			cfg.set_value("options." + id, key, options[id][key])


## `text` as load_file reads a file.
static func parse(text: String, comments := false) -> Variant:
	var r := SidecarText.new()
	r._comments = comments
	r._s = text
	r._n = text.length()
	if text.begins_with(char(0xFEFF)):
		r._i = 1
	return r._sections()


## Key `key` of section `section` of `sections` (load_file's), else `default`.
static func value(sections: Variant, section: String, key: String, default: Variant = null) -> Variant:
	var keys: Variant = sections.get(section) if sections is Dictionary else null
	return (keys as Dictionary).get(key, default) if keys is Dictionary else default


## `v` as an int when it is a number, else `default`.
static func number(v: Variant, default := 0) -> int:
	return int(v) if v is int or v is float else default


func _sections() -> Variant:
	var out := {}
	var keys: Variant = null
	while true:
		_space()
		_entries += 1
		if _entries > MAX_ENTRIES:
			return null
		if _i >= _n:
			return out
		if _s[_i] == "[":
			var end := _s.find("]", _i)
			if end < 0:
				return null
			var name := _s.substr(_i + 1, end - _i - 1)
			if not _bare(name):
				return null
			_i = end + 1
			if not out.has(name):
				out[name] = {}
			keys = out[name]
		else:
			if keys == null:
				return null  # a key before any section: the writers write none
			var key := _key()
			if _bad:
				return null
			_space()
			if not _eat("="):
				return null
			var v: Variant = _value(0)
			if _bad:
				return null
			(keys as Dictionary)[key] = v
	return null


## A section name or key ConfigFile reads bare: no control character, space
## or one of = " ; [ ].
static func _bare(name: String) -> bool:
	if name.is_empty():
		return false
	for c in name:
		var u := c.unicode_at(0)
		if u < 33 or u == 127 or c in "=\";[]":
			return false
	return true


func _key() -> String:
	if _s[_i] == "\"":
		return _string()
	var start := _i
	while _i < _n and _s[_i] != "=" and _s.unicode_at(_i) > 32:
		_i += 1
	var key := _s.substr(start, _i - start)
	if not _bare(key):
		_bad = true
	return key


## Whether the float literal's first digit lies within 1e-323 to 1e308, so the
## engine's parser neither warns nor overflows.
static func _in_range(t: String) -> bool:
	var low := t.to_lower().lstrip("-")
	var e := low.find("e")
	var exp := low.substr(e + 1).to_int() if e >= 0 else 0
	if absi(exp) > 324 or (e >= 0 and low.substr(e + 1).lstrip("+-").length() > 4):
		return false
	var mant := low.substr(0, e) if e >= 0 else low
	var parts := mant.split(".")
	var whole := parts[0].lstrip("0")
	if not whole.is_empty():
		var top := exp + whole.length() - 1
		return top <= 308 and top >= -323
	var frac: String = parts[1] if parts.size() > 1 else ""
	var sig := frac.lstrip("0")
	if sig.is_empty():
		return true
	var zeros := frac.length() - sig.length()
	return exp - zeros - 1 >= -323 and exp - zeros - 1 <= 308


func _value(depth: int) -> Variant:
	_entries += 1
	if _entries > MAX_ENTRIES:
		return _fail()
	_space()
	if _i >= _n:
		return _fail()
	var c := _s[_i]
	if c == "\"":
		return _string()
	if c == "[" or c == "{":
		if depth >= MAX_DEPTH:
			return _fail()
		_i += 1
		var close := "]" if c == "[" else "}"
		var arr := []
		var dict := {}
		_space()
		if _eat(close):
			return arr if c == "[" else dict
		while true:
			if c == "[":
				arr.append(_value(depth + 1))
			else:
				_space()
				if _i >= _n or _s[_i] != "\"":
					return _fail()
				var key := _string()
				_space()
				if _bad or not _eat(":"):
					return _fail()
				dict[key] = _value(depth + 1)
			if _bad:
				return null
			_space()
			if _eat(close):
				return arr if c == "[" else dict
			if not _eat(","):
				return _fail()
			_space()
			if _eat(close):
				return arr if c == "[" else dict
	if c == "-" or (c >= "0" and c <= "9"):
		var start := _i
		while _i < _n and _s[_i] in "0123456789+-.eE":
			_i += 1
		var t := _s.substr(start, _i - start)
		if t.is_valid_int():
			return t.to_int() if TextScan.fits_int64(t) else _fail()
		if not t.is_valid_float() or t.length() > 64:
			return _fail()
		var e := t.to_lower().find("e")
		if e >= 0 and t.substr(e + 1).lstrip("+-").length() > 3:
			return _fail()
		if not _in_range(t):
			return _fail()
		var f := t.to_float()
		return f if is_finite(f) else _fail()
	var start := _i
	while _i < _n and (_s[_i] == "_" or (_s[_i] >= "a" and _s[_i] <= "z") or (_s[_i] >= "A" and _s[_i] <= "Z") or (_s[_i] >= "0" and _s[_i] <= "9")):
		_i += 1
	match _s.substr(start, _i - start):
		"null":
			return null
		"true":
			return true
		"false":
			return false
		"PackedStringArray":
			var out := PackedStringArray()
			_space()
			if not _eat("("):
				return _fail()
			_space()
			if _eat(")"):
				return out
			while true:
				_space()
				if _i >= _n or _s[_i] != "\"":
					return _fail()
				out.append(_string())
				_space()
				if _bad:
					return null
				if _eat(")"):
					return out
				if not _eat(","):
					return _fail()
				_space()
				if _eat(")"):
					return out
	return _fail()


## A "string" with VariantParser's escapes (c_escape_multiline writes \\, \").
func _string() -> String:
	_i += 1
	var q := _s.find("\"", _i)
	if q < 0:
		_bad = true
		return ""
	var out := PackedStringArray()
	while true:
		if _bs < _i:
			_bs = _s.find("\\", _i)
			if _bs < 0:
				_bs = _n
		var b := _bs
		if b > q:
			out.append(_s.substr(_i, q - _i))
			_i = q + 1
			return "".join(out)
		out.append(_s.substr(_i, b - _i))
		if b + 1 >= _n:
			_bad = true
			return ""
		var e := _s[b + 1]
		_i = b + 2
		match e:
			"b":
				out.append(char(8))
			"t":
				out.append("\t")
			"n":
				out.append("\n")
			"f":
				out.append(char(12))
			"r":
				out.append("\r")
			"u", "U":
				var want := 4 if e == "u" else 6
				var hex := _s.substr(_i, want)
				var code := TextScan.hex_code(hex, true)
				if hex.length() != want or code < 0:
					_bad = true
					return ""
				_i += want
				if code >= 0xD800 and code <= 0xDBFF:
					var low := _low_escape()
					if low < 0:
						_bad = true
						return ""
					code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00)
				out.append(char(code))
			_:
				out.append(e)
		if _i > q:  # an escaped quote: the closing one is further on
			q = _s.find("\"", _i)
			if q < 0:
				_bad = true
				return ""
	return ""


## Reads a \u or \U escape of a low surrogate at _i; its value, else -1.
func _low_escape() -> int:
	var v := TextScan.low_surrogate_at(_s, _i)
	if v >= 0:
		_i += 6 if _s[_i + 1] == "u" else 8
	return v


func _space() -> void:
	while _i < _n:
		if _s.unicode_at(_i) <= 32:
			_i += 1
		elif _comments and (_s[_i] == ";" or _s[_i] == "#"):
			var nl := _s.find("\n", _i)
			_i = _n if nl < 0 else nl + 1
		else:
			return


func _eat(c: String) -> bool:
	if _i < _n and _s[_i] == c:
		_i += 1
		return true
	return false


func _fail() -> Variant:
	_bad = true
	return null
