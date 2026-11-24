class_name Inflate
extends RefCounted
## A zlib stream (RFC 1950 around RFC 1951 DEFLATE, as Godot's DEFLATE mode
## writes) decoded in script, after zlib's puff.c, so a damaged one is refused
## without the engine logging an error.

const LEN_BASE: Array[int] = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
const LEN_EXTRA: Array[int] = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
const DIST_BASE: Array[int] = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
const DIST_EXTRA: Array[int] = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]
const CODE_ORDER: Array[int] = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]

var _in := PackedByteArray()
var _at := 0
var _buf := 0
var _cnt := 0
var _ok := true
var _fixed_tables: Array = []

## Codes up to this many bits decode with one lookup.
const FAST_BITS := 9
## A block of zlib's holds at least 16383 bytes, bar the last: this is looser.
const BLOCK_BYTES := 4096


## The stream's `size` bytes of output, or an empty array when it is damaged,
## ends before `size` bytes or holds more.
static func run(data: PackedByteArray, size: int) -> PackedByteArray:
	var d := Inflate.new()
	d._in = data
	var out := PackedByteArray()
	out.resize(size)
	if size <= 0 or data.size() < 6 or data[0] & 0x0F != 8 or data[0] >> 4 > 7 \
			or (data[0] * 256 + data[1]) % 31 != 0 or data[1] & 0x20 != 0:
		return PackedByteArray()
	d._at = 2
	if d._blocks(out) == size and d._at + 4 <= data.size() \
			and _big_endian(data, d._at) == _adler(out):
		return out
	return PackedByteArray()


static func _big_endian(data: PackedByteArray, at: int) -> int:
	return (data[at] << 24) | (data[at + 1] << 16) | (data[at + 2] << 8) | data[at + 3]


static func _adler(data: PackedByteArray) -> int:
	var a := 1
	var b := 0
	for v in data:
		a += v
		b += a
	return ((b % 65521) << 16) | (a % 65521)


func _bits(n: int) -> int:
	while _cnt < n:
		if _at >= _in.size():
			_ok = false
			return 0
		_buf |= _in[_at] << _cnt
		_at += 1
		_cnt += 8
	var v := _buf & ((1 << n) - 1)
	_buf >>= n
	_cnt -= n
	return v


## [counts per length, symbols by code, fast lookup]; null when over-subscribed.
func _table(lengths: PackedInt32Array, first: int, n: int) -> Variant:
	var count := PackedInt32Array()
	count.resize(16)
	for i in n:
		count[lengths[first + i]] += 1
	var left := 1
	for len in range(1, 16):
		left = (left << 1) - count[len]
		if left < 0:
			return null
	var offs := PackedInt32Array()
	offs.resize(16)
	for len in range(1, 15):
		offs[len + 1] = offs[len] + count[len]
	var symbol := PackedInt32Array()
	symbol.resize(n)
	for i in n:
		if lengths[first + i] != 0:
			symbol[offs[lengths[first + i]]] = i
			offs[lengths[first + i]] += 1
	return [count, symbol, _fast(lengths, first, n, count)]


## Entry (length << 16 | symbol) at each reversed code's FAST_BITS-bit patterns.
func _fast(lengths: PackedInt32Array, first: int, n: int, count: PackedInt32Array) -> PackedInt32Array:
	var fast := PackedInt32Array()
	fast.resize(1 << FAST_BITS)
	var next := PackedInt32Array()
	next.resize(17)
	var code := 0
	for len in range(1, 16):
		code = (code + count[len - 1]) << 1 if len > 1 else 0
		next[len] = code
	for i in n:
		var len := lengths[first + i]
		if len == 0:
			continue
		var c := next[len]
		next[len] += 1
		if len > FAST_BITS:
			continue
		var r := 0
		for b in len:
			r = (r << 1) | ((c >> b) & 1)
		for k in 1 << (FAST_BITS - len):
			fast[r | (k << len)] = (len << 16) | i
	return fast


func _decode(table: Array) -> int:
	while _cnt < FAST_BITS and _at < _in.size():
		_buf |= _in[_at] << _cnt
		_at += 1
		_cnt += 8
	var hit: int = (table[2] as PackedInt32Array)[_buf & ((1 << FAST_BITS) - 1)]
	if hit != 0 and hit >> 16 <= _cnt:
		_buf >>= hit >> 16
		_cnt -= hit >> 16
		return hit & 0xFFFF
	var count: PackedInt32Array = table[0]
	var symbol: PackedInt32Array = table[1]
	var code := 0
	var first := 0
	var index := 0
	for len in range(1, 16):
		code |= _bits(1)
		if not _ok:
			return -1
		var c := count[len]
		if code - c < first:
			return symbol[index + (code - first)]
		index += c
		first += c
		first <<= 1
		code <<= 1
	_ok = false
	return -1


## Writes the blocks into `out`; the bytes written, -1 when damaged.
func _blocks(out: PackedByteArray) -> int:
	var o := 0
	var last := 0
	var blocks := out.size() / BLOCK_BYTES + 4
	while last == 0:
		blocks -= 1
		if blocks < 0:
			return -1
		last = _bits(1)
		var kind := _bits(2)
		if not _ok:
			return -1
		if kind == 0:
			_at -= _cnt >> 3  # give back whole bytes the decoder read ahead
			_buf = 0
			_cnt = 0
			if _at + 4 > _in.size():
				return -1
			var n := _in.decode_u16(_at)
			if _in.decode_u16(_at + 2) != (n ^ 0xFFFF) or _at + 4 + n > _in.size() or o + n > out.size():
				return -1
			for i in n:
				out[o + i] = _in[_at + 4 + i]
			o += n
			_at += 4 + n
		elif kind == 3:
			return -1
		else:
			var tables := _fixed() if kind == 1 else _dynamic()
			if tables.is_empty():
				return -1
			o = _codes(out, o, tables[0], tables[1])
			if o < 0:
				return -1
	_at -= _cnt >> 3
	_cnt = 0
	return o


func _fixed() -> Array:
	if not _fixed_tables.is_empty():
		return _fixed_tables
	var lengths := PackedInt32Array()
	lengths.resize(288 + 30)
	for i in 288:
		lengths[i] = 8 if i < 144 else (9 if i < 256 else (7 if i < 280 else 8))
	for i in 30:
		lengths[288 + i] = 5
	_fixed_tables = [_table(lengths, 0, 288), _table(lengths, 288, 30)]
	return _fixed_tables


func _dynamic() -> Array:
	var nlen := _bits(5) + 257
	var ndist := _bits(5) + 1
	var ncode := _bits(4) + 4
	if not _ok or nlen > 286 or ndist > 30:
		return []
	var lengths := PackedInt32Array()
	lengths.resize(19)
	for i in ncode:
		lengths[CODE_ORDER[i]] = _bits(3)
	if not _ok:
		return []
	var code_table: Variant = _table(lengths, 0, 19)
	if code_table == null:
		return []
	var all := PackedInt32Array()
	all.resize(nlen + ndist)
	var at := 0
	while at < nlen + ndist:
		var sym := _decode(code_table)
		if sym < 0:
			return []
		if sym < 16:
			all[at] = sym
			at += 1
			continue
		var prev := 0
		var rep := 0
		if sym == 16:
			if at == 0:
				return []
			prev = all[at - 1]
			rep = 3 + _bits(2)
		elif sym == 17:
			rep = 3 + _bits(3)
		else:
			rep = 11 + _bits(7)
		if not _ok or at + rep > nlen + ndist:
			return []
		for i in rep:
			all[at + i] = prev
		at += rep
	if all[256] == 0:
		return []
	var lit: Variant = _table(all, 0, nlen)
	var dist: Variant = _table(all, nlen, ndist)
	if lit == null or dist == null:
		return []
	return [lit, dist]


func _codes(out: PackedByteArray, from: int, lit: Array, dist: Array) -> int:
	var o := from
	var fast: PackedInt32Array = lit[2]
	var mask := (1 << FAST_BITS) - 1
	while true:
		while _cnt < FAST_BITS and _at < _in.size():
			_buf |= _in[_at] << _cnt
			_at += 1
			_cnt += 8
		var hit := fast[_buf & mask]
		var sym := 0
		if hit != 0 and hit >> 16 <= _cnt:
			_buf >>= hit >> 16
			_cnt -= hit >> 16
			sym = hit & 0xFFFF
		else:
			sym = _decode(lit)
			if sym < 0:
				return -1
		if sym < 256:
			if o >= out.size():
				return -1
			out[o] = sym
			o += 1
		elif sym == 256:
			return o
		else:
			sym -= 257
			if sym >= 29:
				return -1
			var len := LEN_BASE[sym] + _bits(LEN_EXTRA[sym])
			var ds := _decode(dist)
			if ds < 0 or ds >= 30:
				return -1
			var d := DIST_BASE[ds] + _bits(DIST_EXTRA[ds])
			if not _ok or d > o or o + len > out.size():
				return -1
			for i in len:
				out[o + i] = out[o + i - d]
			o += len
	return -1
