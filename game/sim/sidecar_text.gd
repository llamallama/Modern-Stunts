class_name SidecarText
extends RefCounted
## Reads a plugin sidecar (a track's .TRX, a replay's .RPX: docs/formats.md) as ConfigFile.save
## writes it, without ConfigFile: sidecars come from other people, and ConfigFile's parser builds
## Objects and loads Resources a file names. It takes only what Track.write_sidecar and
## ReplayFile.write_sidecar write: [section] lines, then key=value with values null, true, false,
## numbers, "strings", PackedStringArray("strings"), and [arrays] and {"key": dictionaries} of
## those, two deep. Anything else (a comment, Object(...), Resource(...), deeper nesting) and the
## whole file cannot be read.

const MAX_DEPTH := 2

var _s := ""
var _n := 0
var _i := 0
var _bad := false


## The sidecar at `path` as {section: {key: value}} in file order (a key given twice: its last
## value, as ConfigFile keeps it), or null when it cannot be read.
static func load_file(path: String) -> Variant:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty() and FileAccess.get_open_error() != OK:
		return null
	return parse(bytes.get_string_from_utf8())


## `text` as load_file reads a file.
static func parse(text: String) -> Variant:
	var r := SidecarText.new()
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


## A section name or key as ConfigFile writes it unquoted (String.property_name_encode).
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
	return _fail()


## A "string" with the escapes VariantParser reads (c_escape_multiline writes \\ and \").
func _string() -> String:
	_i += 1
	var out := ""
	while true:
		var q := _s.find("\"", _i)
		if q < 0:
			_bad = true
			return ""
		var b := _s.find("\\", _i)
		if b < 0 or b > q:
			out += _s.substr(_i, q - _i)
			_i = q + 1
			return out
		out += _s.substr(_i, b - _i)
		if b + 1 >= _n:
			_bad = true
			return ""
		var e := _s[b + 1]
		_i = b + 2
		match e:
			"b":
				out += char(8)
			"t":
				out += "\t"
			"n":
				out += "\n"
			"f":
				out += char(12)
			"r":
				out += "\r"
			"u", "U":
				var hex := _s.substr(_i, 4 if e == "u" else 6)
				if hex.length() != (4 if e == "u" else 6) or not hex.is_valid_hex_number():
					_bad = true
					return ""
				out += char(hex.hex_to_int())
				_i += hex.length()
			_:
				out += e
	return out


func _space() -> void:
	while _i < _n and _s.unicode_at(_i) <= 32:
		_i += 1


func _eat(c: String) -> bool:
	if _i < _n and _s[_i] == c:
		_i += 1
		return true
	return false


func _fail() -> Variant:
	_bad = true
	return null
