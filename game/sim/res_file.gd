class_name ResFile
extends RefCounted
## Stunts resource archive: a table of four-character chunk ids with offsets.
## Load with ResFile.load_file, which also handles packed files; a file of the game folder comes
## through GameFiles (plugin layers, single chunks), the plain read without plugins.

var chunks := {}


static func load_file(path: String) -> ResFile:
	if GameFiles.covers(path):
		return GameFiles.load_res(path)
	var raw := FileAccess.get_file_as_bytes(path)
	if raw.is_empty():
		push_error("Cannot read %s" % path)
		return null
	return from_bytes(raw)


## The chunks as a plain archive (size u32, count u16, the ids, the offsets, the data), in their
## order (GameFiles.bytes, OpponentData's memory of a driver given chunk by chunk).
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
	# a plain archive starts with its own size; its first byte can look like a packed file's type byte
	# (a size whose low byte is 1 or 2), so a file that states its own length is never unpacked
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
	if dataoffset > data.size():  # the table of ids and offsets runs past the file: not an archive
		return null
	var ids: Array[String] = []
	var offsets: Array[int] = []
	for i in count:
		ids.append(data.slice(6 + i * 4, 10 + i * 4).get_string_from_ascii())
		offsets.append(data.decode_u32(6 + count * 4 + i * 4))
	var sorted := offsets.duplicate()
	sorted.sort()
	var res := ResFile.new()
	for i in count:
		var start: int = offsets[i]
		var next := size - dataoffset
		for o in sorted:
			if o > start:
				next = o
				break
		res.chunks[ids[i]] = data.slice(dataoffset + start, dataoffset + next)
	return res
