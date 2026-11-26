class_name ResFile
extends RefCounted
## Stunts resource archive (docs/formats.md); packed files are unpacked.
## Game folder files go through GameFiles so plugin layers apply.

var chunks := {}


static func load_file(path: String) -> ResFile:
	if GameFiles.covers(path):
		return GameFiles.load_res(path)
	var raw := read_capped(path, Pack.MAX_SIZE)
	if raw.is_empty():
		push_warning("Cannot read %s" % path)
		return null
	return from_bytes(raw)


## The file's bytes, empty when it is missing, unreadable or longer than
## `limit`: the length is checked before anything is read, and nothing logs.
static func read_capped(path: String, limit: int) -> PackedByteArray:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() > limit:
		return PackedByteArray()
	return f.get_buffer(f.get_length())


## The chunks as a plain, unpacked archive, in their order.
func to_bytes() -> PackedByteArray:
	var count := chunks.size()
	var head := 6 + count * 8
	var out := PackedByteArray()
	out.resize(head)
	out.encode_u16(4, count)
	var at := 0
	var i := 0
	for id: String in chunks:
		var name := id.to_ascii_buffer()
		for b in 4:
			out[6 + i * 4 + b] = name[b] if b < name.size() else 0
		out.encode_u32(6 + count * 4 + i * 4, at)
		var data: PackedByteArray = chunks[id]
		out.append_array(data)
		at += data.size()
		i += 1
	out.encode_u32(0, out.size())
	return out


## A file's bytes as a resource archive, unpacked when packed.
static func from_bytes(raw: PackedByteArray) -> ResFile:
	# A plain archive's size low byte can look like a pack type (1 or 2), so
	# a file that states its own length is never unpacked.
	if raw.size() >= 6 and raw.decode_u32(0) == raw.size():
		return parse(raw)
	var data := Pack.unpack(raw)
	return parse(data if not data.is_empty() else raw)


static func parse(data: PackedByteArray) -> ResFile:
	if data.size() < 6:
		return null
	var size := data.decode_u32(0)
	var count := data.decode_u16(4)
	var dataoffset := 6 + count * 8
	if dataoffset > data.size():  # table runs past the file: not an archive
		return null
	var ids: Array[String] = []
	var offsets: Array[int] = []
	for i in count:
		ids.append(data.slice(6 + i * 4, 10 + i * 4).get_string_from_ascii())
		offsets.append(data.decode_u32(6 + count * 4 + i * 4))
	var sorted := offsets.duplicate()
	sorted.sort()
	var end := size - dataoffset
	var upper := {}  # offset -> the next larger offset, else the end
	var above := end
	for i in range(sorted.size() - 1, -1, -1):
		if not upper.has(sorted[i]):
			upper[sorted[i]] = above
			above = sorted[i]
	var res := ResFile.new()
	var copied := 0
	var budget := 2 * data.size() + 0x100000  # chunks sharing an offset overlap
	for i in count:
		var start: int = offsets[i]
		if not res.chunks.has(ids[i]):  # the first of a repeated id, as the asm
			var from := dataoffset + start
			var to := mini(dataoffset + upper[start], data.size())
			if from > dataoffset + upper[start] or from > data.size():  # past the stated or real end
				push_warning("ResFile: chunk %s lies outside the archive; refused." % ids[i])
				return null
			var chunk := data.slice(from, to)
			copied += chunk.size()
			if copied > budget:
				return null
			res.chunks[ids[i]] = chunk
	return res
