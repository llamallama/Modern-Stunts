class_name Pack
extends RefCounted
## Stunts packed files, multi-pass RLE / variable-length (docs/formats.md).
## Ports file_decomp; NativePack runs the same in C++ when the library is there.


## A stated size above DOS's 640 KB, which the original could never allocate.
const MAX_SIZE := 0xA0000

## Bytes all passes of one file may state: real files stay under 160 KB.
const MAX_WORK := MAX_SIZE * 2

## Sequence input plus output over all passes: two passes at DOS's limit.
## PackLayout passes can hold MAX_SIZE + 64, so a valid file may exceed it.
const MAX_SEQ_WORK := MAX_SIZE * 4


static var _cache := UnpackCache.new()
static var _native := ClassDB.class_exists("NativePack")
## Loop steps the last unpack_gd took, which the broken-file tests compare.
static var steps := 0


## Empty on failure; each file's bytes unpack once a run.
static func unpack(src: PackedByteArray) -> PackedByteArray:
	if src.is_empty():
		return src
	return _cache.fetch([src], func() -> PackedByteArray: return unpack_uncached(src))


## NativePack's unpack when the library has it, else unpack_gd.
static func unpack_uncached(src: PackedByteArray) -> PackedByteArray:
	if _native:
		return ClassDB.class_call_static("NativePack", "unpack", src, MAX_SIZE, MAX_WORK, MAX_SEQ_WORK)
	return unpack_gd(src)


## Empty on failure: every empty return below is input the original would read
## past the end of, which no valid file does.
static func unpack_gd(src: PackedByteArray) -> PackedByteArray:
	steps = 0
	if src.is_empty():
		return src
	var passes := 1
	var pos := 0
	if src[0] & 0x80:
		passes = src[0] & 0x7f
		pos = 4
	var data := src.slice(pos)
	var work := [0, 0]  # stated sizes, then sequence work
	for _p in maxi(passes, 1):  # the asm's do-while runs at least once
		if data.size() < 4 or _size(data) > MAX_SIZE:  # type byte and 24-bit size
			return PackedByteArray()
		work[0] += _size(data)
		if work[0] > MAX_WORK:
			return PackedByteArray()
		match data[0]:
			1: data = _rle(data, work)
			2: data = _vle(data)
			_:
				return PackedByteArray()
	return data


static func _size(data: PackedByteArray) -> int:
	return data[1] | (data[2] << 8) | (data[3] << 16)


static func _at(data: PackedByteArray, i: int) -> int:
	return data[i] if i < data.size() else 0


static func _rle(data: PackedByteArray, work: Array) -> PackedByteArray:
	var length := _size(data)
	var base := 4
	var srclen := _at(data, base) | (_at(data, base + 1) << 8) | (_at(data, base + 2) << 16)
	var esclen := _at(data, base + 4)
	var skipseq := esclen > 0x80  # cmp esclen, 80h / ja skip_seq_pass
	esclen &= 0x7f
	var esc := data.slice(base + 5, base + 5 + esclen)
	if esc.size() < esclen:  # the escapes run past the input
		return PackedByteArray()
	var pos := base + 5 + esclen

	var lookup := PackedByteArray()
	lookup.resize(256)
	for i in esclen:
		lookup[esc[i]] = i + 1

	var src := data
	if not skipseq:
		src = _rle_seq(data, pos, srclen, _at(data, base + 6))  # escapes + 1, read whatever esclen is
		if src.is_empty() and srclen > 0:
			return PackedByteArray()
		work[1] += srclen + src.size()
		if work[1] > MAX_SEQ_WORK:
			return PackedByteArray()
		pos = 0

	var out := PackedByteArray()
	out.resize(length)
	var o := 0
	while o < length:
		steps += 1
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
		if rep == 0 and pos > src.size():  # zero count past the input: no progress
			return PackedByteArray()
		for _r in rep:
			steps += 1
			if o >= length:
				break
			out[o] = value
			o += 1
	return out


static func _rle_seq(data: PackedByteArray, start: int, srclen: int, esc: int) -> PackedByteArray:
	var out := PackedByteArray()
	var pos := start
	var end := start + srclen
	if srclen > MAX_SIZE or end > data.size():  # past DOS's memory or the input
		return PackedByteArray()
	while pos < end:
		steps += 1
		var cur := data[pos]
		pos += 1
		if cur != esc:
			out.append(cur)
			continue
		var seqstart := pos
		while pos < data.size() and data[pos] != esc:
			steps += 1
			out.append(data[pos])
			pos += 1
		var seqend_esc := pos
		if out.size() > MAX_SIZE:  # no valid pass outputs more than DOS held
			return PackedByteArray()
		pos += 1
		if pos >= data.size():  # a sequence with no end or count
			return PackedByteArray()
		var rep := (data[pos] - 1) & 0xff
		if rep == 0:  # the asm's do-while copies once, then wraps to 255
			rep = 256
		pos += 1
		var seq := data.slice(seqstart, seqend_esc)
		if seq.is_empty():  # nothing to repeat: skip the 256 empty passes
			continue
		for _r in rep:
			steps += 1
			if out.size() + seq.size() > MAX_SIZE:  # refuse before it grows
				return PackedByteArray()
			out.append_array(seq)
	return out


static func _vle(data: PackedByteArray) -> PackedByteArray:
	var length := _size(data)
	var pos := 4
	var esclen := _at(data, pos)
	pos += 1
	var additive := (esclen & 0x80) != 0
	esclen &= 0x7f
	if pos + esclen > data.size():  # the width table runs past the input
		return PackedByteArray()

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
	if pos + alphlen > data.size():  # the alphabet runs past the input
		return PackedByteArray()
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
				if i >= 256 or j >= alph.size():  # more codes than a byte has, or than the alphabet
					return PackedByteArray()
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
		steps += 1
		var code := curword >> 8
		var nextwdt := wdth[code]
		if nextwdt > 8:
			code = curword & 0xff
			curword >>= 8
			var k := 7
			while true:
				steps += 1
				if curwdt == 0:
					code = _at(data, pos)
					pos += 1
					curwdt = 8
				curword = ((curword << 1) + (1 if code & 0x80 else 0)) & 0xffff
				code = (code << 1) & 0xff
				curwdt -= 1
				k += 1
				if k >= esclen:  # a code longer than any width
					return PackedByteArray()
				if curword < esc2[k]:
					curword = (curword + esc1[k]) & 0xffff
					if curword >= alph.size():  # an escape code past the alphabet
						return PackedByteArray()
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
