class_name HostileFiles
extends RefCounted
## Hostile inputs that the bad_files, attacks and pack tests use, and a cost
## check that compares a reader's hostile input with a benign one.

## The most a hostile input may cost, as a multiple of a benign one's cost.
const COST_FACTOR := 20
## Runs of each input; the least counts, so a busy machine's pauses drop out.
const COST_TRIES := 3


## True when `hostile` costs at most COST_FACTOR times `benign`: the same
## reader on a benign input of the same size, so the machine's load cancels out.
static func costs_like(hostile: Callable, benign: Callable) -> bool:
	var least_hostile := 0
	var least_benign := 0
	for i in COST_TRIES:
		var h := _usec(hostile)
		var b := _usec(benign)
		least_hostile = h if i == 0 else mini(least_hostile, h)
		least_benign = b if i == 0 else mini(least_benign, b)
		if least_hostile <= COST_FACTOR * least_benign:
			return true
	print("hostile %d us, benign %d us" % [least_hostile, least_benign])
	return false


static func _usec(fn: Callable) -> int:
	var start := Time.get_ticks_usec()
	fn.call()
	return Time.get_ticks_usec() - start

## One RLE pass with the sequence stage on that saves nothing.
static func plain_rle(size: int) -> PackedByteArray:
	var raw := PackedByteArray([1, size & 255, (size >> 8) & 255, size >> 16])
	raw.append_array(PackedByteArray([size & 255, (size >> 8) & 255, size >> 16, 0, 2, 0xFE, 0xFD]))
	var body := PackedByteArray()
	body.resize(size)
	for i in size:
		body[i] = i % 200
	return raw + body


## A literal RLE pass (sequence stage on) holding `inner`: two passes.
static func wrapped_rle(inner: PackedByteArray) -> PackedByteArray:
	var size := inner.size()
	var fin := inner[1] | (inner[2] << 8) | (inner[3] << 16)
	var raw := PackedByteArray([0x82, fin & 255, (fin >> 8) & 255, fin >> 16, 1, size & 255, (size >> 8) & 255, size >> 16])
	raw.append_array(PackedByteArray([size & 255, (size >> 8) & 255, size >> 16, 0, 2, 0xFC, 0xFB]))
	return raw + inner


## Nested RLE passes whose sequence stream expands about 10 KB into about
## 590 KB each, while each pass states only about 10 KB of output.
static func seq_chain(room: int) -> PackedByteArray:
	const G := 0x47
	var ds: Array[PackedByteArray] = [PackedByteArray()]
	ds[0].resize(16)
	var cs: Array[PackedByteArray] = []
	var hs: Array[PackedByteArray] = [PackedByteArray()]
	var es: Array[int] = [-1]
	var ks: Array[int] = [0]
	var work := 0
	var n := 0
	for j in range(1, 128):
		var prev: PackedByteArray = ds[j - 1]
		var used := {1: true, G: true}
		for x in prev:
			used[x] = true
		var e := -1
		for c in range(2, 256):
			if not used.has(c):
				e = c
				break
		if e < 0 or work + prev.size() > Pack.MAX_WORK:
			break
		var c_prev := prev.duplicate()
		if j > 1:
			c_prev = hs[j - 1] + cs[j - 2] + seq_entries(es[j - 1], G, ks[j - 1])
		var k := (Pack.MAX_SIZE - room - prev.size()) / 65536
		var stream := c_prev + seq_entries(e, G, 256 * k)
		var l := prev.size()
		var h := PackedByteArray([1, l & 255, (l >> 8) & 255, l >> 16, stream.size() & 255, (stream.size() >> 8) & 255, stream.size() >> 16, 0, 2, e, e])
		cs.append(c_prev)
		hs.append(h)
		es.append(e)
		ks.append(k)
		ds.append(h + stream)
		work += l
		n = j
	return PackedByteArray([0x80 | n, 0x00, 0x00, 0x0A]) + ds[n]


## `count` sequences of the one byte `value`; a count byte of 1 writes it once
## and repeats it 256 more times (the asm wrap).
static func seq_entries(esc: int, value: int, count: int) -> PackedByteArray:
	var out := PackedByteArray()
	for _i in count:
		out.append_array(PackedByteArray([esc, value, esc, 1]))
	return out


## A 320x200 font: `rows` rows of `row_bytes` bytes in each of 256 glyphs
## that share one bitmap, fixed or proportional.
static func screen_font(rows: int, row_bytes: int, proportional: bool) -> GameFont:
	var font := GameFont.new()
	font.bytes.resize(0x216 + 1 + rows * row_bytes)
	font.bytes[0x0C] = row_bytes
	font.bytes.encode_u16(0x0E, rows)
	font.bytes.encode_u16(0x10, row_bytes * 8)
	font.bytes[0x14] = 1 if proportional else 0
	font.bytes[0x216] = mini(row_bytes * 8, 255)
	for c in 256:
		font.bytes.encode_u16(0x16 + c * 2, 0x216)
	return font


## `depth` nested one-escape RLE passes around `size` zero bytes, with the
## 0x80 header naming `depth` passes and the final size.
static func nested_passes(depth: int, size: int) -> PackedByteArray:
	var payload := PackedByteArray()
	payload.resize(size)
	for _d in depth:
		var esc := 0
		while payload.has(esc):
			esc += 1
		var head := PackedByteArray([1, 0, 0, 0, 0, 0, 0, 0, 0x81, esc])
		head.encode_u16(1, payload.size())
		head[3] = payload.size() >> 16
		payload = head + payload
	return PackedByteArray([0x80 | depth, size & 0xFF, (size >> 8) & 0xFF, size >> 16]) + payload


## The pixels one line sets on a blank picture.
static func line_pixels(x1: int, y1: int, x2: int, y2: int) -> int:
	var img := Image.create(WindscreenCrack.WIDTH, WindscreenCrack.HEIGHT, false, Image.FORMAT_RGBA8)
	PreRenderLine.draw(img, x1, y1, x2, y2, Color.WHITE)
	var n := 0
	for y in img.get_height():
		for x in img.get_width():
			if img.get_pixel(x, y).a > 0:
				n += 1
	return n


## A font whose 256 glyphs all point at one 2500 x 255 byte bitmap.
static func shared_glyph_font() -> GameFont:
	var font := GameFont.new()
	font.bytes.resize(0x216 + 2500 * 255)
	font.bytes[0x0C] = 255
	font.bytes.encode_u16(0x0E, 2500)
	for c in 256:
		font.bytes.encode_u16(0x16 + c * 2, 0x216)
	return font


## An empty score table in `dir`, cut or padded with 0x1A to `size` bytes.
static func hig_file(dir: String, size: int) -> String:
	var path := dir.path_join("X%d.HIG" % size)
	HighScores.new().write_empty(path)
	var bytes := HighScores.read_file(path)
	bytes.resize(size)
	for i in range(HighScores.FILE_SIZE, size):
		bytes[i] = 0x1A
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()
	return path


## 1000 lines from far off the picture to far off it, in one stage.
static func far_crack() -> WindscreenCrack:
	var crack := WindscreenCrack.new()
	for i in 1000:
		crack.lines.append(Vector4i(-30000, -30000, 30000, 29000 + i))
	crack.stages.append(1000)
	return crack


## The .CRK records of 32767 lines across the picture, and their header.
static func crack_records() -> PackedByteArray:
	var many := PackedByteArray()
	many.resize(32767 * 8)
	for i in 32767:
		many.encode_s16(i * 8, -32768)
		many.encode_s16(i * 8 + 2, -32768)
		many.encode_s16(i * 8 + 4, 32767)
		many.encode_s16(i * 8 + 6, 32767 - i % 5)
	return many


static func crack_header() -> PackedByteArray:
	var header := PackedByteArray([1, 0, 0, 0])
	header.encode_s16(2, 32767)
	return header


## An archive of 2000 distinct ids that all start at offset 0 of 200 KB.
static func shared_offsets() -> PackedByteArray:
	var count := 2000
	var raw := PackedByteArray()
	raw.resize(6 + count * 8 + 200000)
	raw.encode_u32(0, raw.size())
	raw.encode_u16(4, count)
	for i in count:
		raw.encode_u32(6 + i * 4, 0x30303030 + (i % 10) + ((i / 10) % 10 << 8) + ((i / 100) % 10 << 16) + ((i / 1000) << 24))
	return raw
