class_name SettingsText
extends RefCounted
## Reads settings.cfg (docs/formats.md) without ConfigFile, whose parser builds
## Objects from untrusted files. Each value's text is checked by this scanner,
## then built by str_to_var, and kept only when var_to_str gives the text back.

## The whole file's size; the one file-wide cap, far above a real file.
const MAX_BYTES := 0x800000
## One number in a value's text, as the engine reads and prints it.
const NUMBER := "inf_neg|inf|nan|[-+]?\\d+\\.?\\d*(?:[eE][-+]?\\d+)?"
## Elements, keys and numbers in one value; a value over it is dropped alone.
const MAX_ENTRIES := 500000
## Invalid UTF-8 sequences a file may hold before it is unreadable.
const MAX_INVALID := 100000
## What an invalid sequence reads as, tried in turn until one is not in the
## file's valid text; an entry holding it is dropped.
const BAD_CHARS := [0x10FFFF, 0x10FFFE, 0xFDD0, 0xFDD1, 0xFDD2, 0xFDD3]
## Work a whole file may cost (a line 6, a part 3, a character 1), about a
## second; past it the keys read so far stay and the rest is not read.
const MAX_WORK := 3000000
## Characters of a bare key, number or name; longer ones are not read.
const MAX_WORD := 4096
## Dropped values reported one by one; later ones are counted in one message.
const MAX_WARNINGS := 8
## Bracket nesting; a value nested deeper is dropped (its key alone).
const MAX_DEPTH := 64
## var_to_str's built-in forms (no Object, Resource, Callable or RID).
const FORM_SET := {
		"Vector2": 1, "Vector2i": 1, "Vector3": 1, "Vector3i": 1, "Vector4": 1, "Vector4i": 1,
		"Rect2": 1, "Rect2i": 1, "Transform2D": 1, "Transform3D": 1, "Plane": 1, "Quaternion": 1,
		"AABB": 1, "Basis": 1, "Projection": 1, "Color": 1, "StringName": 1, "NodePath": 1,
		"Array": 1, "Dictionary": 1, "PackedByteArray": 1, "PackedInt32Array": 1,
		"PackedInt64Array": 1, "PackedFloat32Array": 1, "PackedFloat64Array": 1,
		"PackedStringArray": 1, "PackedVector2Array": 1, "PackedVector3Array": 1,
		"PackedVector4Array": 1, "PackedColorArray": 1}
## Element types of a typed Array[...] or Dictionary[...] besides the forms.
const SCALARS := ["int", "float", "bool", "String", "Variant"]

var _s := ""
var _bad_char := ""
var _n := 0
var _i := 0
## Parts counted in the value being scanned.
var _count := 0
## The next backslash at or after the scan position, _n when none.
var _dropped := 0
## Work done so far, against MAX_WORK.
var _work := 0
var _bs := -1
var _bs_from := 0
## The next "]" at or after _rb_from, _n when none.
var _rb := -1
var _rb_from := 0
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
	var dec: Variant = _decode(bytes)
	return parse(dec[0], dec[1]) if dec != null else null


## `bad` is the character that stands for an invalid sequence in `text`.
static func parse(text: String, bad := "") -> Variant:
	var r := SettingsText.new()
	r._bad_char = bad
	r._s = text + "\n"  # one past the end reads as a newline
	r._n = text.length()
	if text.begins_with(char(0xFEFF)):
		r._i = 1
	return r._file()


func _file() -> Variant:
	var out := {}
	# entries outside a section, or of an unreadable section name, go nowhere
	var keys := {}
	while true:
		_skip_space(true)
		_work += 6
		if _i >= _n or _work > MAX_WORK:
			if _work > MAX_WORK:
				push_warning("Settings file too big to read in full: the rest is ignored.")
			if _dropped > MAX_WARNINGS:
				push_warning("%d more settings values could not be read." % (_dropped - MAX_WARNINGS))
			return out
		var at := _i
		if _s.unicode_at(_i) == 91:
			var end := _header_end()
			if end < 0:
				_i = _resync(at)
				continue
			var name := _s.substr(at + 1, end - at - 1)
			_i = end + 1
			if _has_bad(name):
				keys = {}
				continue
			if not out.has(name):
				out[name] = {}
			keys = out[name]
			continue
		var key: Variant = _key()
		if key != null:
			_skip_blank()
		if key == null or _s.unicode_at(_i) != 61:
			_i = _resync(at)
			continue
		_i += 1
		_skip_blank()
		var from := _i
		var end := _value_end(from)
		if end >= 0 and _tail_ok(end):
			var text := _s.substr(from, end - from)
			var v: Variant = str_to_var(text)
			if _same(v, text):
				if not _has_bad(key as String) and not _has_bad(text):
					(keys as Dictionary)[key] = v
				_i = end
				continue
		_dropped += 1
		if _dropped <= MAX_WARNINGS:
			push_warning("Settings value of %s could not be read: dropped." % key)
		_i = _resync(from)
	return out


func _has_bad(t: String) -> bool:
	return _bad_char != "" and t.contains(_bad_char)


## [text, marker]: UTF-8 bytes as text, each invalid sequence turned into the
## marker without a message; null past MAX_INVALID of them.
static func _decode(b: PackedByteArray) -> Variant:
	var ascii := b.get_string_from_ascii()
	if ascii.length() == b.size() and RegEx.create_from_string("[^\\x00-\\x7F]").search(ascii) == null:
		return [ascii, ""]
	var cuts := PackedInt32Array()
	var i := 0
	var n := b.size()
	while i < n:
		var c := b[i]
		if c < 0x80 and c != 0:
			i += 1
			continue
		var len := _seq_len(b, i, n) if c >= 0x80 else 0
		if len > 0:
			i += len
			continue
		if cuts.size() >= MAX_INVALID:
			return null
		cuts.append(i)
		i += 1
	if cuts.is_empty():
		return [b.get_string_from_utf8(), ""]
	for code in BAD_CHARS:
		var mark := char(code)
		var out := PackedByteArray()
		var start := 0
		for at in cuts:
			out.append_array(b.slice(start, at))
			out.append_array(mark.to_utf8_buffer())
			start = at + 1
		out.append_array(b.slice(start))
		var text := out.get_string_from_utf8()
		if text.count(mark) == cuts.size():
			return [text, mark]
	return null


## The length of the valid multi-byte sequence at b[i], 0 when invalid.
static func _seq_len(b: PackedByteArray, i: int, n: int) -> int:
	var c := b[i]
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
		return 0
	if i + need >= n or b[i + 1] < low or b[i + 1] > high:
		return 0
	for k in range(2, need + 1):
		if b[i + k] & 0xC0 != 0x80:
			return 0
	return need + 1


## The "]" ending the section header at _i, -1 when the line is not one.
func _header_end() -> int:
	var end := _next_close(_i)
	if end < _i + 2 or end >= _n:
		return -1
	var nl := _s.find("\n", _i)
	if (nl >= 0 and nl < end) or not _tail_ok(end + 1):
		return -1
	return end


## The next "]" at or after `p`, _n when none; the search is kept while the
## position only moves forward, so a file costs one pass.
func _next_close(p: int) -> int:
	if p < _rb_from or _rb < p:
		_rb = _s.find("]", p)
		if _rb < 0:
			_rb = _n
		_rb_from = p
	return _rb


## The end of the value at `from`, or -1 when it is not a built-in value.
func _value_end(from: int) -> int:
	_i = from
	_count = 0
	return _i if _val(0) != "" else -1


## The value's type tag ("" when it is not acceptable), _i moved past it.
func _val(depth: int) -> String:
	_count += 1
	_work += 3
	if _count > MAX_ENTRIES or depth > MAX_DEPTH or _work > MAX_WORK:
		return ""
	_skip_space(false)
	if _i >= _n:
		return ""
	var c := _s.unicode_at(_i)
	if c == 34:
		return "String" if _quoted() else ""
	if c == 38:
		if _s.unicode_at(_i + 1) == 34:
			_i += 1
			return "StringName" if _quoted() else ""
		return ""
	if c == 91 or c == 123:
		return _container(c, depth)
	if c == 45 or (c >= 48 and c <= 57):
		return _number()
	if c == 95 or (c >= 97 and c <= 122) or (c >= 65 and c <= 90):
		return _word(depth)
	return ""


func _number() -> String:
	var start := _i
	var stop := mini(_n, _i + 64)
	while _i < stop:
		var c := _s.unicode_at(_i)
		if (c >= 48 and c <= 57) or c == 43 or c == 45 or c == 46 or c == 69 or c == 101:
			_i += 1
		else:
			break
	_work += _i - start
	var t := _s.substr(start, _i - start)
	if t.is_valid_int():
		return "int" if t.length() < 19 or _fits_int64(t) else ""
	return "float" if t.is_valid_float() and _in_range(t) else ""


## False for a literal the engine's strtod would log an exponent warning for.
func _in_range(t: String) -> bool:
	var e := t.to_lower().find("e")
	var man := t if e < 0 else t.substr(0, e)
	var ex := 0
	if e >= 0:
		var xs := t.substr(e + 1).lstrip("+-")
		if xs.length() > 4:
			return false
		ex = int(t.substr(e + 1))
	var dot := man.find(".")
	var whole := (man if dot < 0 else man.substr(0, dot)).lstrip("+-").lstrip("0")
	var eff := ex + whole.length() - 1
	if dot >= 0 and whole.is_empty():
		var frac := man.substr(dot + 1)
		eff = ex - (frac.length() - frac.lstrip("0").length()) - 1
	# Subnormals are kept; values that underflow to zero are dropped.
	return eff <= 308 and eff >= -323 and not is_inf(t.to_float())


func _container(open: int, depth: int) -> String:
	_i += 1
	var close := 93 if open == 91 else 125
	var ks := PackedStringArray()
	var vs := PackedStringArray()
	_skip_space(false)
	if not _eat(close):
		while true:
			var t := _val(depth + 1)
			if t == "":
				return ""
			ks.append(t)
			if open == 123:
				_skip_space(false)
				if not _eat(58):
					return ""
				t = _val(depth + 1)
				if t == "":
					return ""
				vs.append(t)
			_skip_space(false)
			if _eat(close):
				break
			if not _eat(44):
				return ""
			_skip_space(false)
			if _eat(close):
				break
	_ktags = ks
	_vtags = vs
	return "Array" if open == 91 else "Dictionary"


## A form name with its arguments; a typed Array[T] or Dictionary[K, V] must
## hold only elements of those types, which the engine would log otherwise.
func _word(depth: int) -> String:
	var w := _name()
	match w:
		"null":
			return "Nil"
		"true", "false":
			return "bool"
		"inf", "inf_neg", "nan":
			return "float"
	if not FORM_SET.has(w):
		return ""
	var types := PackedStringArray()
	if (w == "Array" or w == "Dictionary") and _s.unicode_at(_i) == 91:
		types = _types()
		if types.size() != (1 if w == "Array" else 2):
			return ""
	if not _eat(40):
		return ""
	_skip_space(false)
	if w == "NodePath":
		if _s.unicode_at(_i) != 34:
			return ""
		var from := _i
		if not _quoted() or not _path_ok(str_to_var(_s.substr(from, _i - from))):
			return ""
		_skip_space(false)
		_ktags = PackedStringArray()
		_vtags = PackedStringArray()
		return w if _eat(41) else ""
	if not types.is_empty():
		var open := 91 if w == "Array" else 123
		if _s.unicode_at(_i) != open or _val(depth + 1) == "":
			return ""
		for t in _ktags:
			if types[0] != "Variant" and t != types[0]:
				return ""
		for t in _vtags:
			if types[1] != "Variant" and t != types[1]:
				return ""
		_skip_space(false)
		return w if _eat(41) else ""
	if not _eat(41):
		while true:
			if _val(depth + 1) == "":
				return ""
			_skip_space(false)
			if _eat(41):
				break
			if not _eat(44):
				return ""
			_skip_space(false)
			if w == "PackedStringArray" and _eat(41):
				break
	_ktags = PackedStringArray()
	_vtags = PackedStringArray()
	return w


## False for a path the engine logs on: an empty name between two colons.
static func _path_ok(path: Variant) -> bool:
	if not path is String:
		return false
	var at := (path as String).find(":")
	if at < 0:
		return true
	var names := (path as String).substr(at + 1).split(":")
	for k in names.size() - 1:
		if names[k].is_empty():
			return false
	return true


## The type names of `[int]` or `[int, String]` at _i, empty when not valid.
func _types() -> PackedStringArray:
	var out := PackedStringArray()
	_i += 1
	while out.size() < 3:
		_skip_space(false)
		var t := _name()
		if not (FORM_SET.has(t) or t in SCALARS):
			return PackedStringArray()
		out.append(t)
		_skip_space(false)
		if _eat(93):
			return out
		if not _eat(44):
			break
	return PackedStringArray()


## A bare or quoted key as ConfigFile writes it, null when it is not one.
func _key() -> Variant:
	if _s.unicode_at(_i) == 34:
		var from := _i
		_work += 4
		if not _quoted():
			return null
		var k: Variant = str_to_var(_s.substr(from, _i - from))
		return k if k is String and not (k as String).is_empty() else null
	var start := _i
	var stop := mini(_n, _i + MAX_WORD)
	while _i < stop:
		var u := _s.unicode_at(_i)
		if u <= 32 or u == 61 or u == 34 or u == 59:
			break
		_i += 1
	_work += _i - start
	if _i == stop and _i < _n and _s.unicode_at(_i) > 32:
		return null  # a key never runs this long
	return _s.substr(start, _i - start) if _i > start else null


## Moves _i past the string at _i when its escapes are all ones the engine
## reads without a message; false when it is not closed or has a bad one.
func _quoted() -> bool:
	var p := _i + 1
	var q := _s.find("\"", p)
	while q >= 0:
		if _bs < p or p < _bs_from:
			_bs = _s.find("\\", p)
			if _bs < 0:
				_bs = _n
			_bs_from = p
		var b := _bs
		if b > q:
			_i = q + 1
			return true
		_work += 1
		if _work > MAX_WORK:
			return false
		if b + 1 >= _n:
			return false
		var e := _s[b + 1]
		p = b + 2
		if e == "u" or e == "U":
			var want := 4 if e == "u" else 6
			var hex := _s.substr(p, want)
			var code := _hex_code(hex, true)
			if hex.length() != want or code < 0:
				return false
			p += want
			if code >= 0xD800 and code <= 0xDBFF:
				var used := _low_escape_length(p)
				if used == 0:
					return false
				p += used
		if p > q:
			q = _s.find("\"", p)
	return false


## A valid code point, or a high surrogate when `pair_ok`; else -1.
func _hex_code(hex: String, pair_ok := false) -> int:
	for k in hex.length():
		var c := hex.unicode_at(k)
		if not ((c >= 48 and c <= 57) or (c >= 65 and c <= 70) or (c >= 97 and c <= 102)):
			return -1
	var v := hex.hex_to_int()
	if pair_ok and v >= 0xD800 and v <= 0xDBFF:
		return v
	if v < 1 or v > 0x10FFFF or (v >= 0xD800 and v <= 0xDFFF):
		return -1
	return v


## Length of a \u or \U escape of a low surrogate at `at`, else 0.
func _low_escape_length(at: int) -> int:
	var e := _s.substr(at, 2)
	if e != "\\u" and e != "\\U":
		return 0
	var want := 4 if e == "\\u" else 6
	var low := _s.substr(at + 2, want)
	if low.length() != want:
		return 0
	for k in want:
		var c := low.unicode_at(k)
		if not ((c >= 48 and c <= 57) or (c >= 65 and c <= 70) or (c >= 97 and c <= 102)):
			return 0
	var v := low.hex_to_int()
	return want + 2 if v >= 0xDC00 and v <= 0xDFFF else 0


## True when the rest of the line after `at` is blank or a ; comment.
func _tail_ok(at: int) -> bool:
	var j := at
	while j < _n:
		var c := _s.unicode_at(j)
		if c == 32 or c == 9 or c == 13:
			j += 1
		else:
			_work += j - at
			return c == 10 or c == 59
	_work += j - at
	return true


## The start of the next line after `from` that opens a section or holds a
## key and "=", else _n. ConfigFile writes each entry from a line of its own.
func _resync(from: int) -> int:
	var nl := _s.find("\n", from)
	while nl >= 0 and nl < _n and _work <= MAX_WORK:
		_work += 2
		var at := nl + 1
		var c := _s.unicode_at(at) if at < _n else 0
		if c == 10 or c == 59:
			nl = _s.find("\n", at)
			continue
		_i = at
		if c != 91:
			_skip_space(false)
		if _i < _n and _opens_entry():
			return at
		nl = _s.find("\n", at)
	return _n


func _opens_entry() -> bool:
	if _s.unicode_at(_i) == 91:
		return _header_end() >= 0
	if _key() == null:
		return false
	_skip_blank()
	return _s.unicode_at(_i) == 61


## True when `v`, built from `text`, prints back as `text` (spaces apart).
func _same(v: Variant, text: String) -> bool:
	var back := var_to_str(v)
	if back == text:
		return true
	_work += text.length() * 2
	if _work > MAX_WORK:
		return false
	var a := _squash(back)
	var b := _squash(text)
	if a == b:
		return true
	var num := RegEx.create_from_string(NUMBER)
	_work += text.length()
	if num.sub(a, "N", true) != num.sub(b, "N", true):
		return false
	var want := num.search_all(b)
	var got := num.search_all(a)
	if want.size() != got.size():
		return false
	for k in want.size():
		if not _number_kept(want[k].get_string(), got[k].get_string()):
			return false
	return true


## One number of the text against the same place in what the engine prints.
func _number_kept(t: String, p: String) -> bool:
	if t == p:
		return true
	var words := ["inf", "inf_neg", "nan"]
	var t_float := t.contains(".") or t.contains("e") or t.contains("E") or t in words
	if not t_float:
		return not (p.contains(".") or p.contains("e") or p in words) \
				and _int_text(t) == _int_text(p)
	if t.length() > 40 or p.length() > 40 or _huge_exp(t):
		return false
	if t in words or p in words:
		return t == "nan" and p == "nan"
	var x := t.to_float()
	var y := p.to_float()
	if y == 0.0 and _nonzero(t):
		# the game writes these two for tiny values; the engine reads them as 0
		return t in ["1.0000000000000001e-307", "2.2250738585072014e-308"]
	if is_inf(x) or is_inf(y):
		return false
	return x == y or absf(x - y) <= 1e-12 * maxf(absf(x), absf(y))


static func _nonzero(t: String) -> bool:
	var m := t.to_lower().get_slice("e", 0)
	return m.replace("0", "").replace(".", "").lstrip("+-") != ""


static func _int_text(t: String) -> String:
	var d := t.lstrip("-+").lstrip("0")
	return "0" if d.is_empty() else ("-" if t.begins_with("-") else "") + d


static func _huge_exp(t: String) -> bool:
	var e := t.to_lower().find("e")
	if e < 0:
		return false
	var d := t.substr(e + 1).lstrip("+-").lstrip("0")
	return d.length() > 3 or (not d.is_empty() and int(d) > 320)


## `t` without whitespace outside its strings, a comma before a closing
## bracket, and with each escaped string as the engine prints it.
static func _squash(t: String) -> String:
	var out := PackedStringArray()
	var lit := PackedStringArray()
	var in_string := false
	var escaped := false
	var j := 0
	while j < t.length():
		var c := t.unicode_at(j)
		if in_string:
			lit.append(t[j])
			if c == 92:
				escaped = true
				j += 1
				if j < t.length():
					lit.append(t[j])
			elif c == 34:
				in_string = false
				out.append(_canonical("".join(lit)) if escaped else "".join(lit))
			j += 1
			continue
		if c == 34:
			in_string = true
			escaped = false
			lit = PackedStringArray(["\""])
		elif c == 44:
			var k := j + 1
			while k < t.length() and t.unicode_at(k) <= 32:
				k += 1
			if k < t.length() and t.unicode_at(k) in [41, 93, 125]:
				j += 1
				continue
			out.append(t[j])
		elif c > 32:
			out.append(t[j])
		j += 1
	if in_string:
		out.append("".join(lit))
	return "".join(out)


## The string literal `lit` as the engine prints what it reads from it.
static func _canonical(lit: String) -> String:
	var v: Variant = str_to_var(lit)
	return var_to_str(v) if v is String else lit


func _skip_space(comments: bool) -> void:
	while _i < _n and _work <= MAX_WORK:
		var c := _s.unicode_at(_i)
		if c <= 32:
			_i += 1
			_work += 1
		elif comments and c == 59:
			var nl := _s.find("\n", _i)
			_i = _n if nl < 0 or nl >= _n else nl + 1
		else:
			return


func _skip_blank() -> void:
	while _i < _n and _work <= MAX_WORK:
		var c := _s.unicode_at(_i)
		if c != 32 and c != 9:
			return
		_i += 1
		_work += 1


## The identifier at _i (letters, digits, _), _i moved past it.
func _name() -> String:
	var start := _i
	var stop := mini(_n, _i + 40)
	while _i < stop:
		var c := _s.unicode_at(_i)
		if c == 95 or (c >= 97 and c <= 122) or (c >= 65 and c <= 90) or (c >= 48 and c <= 57):
			_i += 1
		else:
			break
	_work += _i - start
	return _s.substr(start, _i - start)


func _eat(c: int) -> bool:
	if _i < _n and _s.unicode_at(_i) == c:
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
