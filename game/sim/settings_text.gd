class_name SettingsText
extends RefCounted
## Reads settings.cfg (docs/formats.md) without ConfigFile, whose parser builds
## Objects from untrusted files. Each value's text is checked by this scanner,
## then built by str_to_var, and kept only when var_to_str gives the text back.

## The whole file's size; the one file-wide cap, far above a real file.
const MAX_BYTES := 0x800000
## Elements, keys and numbers in one value; a value over it is dropped alone.
const MAX_ENTRIES := 1000000
## Bracket nesting; a value nested deeper is dropped (its key alone).
const MAX_DEPTH := 64
## var_to_str's built-in forms (no Object, Resource, Callable or RID).
const FORMS := ["Vector2", "Vector2i", "Vector3", "Vector3i", "Vector4", "Vector4i",
		"Rect2", "Rect2i", "Transform2D", "Transform3D", "Plane", "Quaternion", "AABB",
		"Basis", "Projection", "Color", "StringName", "NodePath", "Array", "Dictionary",
		"PackedByteArray", "PackedInt32Array", "PackedInt64Array", "PackedFloat32Array",
		"PackedFloat64Array", "PackedStringArray", "PackedVector2Array",
		"PackedVector3Array", "PackedVector4Array", "PackedColorArray"]
## Element types a typed Array[...] or Dictionary[...] may name besides FORMS.
const SCALARS := ["int", "float", "bool", "String", "Variant"]

var _s := ""
var _n := 0
var _i := 0
## Parts counted in the value being scanned.
var _count := 0
## The next backslash at or after the scan position, _n when none.
var _bs := -1
## Element tags of the container _val last parsed (dictionary keys, values).
var _ktags := PackedStringArray()
var _vtags := PackedStringArray()


## {section: {key: value}} in file order, a repeated key's last value winning;
## null when unreadable. A value that cannot be read drops only its key.
static func load(path: String) -> Variant:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() > MAX_BYTES:
		return null
	var bytes := f.get_buffer(f.get_length())
	if bytes.is_empty() and FileAccess.get_open_error() != OK:
		return null
	if not SidecarText.utf8_ok(bytes):
		return null
	return parse(bytes.get_string_from_utf8())


static func parse(text: String) -> Variant:
	var r := SettingsText.new()
	r._s = text
	r._n = text.length()
	if text.begins_with(char(0xFEFF)):
		r._i = 1
	return r._file()


func _file() -> Variant:
	var out := {}
	var keys: Variant = null
	while true:
		_skip_space(true)
		if _i >= _n:
			return out
		if _s[_i] == "[":
			var end := _s.find("]", _i)
			var nl := _s.find("\n", _i)
			if end < _i + 2 or (nl >= 0 and nl < end):
				return null
			var name := _s.substr(_i + 1, end - _i - 1)
			_i = end + 1
			if not _tail_ok(_i):
				return null
			if not out.has(name):
				out[name] = {}
			keys = out[name]
			continue
		if keys == null:
			return null  # a key before any section: the writers write none
		var key: Variant = _key()
		if key == null:
			return null
		_skip_space(false)
		if _i >= _n or _s[_i] != "=":
			return null
		_i += 1
		while _i < _n and (_s[_i] == " " or _s[_i] == "\t"):
			_i += 1
		var from := _i
		var end := _value_end(from)
		if end >= 0 and _tail_ok(end):
			var text := _s.substr(from, end - from)
			var v: Variant = str_to_var(text)
			if _same(v, text):
				(keys as Dictionary)[key] = v
				_i = end
				continue
		push_warning("Settings value of %s could not be read: dropped." % key)
		_i = _resync(from)
	return null


## The end of the value at `from`, or -1 when it is not a built-in value.
func _value_end(from: int) -> int:
	_i = from
	_count = 0
	return _i if _val(0) != "" else -1


## The value's type tag ("" when it is not acceptable), _i moved past it.
func _val(depth: int) -> String:
	_count += 1
	if _count > MAX_ENTRIES or depth > MAX_DEPTH:
		return ""
	_skip_space(false)
	if _i >= _n:
		return ""
	var c := _s[_i]
	if c == "\"":
		return "String" if _quoted() else ""
	if c == "&":
		if _i + 1 < _n and _s[_i + 1] == "\"":
			_i += 1
			return "StringName" if _quoted() else ""
		return ""
	if c == "[" or c == "{":
		return _container(c, depth)
	if c == "-" or (c >= "0" and c <= "9"):
		return _number()
	if c == "_" or (c >= "a" and c <= "z") or (c >= "A" and c <= "Z"):
		return _word(depth)
	return ""


func _number() -> String:
	var start := _i
	while _i < _n and _s[_i] in "0123456789+-.eE":
		_i += 1
	var t := _s.substr(start, _i - start)
	if t.is_valid_int():
		return "int" if _fits_int64(t) else ""
	return "float" if t.is_valid_float() else ""


func _container(open: String, depth: int) -> String:
	_i += 1
	var close := "]" if open == "[" else "}"
	var ks := PackedStringArray()
	var vs := PackedStringArray()
	_skip_space(false)
	if not _eat(close):
		while true:
			var t := _val(depth + 1)
			if t == "":
				return ""
			ks.append(t)
			if open == "{":
				_skip_space(false)
				if not _eat(":"):
					return ""
				t = _val(depth + 1)
				if t == "":
					return ""
				vs.append(t)
			_skip_space(false)
			if _eat(close):
				break
			if not _eat(","):
				return ""
	_ktags = ks
	_vtags = vs
	return "Array" if open == "[" else "Dictionary"


## A form name with its arguments; a typed Array[T] or Dictionary[K, V] must
## hold only elements of those types, which the engine would log otherwise.
func _word(depth: int) -> String:
	var start := _i
	while _i < _n and (_s[_i] == "_" or (_s[_i] >= "a" and _s[_i] <= "z") or (_s[_i] >= "A" and _s[_i] <= "Z") or (_s[_i] >= "0" and _s[_i] <= "9")):
		_i += 1
	var w := _s.substr(start, _i - start)
	match w:
		"null":
			return "Nil"
		"true", "false":
			return "bool"
		"inf", "inf_neg", "nan":
			return "float"
	if not w in FORMS:
		return ""
	var types := PackedStringArray()
	if (w == "Array" or w == "Dictionary") and _i < _n and _s[_i] == "[":
		types = _types()
		if types.size() != (1 if w == "Array" else 2):
			return ""
	if not _eat("("):
		return ""
	_skip_space(false)
	if not types.is_empty():
		var open := "[" if w == "Array" else "{"
		if _i >= _n or _s[_i] != open or _val(depth + 1) == "":
			return ""
		for t in _ktags:
			if types[0] != "Variant" and t != types[0]:
				return ""
		for t in _vtags:
			if types[1] != "Variant" and t != types[1]:
				return ""
		_skip_space(false)
		return w if _eat(")") else ""
	if not _eat(")"):
		while true:
			if _val(depth + 1) == "":
				return ""
			_skip_space(false)
			if _eat(")"):
				break
			if not _eat(","):
				return ""
	_ktags = PackedStringArray()
	_vtags = PackedStringArray()
	return w


## The type names of `[int]` or `[int, String]` at _i, empty when not valid.
func _types() -> PackedStringArray:
	var out := PackedStringArray()
	_i += 1
	while out.size() < 3:
		_skip_space(false)
		var start := _i
		while _i < _n and (_s[_i] == "_" or (_s[_i] >= "a" and _s[_i] <= "z") or (_s[_i] >= "A" and _s[_i] <= "Z") or (_s[_i] >= "0" and _s[_i] <= "9")):
			_i += 1
		var t := _s.substr(start, _i - start)
		if not (t in FORMS or t in SCALARS):
			return PackedStringArray()
		out.append(t)
		_skip_space(false)
		if _eat("]"):
			return out
		if not _eat(","):
			break
	return PackedStringArray()


## A bare or quoted key as ConfigFile writes it, null when it is not one.
func _key() -> Variant:
	if _s[_i] == "\"":
		var from := _i
		if not _quoted():
			return null
		var k: Variant = str_to_var(_s.substr(from, _i - from))
		return k if k is String and not (k as String).is_empty() else null
	var start := _i
	while _i < _n:
		var u := _s.unicode_at(_i)
		if u <= 32 or u == 61 or u == 34 or u == 59:
			break
		_i += 1
	return _s.substr(start, _i - start) if _i > start else null


## Moves _i past the string at _i when its escapes are all ones the engine
## reads without a message; false when it is not closed or has a bad one.
func _quoted() -> bool:
	var p := _i + 1
	var q := _s.find("\"", p)
	while q >= 0:
		if _bs < p:
			_bs = _s.find("\\", p)
			if _bs < 0:
				_bs = _n
		var b := _bs
		if b > q:
			_i = q + 1
			return true
		if b + 1 >= _n:
			return false
		var e := _s[b + 1]
		p = b + 2
		if e == "u" or e == "U":
			var want := 4 if e == "u" else 6
			var hex := _s.substr(p, want)
			if hex.length() != want or _hex_code(hex) < 0:
				return false
			p += want
		if p > q:
			q = _s.find("\"", p)
	return false


func _hex_code(hex: String) -> int:
	for k in hex.length():
		var c := hex.unicode_at(k)
		if not ((c >= 48 and c <= 57) or (c >= 65 and c <= 70) or (c >= 97 and c <= 102)):
			return -1
	var v := hex.hex_to_int()
	if v < 1 or v > 0x10FFFF or (v >= 0xD800 and v <= 0xDFFF):
		return -1
	return v


## True when the rest of the line after `at` is blank or a ; comment.
func _tail_ok(at: int) -> bool:
	var j := at
	while j < _n and (_s[j] == " " or _s[j] == "\t" or _s[j] == "\r"):
		j += 1
	return j >= _n or _s[j] == "\n" or _s[j] == ";"


## The start of the next line after `from` that opens a section or holds a
## key and "=", else _n. ConfigFile writes each entry from a line of its own.
func _resync(from: int) -> int:
	var nl := _s.find("\n", from)
	while nl >= 0:
		var at := nl + 1
		_i = at
		_skip_space(false)
		if _i < _n and _opens_entry():
			return at
		nl = _s.find("\n", at)
	return _n


func _opens_entry() -> bool:
	if _s[_i] == "[":
		var end := _s.find("]", _i)
		var nl := _s.find("\n", _i)
		return end >= _i + 2 and (nl < 0 or nl > end) and _tail_ok(end + 1)
	if _key() == null:
		return false
	_skip_space(false)
	return _i < _n and _s[_i] == "="


## True when `v`, built from `text`, prints back as `text` (spaces apart).
func _same(v: Variant, text: String) -> bool:
	var back := var_to_str(v)
	return back == text or _squash(back) == _squash(text)


## `t` without whitespace outside its strings.
static func _squash(t: String) -> String:
	var out := PackedStringArray()
	var in_string := false
	var j := 0
	while j < t.length():
		var c := t.unicode_at(j)
		if in_string:
			if c == 92:
				out.append(t[j])
				j += 1
				c = t.unicode_at(j) if j < t.length() else 0
			elif c == 34:
				in_string = false
		elif c == 34:
			in_string = true
		elif c <= 32:
			j += 1
			continue
		if j < t.length():
			out.append(t[j])
		j += 1
	return "".join(out)


func _skip_space(comments: bool) -> void:
	while _i < _n:
		if _s.unicode_at(_i) <= 32:
			_i += 1
		elif comments and _s[_i] == ";":
			var nl := _s.find("\n", _i)
			_i = _n if nl < 0 else nl + 1
		else:
			return


func _eat(c: String) -> bool:
	if _i < _n and _s[_i] == c:
		_i += 1
		return true
	return false


## True when the integer literal `t` is within 64 bits (to_int would log).
static func _fits_int64(t: String) -> bool:
	var negative := t.begins_with("-")
	var digits := t.lstrip("+-").lstrip("0")
	if digits.length() != 19:
		return digits.length() < 19
	return digits <= ("9223372036854775808" if negative else "9223372036854775807")
