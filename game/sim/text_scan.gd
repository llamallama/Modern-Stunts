class_name TextScan
extends RefCounted
## The checks SidecarText and SettingsText share when they read untrusted text.


## The length of the valid multi-byte UTF-8 sequence at b[i], 0 when invalid.
static func seq_len(b: PackedByteArray, i: int, n: int) -> int:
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


## True when every character of `hex` is 0-9, A-F or a-f.
static func _all_hex(hex: String) -> bool:
	for k in hex.length():
		var c := hex.unicode_at(k)
		if not ((c >= 48 and c <= 57) or (c >= 65 and c <= 70) or (c >= 97 and c <= 102)):
			return false
	return true


## A valid code point, or a high surrogate when `pair_ok`; else -1.
static func hex_code(hex: String, pair_ok := false) -> int:
	if not _all_hex(hex):
		return -1
	var v := hex.hex_to_int()
	if pair_ok and v >= 0xD800 and v <= 0xDBFF:
		return v
	if v < 1 or v > 0x10FFFF or (v >= 0xD800 and v <= 0xDFFF):
		return -1
	return v


## The low surrogate (0xDC00-0xDFFF) that a \u or \U escape at `at` in `s`
## gives, else -1.
static func low_surrogate_at(s: String, at: int) -> int:
	var e := s.substr(at, 2)
	if e != "\\u" and e != "\\U":
		return -1
	var want := 4 if e == "\\u" else 6
	var hex := s.substr(at + 2, want)
	if hex.length() != want:
		return -1
	if not _all_hex(hex):
		return -1
	var v := hex.hex_to_int()
	return v if v >= 0xDC00 and v <= 0xDFFF else -1


## True when the integer literal `t` is within 64 bits (to_int would log).
static func fits_int64(t: String) -> bool:
	var negative := t.begins_with("-")
	var digits := t.lstrip("+-").lstrip("0")
	if digits.length() != 19:
		return digits.length() < 19
	return digits <= ("9223372036854775808" if negative else "9223372036854775807")
