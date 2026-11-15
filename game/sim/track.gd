class_name Track
extends RefCounted
## Parsed Stunts .TRK file: 30x30 grid of items and terrain, plus skybox.
## Both grids are stored in file order; index with row * SIZE + col.

const SIZE := 30
const FILE_SIZE := 1802

var items := PackedByteArray()
var terrain := PackedByteArray()
var skybox := 0
## The file's last byte (td15_terr_map_main's 901st), kept for a replay file.
var tail := 0


static func load_file(path: String) -> Track:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.size() != FILE_SIZE:
		push_error("%s: expected %d bytes, got %d" % [path, FILE_SIZE, bytes.size()])
		return null
	return from_bytes(bytes)


## A track from its file's 1802 bytes (a .TRK, or td14 and td15 in a replay file).
static func from_bytes(bytes: PackedByteArray) -> Track:
	var track := Track.new()
	track.items = bytes.slice(0, SIZE * SIZE)
	track.skybox = bytes[SIZE * SIZE]
	track.terrain = bytes.slice(SIZE * SIZE + 1, SIZE * SIZE + 1 + SIZE * SIZE)
	track.tail = bytes[FILE_SIZE - 1]
	return track


## The file's 1802 bytes.
func to_bytes() -> PackedByteArray:
	var bytes := items.duplicate()
	bytes.append(skybox)
	bytes.append_array(terrain)
	bytes.append(tail)
	return bytes
