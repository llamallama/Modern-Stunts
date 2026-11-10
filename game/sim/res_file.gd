class_name ResFile
extends RefCounted
## Stunts resource archive: a table of four-character chunk ids with offsets.
## Load with ResFile.load_file, which also handles packed files.

var chunks := {}


static func load_file(path: String) -> ResFile:
	var raw := FileAccess.get_file_as_bytes(path)
	if raw.is_empty():
		push_error("Cannot read %s" % path)
		return null
	var data := Pack.unpack(raw)
	return parse(data if not data.is_empty() else raw)


static func parse(data: PackedByteArray) -> ResFile:
	if data.size() < 6:
		return null
	var size := data.decode_u32(0)
	var count := data.decode_u16(4)
	var dataoffset := 6 + count * 8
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
