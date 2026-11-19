class_name Pack
extends RefCounted
## Decompressor for Stunts packed files (multi-pass RLE / variable-length codes).
## Ported from restunts' file_decomp in fileio.c.


## Returns the unpacked bytes, or an empty array on failure. Files that are
## not packed (first byte neither 0x01, 0x02 nor has bit 7 set) pass through.
static func unpack(src: PackedByteArray) -> PackedByteArray:
	if src.is_empty():
		return src
	var passes := 1
	var pos := 0
	if src[0] & 0x80:
		passes = src[0] & 0x7f
		pos = 4
	var data := src.slice(pos)
	for _p in passes:
		match data[0]:
			1: data = _rle(data)
			2: data = _vle(data)
			_:
				return PackedByteArray()
	return data


static func _size(data: PackedByteArray) -> int:
	return data[1] | (data[2] << 8) | (data[3] << 16)


static func _at(data: PackedByteArray, i: int) -> int:
	return data[i] if i < data.size() else 0


static func _rle(data: PackedByteArray) -> PackedByteArray:
	var length := _size(data)
	var base := 4
	var srclen := data[base] | (data[base + 1] << 8) | (data[base + 2] << 16)
	var esclen := data[base + 4]
	var skipseq := esclen > 0x80  # cmp esclen, 80h / ja skip_seq_pass
	esclen &= 0x7f
	var esc := data.slice(base + 5, base + 5 + esclen)
	var pos := base + 5 + esclen

	var lookup := PackedByteArray()
	lookup.resize(256)
	for i in esclen:
		lookup[esc[i]] = i + 1

	var src := data
	if not skipseq:
		src = _rle_seq(data, pos, srclen, _at(data, base + 6))  # escapes + 1, read whatever esclen is
		pos = 0

	var out := PackedByteArray()
	out.resize(length)
	var o := 0
	while o < length:
		var cur := _at(src, pos)
		pos += 1
		var kind := lookup[cur]
		if kind == 0:
			out[o] = cur
			o += 1
			continue
		var rep: int
		if kind == 3:
			rep = _at(src, pos) | (_at(src, pos + 1) << 8)
			pos += 2
		elif kind == 1:
			rep = _at(src, pos)
			pos += 1
		else:
			rep = kind - 1
		var value := _at(src, pos)
		pos += 1
		if rep == 0 and pos > src.size():  # past the input with a zero count: no progress (garbage only)
			return PackedByteArray()
		for _r in rep:
			if o >= length:
				break
			out[o] = value
			o += 1
	return out


static func _rle_seq(data: PackedByteArray, start: int, srclen: int, esc: int) -> PackedByteArray:
	var out := PackedByteArray()
	var pos := start
	var end := start + srclen
	while pos < end:
		var cur := data[pos]
		pos += 1
		if cur != esc:
			out.append(cur)
			continue
		var seqstart := pos
		while data[pos] != esc:
			out.append(data[pos])
			pos += 1
		var seqend_esc := pos
		pos += 1
		var rep := (data[pos] - 1) & 0xff
		pos += 1
		for _r in rep:
			for k in range(seqstart, seqend_esc):
				out.append(data[k])
	return out


static func _vle(data: PackedByteArray) -> PackedByteArray:
	var length := _size(data)
	var pos := 4
	var esclen := data[pos]
	pos += 1
	var additive := (esclen & 0x80) != 0
	esclen &= 0x7f

	var wdtpos := pos
	var esc1: Array[int] = []
	var esc2: Array[int] = []
	var alphlen := 0
	var j := 0
	for i in esclen:
		esc1.append((alphlen - j) & 0xffff)
		var tmp := data[pos]
		pos += 1
		j += tmp
		alphlen += tmp
		esc2.append(j & 0xffff)
		j *= 2
	var alph := PackedByteArray()
	for i in alphlen:
		alph.append(data[pos])
		pos += 1
	var codpos := pos

	var symb := PackedByteArray()
	symb.resize(256)
	var wdth := PackedByteArray()
	wdth.resize(256)
	var widthdistr := mini(esclen, 8)
	var numsymb := 0x80
	var i := 0
	j = 0
	pos = wdtpos
	for width in range(1, widthdistr + 1):
		var symbwdth := data[pos]
		pos += 1
		while symbwdth > 0:
			for _n in numsymb:
				symb[i] = alph[j]
				wdth[i] = width
				i += 1
			symbwdth -= 1
			j += 1
		numsymb >>= 1
	while i < 256:
		wdth[i] = 0x40
		i += 1

	pos = codpos
	var curword := (_at(data, pos) << 8) | _at(data, pos + 1)
	pos += 2
	var curwdt := 8
	var cursymb := 0
	var out := PackedByteArray()
	out.resize(length + 1)
	var o := 0
	while o < length + 1:
		var code := curword >> 8
		var nextwdt := wdth[code]
		if nextwdt > 8:
			code = curword & 0xff
			curword >>= 8
			var k := 7
			while true:
				if curwdt == 0:
					code = _at(data, pos)
					pos += 1
					curwdt = 8
				curword = ((curword << 1) + (1 if code & 0x80 else 0)) & 0xffff
				code = (code << 1) & 0xff
				curwdt -= 1
				k += 1
				if k >= esclen:
					push_error("Pack: bad variable-length code")
					return PackedByteArray()
				if curword < esc2[k]:
					curword = (curword + esc1[k]) & 0xffff
					cursymb = ((cursymb + alph[curword]) if additive else alph[curword]) & 0xff
					out[o] = cursymb
					o += 1
					break
			curword = ((code << curwdt) | _at(data, pos)) & 0xffff
			pos += 1
			nextwdt = 8 - curwdt
			curwdt = 8
		else:
			cursymb = ((cursymb + symb[code]) if additive else symb[code]) & 0xff
			out[o] = cursymb
			o += 1
			if curwdt < nextwdt:
				curword = (curword << curwdt) & 0xffff
				nextwdt -= curwdt
				curwdt = 8
				curword |= _at(data, pos)
				pos += 1
		curword = (curword << nextwdt) & 0xffff
		curwdt -= nextwdt
	out.resize(length)
	return out
