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

## Codes up to this many bits decode with one lookup, longer with two.
const FAST_BITS := 9
const MASK := (1 << FAST_BITS) - 1
const LINK := 1 << 30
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
	if n == 0:
		return 0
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


## A lookup table of FAST_BITS bits, then a sub-table for each prefix of longer
## codes. Entry: length << 16 | symbol, or LINK | sub-bits << 16 | offset, or 0
## for no code. Null when the lengths over-subscribe the code.
func _table(lengths: PackedInt32Array, first: int, n: int) -> Variant:
	var count := PackedInt32Array()
	count.resize(17)
	for i in n:
		count[lengths[first + i]] += 1
	var left := 1
	for len in range(1, 16):
		left = (left << 1) - count[len]
		if left < 0:
			return null
	var next := PackedInt32Array()
	next.resize(17)
	var code := 0
	for len in range(2, 16):
		code = (code + count[len - 1]) << 1
		next[len] = code
	var rev := PackedInt32Array()
	rev.resize(n)
	var submax := PackedInt32Array()
	submax.resize(1 << FAST_BITS)
	for i in n:
		var len := lengths[first + i]
		if len == 0:
			continue
		var c := next[len]
		next[len] += 1
		var r := 0
		for b in len:
			r = (r << 1) | ((c >> b) & 1)
		rev[i] = r
		if len > FAST_BITS and len > submax[r & MASK]:
			submax[r & MASK] = len
	var table := PackedInt32Array()
	table.resize(1 << FAST_BITS)
	var size := 1 << FAST_BITS
	for k in 1 << FAST_BITS:
		if submax[k] != 0:
			var bits := submax[k] - FAST_BITS
			table[k] = LINK | (bits << 16) | size
			size += 1 << bits
	table.resize(size)
	for i in n:
		var len := lengths[first + i]
		if len == 0:
			continue
		var entry := (len << 16) | i
		var r := rev[i]
		if len <= FAST_BITS:
			for k in 1 << (FAST_BITS - len):
				table[r | (k << len)] = entry
		else:
			var link := table[r & MASK]
			var bits := (link >> 16) & 15
			var at := link & 0xFFFF
			var sub := r >> FAST_BITS
			for k in 1 << (bits - (len - FAST_BITS)):
				table[at + (sub | (k << (len - FAST_BITS)))] = entry
	return table


func _fill() -> void:
	while _cnt < 15 and _at < _in.size():
		_buf |= _in[_at] << _cnt
		_at += 1
		_cnt += 8


## The next symbol, -1 when the code is absent or the input ends in it.
func _decode(table: PackedInt32Array) -> int:
	_fill()
	var hit := table[_buf & MASK]
	if hit & LINK != 0:
		hit = table[(hit & 0xFFFF) + ((_buf >> FAST_BITS) & ((1 << ((hit >> 16) & 15)) - 1))]
	var len := hit >> 16
	if hit == 0 or len > _cnt:
		_ok = false
		return -1
	_buf >>= len
	_cnt -= len
	return hit & 0xFFFF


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


func _codes(out: PackedByteArray, from: int, lit: PackedInt32Array, dist: PackedInt32Array) -> int:
	var o := from
	var cap := out.size()
	while true:
		while _cnt < 15 and _at < _in.size():
			_buf |= _in[_at] << _cnt
			_at += 1
			_cnt += 8
		var hit := lit[_buf & MASK]
		if hit & LINK != 0:
			hit = lit[(hit & 0xFFFF) + ((_buf >> FAST_BITS) & ((1 << ((hit >> 16) & 15)) - 1))]
		var len := hit >> 16
		if hit == 0 or len > _cnt:
			return -1
		_buf >>= len
		_cnt -= len
		var sym := hit & 0xFFFF
		if sym < 256:
			if o >= cap:
				return -1
			out[o] = sym
			o += 1
		elif sym == 256:
			return o
		else:
			sym -= 257
			if sym >= 29:
				return -1
			var n := LEN_BASE[sym] + _bits(LEN_EXTRA[sym])
			var ds := _decode(dist)
			if ds < 0 or ds >= 30:
				return -1
			var d := DIST_BASE[ds] + _bits(DIST_EXTRA[ds])
			if not _ok or d > o or o + n > cap:
				return -1
			for i in n:
				out[o + i] = out[o + i - d]
			o += n
	return -1
