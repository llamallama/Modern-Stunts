class_name Track
extends RefCounted
## Parsed Stunts .TRK file: 30x30 grid of items and terrain, plus skybox.
## Both grids are stored in file order; index with row * SIZE + col.

const SIZE := 30
const FILE_SIZE := 1802

var items := PackedByteArray()
var terrain := PackedByteArray()
var skybox := 0


static func load_file(path: String) -> Track:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.size() != FILE_SIZE:
		push_error("%s: expected %d bytes, got %d" % [path, FILE_SIZE, bytes.size()])
		return null
	var track := Track.new()
	track.items = bytes.slice(0, SIZE * SIZE)
	track.skybox = bytes[SIZE * SIZE]
	track.terrain = bytes.slice(SIZE * SIZE + 1, SIZE * SIZE + 1 + SIZE * SIZE)
	return track
