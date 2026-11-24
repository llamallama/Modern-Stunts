class_name SidecarText
extends RefCounted
## Reads .TRX/.RPX sidecars (docs/formats.md) without ConfigFile, whose parser
## builds Objects from untrusted files; anything the writers never write fails.

const MAX_DEPTH := 2
const SETTINGS_DEPTH := 6
## Far above the largest real sidecar: a 30x30 track of pieces is under 100 KB,
## and a replay's tick bits stay under 1 MB.
const MAX_BYTES := 0x800000
## Sections, keys and values together; a full track has about 5000.
const MAX_ENTRIES := 100000
## var_to_str's built-in forms, which settings.cfg values may hold (no Object,
## Resource, Callable or RID).
const FORMS := ["Vector2", "Vector2i", "Vector3", "Vector3i", "Vector4", "Vector4i",
		"Rect2", "Rect2i", "Transform2D", "Transform3D", "Plane", "Quaternion", "AABB",
		"Basis", "Projection", "Color", "StringName", "NodePath", "Array", "Dictionary",
		"PackedByteArray", "PackedInt32Array", "PackedInt64Array", "PackedFloat32Array",
		"PackedFloat64Array", "PackedStringArray", "PackedVector2Array",
		"PackedVector3Array", "PackedVector4Array", "PackedColorArray"]
## Words allowed inside a form besides FORMS (typed arrays name int, float...).
const WORDS := ["int", "float", "bool", "String", "true", "false", "null", "inf",
		"inf_neg", "nan"]
const FORM_DEPTH := 24

var _s := ""
var _max_depth := MAX_DEPTH
## settings.cfg's extra forms: vectors, colours, inf, nan, any dictionary key.
var _loose := false
var _n := 0
var _i := 0
var _bad := false
var _entries := 0
## ; comments run to the end of the line (plugin.cfg, not the sidecars).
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
	if not utf8_ok(bytes):
		return null
	return parse(bytes.get_string_from_utf8(), comments)


## settings.cfg (GameSettings) as load_file reads it: comments, and every value
## form ConfigFile writes except Objects; null when unreadable. A value that
## cannot be read drops only its key, with a warning.
static func load_settings(path: String) -> Variant:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() > MAX_BYTES:
		return null
	var bytes := f.get_buffer(f.get_length())
	if bytes.is_empty() and FileAccess.get_open_error() != OK:
		return null
	if not utf8_ok(bytes):
		return null
	var r := SidecarText.new()
	r._comments = true
	r._loose = true
	r._max_depth = SETTINGS_DEPTH
	var text := bytes.get_string_from_utf8()
	r._s = text
	r._n = text.length()
	if text.begins_with(char(0xFEFF)):
		r._i = 1
	return r._sections()


## True when `b` is well-formed UTF-8 (no overlong, surrogate or >10FFFF).
static func utf8_ok(b: PackedByteArray) -> bool:
	var i := 0
	var n := b.size()
	while i < n:
		var c := b[i]
		if c < 0x80:
			i += 1
			continue
		var need := 0
		var low := 0x80
		var high := 0xBF
		if c >= 0xC2 and c <= 0xDF:
			need = 1
		elif c >= 0xE0 and c <= 0xEF:
			need = 2
			if c == 0xE0:
				low = 0xA0
			elif c == 0xED:
				high = 0x9F
		elif c >= 0xF0 and c <= 0xF4:
			need = 3
			if c == 0xF0:
				low = 0x90
			elif c == 0xF4:
				high = 0x8F
		else:
			return false
		if i + need >= n:
			return false
		if b[i + 1] < low or b[i + 1] > high:
			return false
		for k in range(2, need + 1):
			if b[i + k] & 0xC0 != 0x80:
				return false
		i += need + 1
	return true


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
			var from := _i
			var v: Variant = _value(0)
			if _bad:
				if not _loose or _entries > MAX_ENTRIES:
					return null
				push_warning("Settings value of %s could not be read: dropped." % key)
				_bad = false
				_skip_value(from)
				continue
			(keys as Dictionary)[key] = v
	return null


## Moves _i to the next line that starts a section or a key, from `from`.
func _skip_value(from: int) -> void:
	var p := from
	while true:
		var nl := _s.find("\n", p)
		if nl < 0:
			_i = _n
			return
		p = nl + 1
		var q := p
		while q < _n and _s.unicode_at(q) <= 32 and _s[q] != "\n":
			q += 1
		if q >= _n:
			_i = _n
			return
		if _s[q] == "[" or _s[q] == ";":
			_i = p
			return
		var eq := _s.find("=", q)
		var line_end := _s.find("\n", q)
		if eq > 0 and (line_end < 0 or eq < line_end) and _bare(_s.substr(q, eq - q).strip_edges()):
			_i = p
			return


## A section name or key as ConfigFile writes it (String.property_name_encode).
static func _bare(name: String) -> bool:
	if name.is_empty():
		return false
	for c in name:
		var u := c.unicode_at(0)
		if u < 33 or u > 126 or c in "=\";[]":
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
		if depth >= _max_depth:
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
				var key: Variant = null
				if _loose:
					key = _value(depth + 1)
					if _bad:
						return _fail()
				else:
					if _i >= _n or _s[_i] != "\"":
						return _fail()
					key = _string()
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
	if _loose and c == "&" and _i + 1 < _n and _s[_i + 1] == "\"":
		_i += 1
		var name := _string()
		return StringName(name) if not _bad else null
	if c == "-" or (c >= "0" and c <= "9"):
		var start := _i
		while _i < _n and _s[_i] in "0123456789+-.eE":
			_i += 1
		var t := _s.substr(start, _i - start)
		if t.is_valid_int():
			return t.to_int()
		return t.to_float() if t.is_valid_float() else _fail()
	var start := _i
	while _i < _n and (_s[_i] == "_" or (_s[_i] >= "a" and _s[_i] <= "z") or (_s[_i] >= "A" and _s[_i] <= "Z") or (_s[_i] >= "0" and _s[_i] <= "9")):
		_i += 1
	var word := _s.substr(start, _i - start)
	if _loose and word in FORMS:
		return _form(start)
	match word:
		"null":
			return null
		"true":
			return true
		"false":
			return false
		"inf" when _loose:
			return INF
		"inf_neg" when _loose:
			return -INF
		"nan" when _loose:
			return NAN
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
	return _fail()


## A built-in form from `start` (its name read) through its closing bracket,
## parsed by str_to_var once every word in it is known to build no Object.
func _form(start: int) -> Variant:
	var j := _i
	while j < _n and (_s[j] == "(" or _s[j] == "["):
		j = _group(j)
		if j < 0:
			return _fail()
	var v: Variant = str_to_var(_s.substr(start, j - start))
	if v == null:
		return _fail()
	_i = j
	return v


## The index after the bracket group opening at `j`, or -1 when it is not
## well-formed, too deep, or holds a word outside FORMS and WORDS.
func _group(j: int) -> int:
	var closers := ""
	while j < _n:
		var c := _s[j]
		var u := _s.unicode_at(j)
		if c == "\"":
			var q := j + 1
			while q < _n and _s[q] != "\"":
				q += 2 if _s[q] == "\\" else 1
			if q >= _n:
				return -1
			j = q + 1
			continue
		if c == "(" or c == "[" or c == "{":
			closers += ")" if c == "(" else ("]" if c == "[" else "}")
			if closers.length() > FORM_DEPTH:
				return -1
		elif c == ")" or c == "]" or c == "}":
			if closers.is_empty() or closers[closers.length() - 1] != c:
				return -1
			closers = closers.left(closers.length() - 1)
			if closers.is_empty():
				return j + 1
		elif (u >= 48 and u <= 57) or c == "." or c == "-" or c == "+":
			var e := j + 1
			while e < _n and (_s[e] in "0123456789.eE+-"):
				e += 1
			j = e
			continue
		elif c == "_" or (c >= "a" and c <= "z") or (c >= "A" and c <= "Z"):
			var e := j + 1
			while e < _n and (_s[e] == "_" or (_s[e] >= "a" and _s[e] <= "z") or (_s[e] >= "A" and _s[e] <= "Z") or (_s[e] >= "0" and _s[e] <= "9")):
				e += 1
			var w := _s.substr(j, e - j)
			if not (w in FORMS or w in WORDS):
				return -1
			j = e
			continue
		elif not (c == "," or c == ":" or c == "&" or u <= 32):
			return -1
		j += 1
	return -1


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
				var code := _hex_code(hex)
				if hex.length() != want or code < 0:
					_bad = true
					return ""
				out.append(char(code))
				_i += want
			_:
				out.append(e)
		if _i > q:  # an escaped quote: the closing one is further on
			q = _s.find("\"", _i)
			if q < 0:
				_bad = true
				return ""
	return ""


## The code point of plain hex digits, or -1 when it is not a valid one.
func _hex_code(hex: String) -> int:
	for k in hex.length():
		var c := hex.unicode_at(k)
		if not ((c >= 48 and c <= 57) or (c >= 65 and c <= 70) or (c >= 97 and c <= 102)):
			return -1
	var v := hex.hex_to_int()
	if v < 1 or v > 0x10FFFF or (v >= 0xD800 and v <= 0xDFFF):
		return -1
	return v


func _space() -> void:
	while _i < _n:
		if _s.unicode_at(_i) <= 32:
			_i += 1
		elif _comments and _s[_i] == ";":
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
