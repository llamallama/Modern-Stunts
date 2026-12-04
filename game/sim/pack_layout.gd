class_name PackLayout
extends RefCounted
## A resource in memory with the passes' leftovers after it, which sped[element]
## reads. Chocolate's file_decomp_internal with tail_bytes, overshoots included.

const PARAGRAPH := 16

static var _cache := UnpackCache.new()
## Loop steps the last unpack_with_tail_uncached took, which the broken-file
## tests compare.
static var steps := 0


## file_load_resfile_with_tail: `path`'s bytes plus `tail` bytes after them.
static func load_with_tail(path: String, tail: int) -> PackedByteArray:
	var raw := GameFiles.read(path)
	if path.to_upper().ends_with(".RES") or raw.size() < 4:
		var plain := raw.duplicate()
		plain.resize((paragraphs(raw.size()) + paragraphs(tail)) * PARAGRAPH)
		return plain
	return unpack_with_tail(raw, tail)


## unpack_with_tail_uncached, once a run for each file and tail.
static func unpack_with_tail(raw: PackedByteArray, tail: int) -> PackedByteArray:
	return _cache.fetch([raw, tail], func() -> PackedByteArray: return unpack_with_tail_uncached(raw, tail))


## Empty when `raw` is under 4 bytes, states over Pack.MAX_SIZE or overflows
## its buffer (size + 4 paragraphs), or a pass moves output before its start.
static func unpack_with_tail_uncached(raw: PackedByteArray, tail: int) -> PackedByteArray:
	steps = 0
	if raw.size() < 4:
		return PackedByteArray()
	var size := raw[1] | (raw[2] << 8) | (raw[3] << 16)
	if size > Pack.MAX_SIZE:
		return PackedByteArray()
	var decomp := paragraphs(size)
	var retained := decomp + paragraphs(tail)
	decomp += 4
	var buf := PackedByteArray()
	buf.resize(maxi(retained, decomp) * PARAGRAPH)
	var src := (decomp - paragraphs(raw.size())) * PARAGRAPH
	if src < 0:
		return PackedByteArray()
	for i in raw.size():
		buf[src + i] = raw[i]
	var passes := buf[src]
	if passes & 0x80:
		passes = maxi(passes & 0x7F, 1)  # the asm's do-while runs once
		src += 4
	else:
		passes = 1
	var work := [0, 0]  # stated sizes, then sequence work
	while passes > 0:
		var length: int
		match buf[src]:
			1:
				length = _rle(buf, src, decomp, work)
			2:
				length = _vle(buf, src)
			_:
				return PackedByteArray()
		work[0] += length
		if length < 0 or work[0] > Pack.MAX_WORK:
			return PackedByteArray()
		passes -= 1
		if passes > 0:
			src = _relocate(buf, decomp, length)
			if src < 0:
				return PackedByteArray()
	buf.resize(retained * PARAGRAPH)
	return buf


## file_paras: whole paragraphs for `length` bytes.
static func paragraphs(length: int) -> int:
	return (length + PARAGRAPH - 1) / PARAGRAPH


## file_relocate_decomp_output: output moved to the buffer's end; -1 when it
## is longer than the buffer.
static func _relocate(buf: PackedByteArray, decomp: int, length: int) -> int:
	var paras := paragraphs(length)
	var to := (decomp - paras) * PARAGRAPH
	if to < 0:
		return -1
	var copy := buf.slice(0, paras * PARAGRAPH)
	for i in copy.size():
		buf[to + i] = copy[i]
	return to


static func _store(buf: PackedByteArray, at: int, value: int) -> void:
	if at < buf.size():
		buf[at] = value


static func _byte(buf: PackedByteArray, at: int) -> int:
	return buf[at] if at < buf.size() else 0


static func _rle(buf: PackedByteArray, src: int, decomp: int, work: Array) -> int:
	var length := _byte(buf, src + 1) | (_byte(buf, src + 2) << 8) | (_byte(buf, src + 3) << 16)
	src += 4
	var origin := src
	var srclen := _byte(buf, src) | (_byte(buf, src + 1) << 8) | (_byte(buf, src + 2) << 16)
	if length > buf.size() or srclen > buf.size():  # damaged: past the buffer
		return -1
	var esclen := _byte(buf, src + 4)
	var escapes := src + 5
	var skip_seq := esclen > 0x80
	esclen &= 0x7F
	src = origin + 5 + esclen
	var lookup := PackedInt32Array()
	lookup.resize(256)
	for i in esclen:
		lookup[_byte(buf, escapes + i)] = i + 1
	if not skip_seq:
		var seq_len := _rle_seq(buf, src, 0, srclen, _byte(buf, escapes + 1))
		work[1] += srclen + seq_len
		if work[1] > Pack.MAX_SEQ_WORK:
			return -1
		src = _relocate(buf, decomp, seq_len)
		if src < 0:
			return -1
	_rle_single(buf, src, 0, length, lookup)
	return length


static func _rle_seq(buf: PackedByteArray, src: int, dst: int, srclen: int, esc: int) -> int:
	var src_end := src + srclen
	var start := dst
	while src < src_end:
		steps += 1
		var cur := _byte(buf, src)
		src += 1
		if cur == esc:
			var seq_start := src
			while true:
				steps += 1
				cur = _byte(buf, src)
				src += 1
				if cur == esc:
					break
				if src > buf.size():  # unterminated past the input: zeros forever
					return dst - start
				_store(buf, dst, cur)
				dst += 1
			var rep := (_byte(buf, src) - 1) & 0xFF
			if rep == 0:  # the asm's do-while copies once, then wraps to 255
				rep = 256
			src += 1
			var seq_end := src
			if seq_end - 2 <= seq_start and dst - start <= buf.size():
				rep = 0  # an empty sequence stores nothing, however often
			while rep > 0:
				steps += 1
				rep -= 1
				if dst - start > buf.size():  # past the buffer: _relocate refuses
					return dst - start
				var s := seq_start
				while s < seq_end - 2:
					steps += 1
					_store(buf, dst, _byte(buf, s))
					dst += 1
					s += 1
			src = seq_end
		else:
			_store(buf, dst, cur)
			dst += 1
	return dst - start


static func _rle_single(buf: PackedByteArray, src: int, dst: int, length: int, lookup: PackedInt32Array) -> void:
	var dst_end := dst + length
	while dst < dst_end:
		steps += 1
		var cur := _byte(buf, src)
		src += 1
		var code := lookup[cur]
		if code == 0:
			_store(buf, dst, cur)
			dst += 1
			continue
		var rep: int
		if code == 1:
			rep = _byte(buf, src)
			cur = _byte(buf, src + 1)
			src += 2
		elif code == 3:
			rep = _byte(buf, src) | (_byte(buf, src + 1) << 8)
			cur = _byte(buf, src + 2)
			src += 3
		else:
			rep = (code - 1) & 0xFF
			cur = _byte(buf, src)
			src += 1
		if rep == 0 and src > buf.size():  # zero count past the input: no progress
			return
		while rep > 0:
			steps += 1
			rep -= 1
			_store(buf, dst, cur)
			dst += 1


static func _vle(buf: PackedByteArray, src: int) -> int:
	var length := _byte(buf, src + 1) | (_byte(buf, src + 2) << 8) | (_byte(buf, src + 3) << 16)
	if length > buf.size():  # damaged: past the buffer
		return -1
	src += 4
	var esclen := _byte(buf, src)
	src += 1
	var additive := (esclen & 0x80) != 0
	esclen &= 0x7F
	var offsets := PackedInt32Array()
	offsets.resize(16)
	var limits := PackedInt32Array()
	limits.resize(16)
	var alphabet := PackedInt32Array()
	alphabet.resize(256)
	var symbols := PackedInt32Array()
	symbols.resize(256)
	var widths := PackedInt32Array()
	widths.resize(256)
	# file_vle_read_alphabet
	var code_limit := 0
	var alphabet_length := 0
	var source := src
	for index in esclen:
		if index < 16:
			offsets[index] = (alphabet_length - code_limit) & 0xFFFF
		var count := _byte(buf, source)
		source += 1
		code_limit = (code_limit + count) & 0xFFFF
		alphabet_length = (alphabet_length + count) & 0xFFFF
		if index < 16:
			limits[index] = code_limit
		code_limit = (code_limit * 2) & 0xFFFF
	for index in alphabet_length:
		if index < 256:
			alphabet[index] = _byte(buf, source + index)
	source += alphabet_length
	# file_vle_prepare_lookup
	var table := src
	var symbol_count := 128
	var alphabet_index := 0
	var at := 0
	for width in range(1, mini(esclen, 8) + 1):
		var symbol_width := _byte(buf, table)
		table += 1
		while symbol_width > 0:
			for _k in symbol_count:
				if at < 256:
					symbols[at] = alphabet[alphabet_index] if alphabet_index < 256 else 0
					widths[at] = width
				at += 1
			symbol_width -= 1
			alphabet_index += 1
		symbol_count >>= 1
	while at < 256:
		widths[at] = 64
		at += 1
	var word := ((_byte(buf, source) << 8) | _byte(buf, source + 1)) & 0xFFFF
	source += 2
	var bits := 8
	var symbol := 0
	var dst := 0
	var left := length + 1  # the original writes one byte more than the header says
	while left > 0:
		steps += 1
		var code := word >> 8
		var next := widths[code]
		var value: int
		if next > 8:
			# file_vle_expand_escape
			var c := word & 0xFF
			word >>= 8
			var index := 7
			while true:
				steps += 1
				if bits == 0:
					c = _byte(buf, source)
					source += 1
					bits = 8
				word = ((word << 1) + (1 if (c & 0x80) != 0 else 0)) & 0xFFFF
				c = (c << 1) & 0xFF
				bits -= 1
				index += 1
				if index >= 16 or word < limits[index]:
					if index < 16:
						word = (word + offsets[index]) & 0xFFFF
					value = alphabet[word] if word < 256 else 0
					break
			symbol = (symbol + value) & 0xFF if additive else value
			_store(buf, dst, symbol)
			word = ((c << bits) | _byte(buf, source)) & 0xFFFF
			source += 1
			next = 8 - bits
			bits = 8
		else:
			value = symbols[code]
			symbol = (symbol + value) & 0xFF if additive else value
			_store(buf, dst, symbol)
			if bits < next:
				word = (word << bits) & 0xFFFF
				next -= bits
				bits = 8
				word |= _byte(buf, source)
				source += 1
		dst += 1
		left -= 1
		word = (word << next) & 0xFFFF
		bits = (bits - next) & 0xFF
	return length
