class_name ReplayFile
extends RefCounted
## A .RPL file, as file_load_replay reads it into td13_rpl_header and what follows it: the 26-byte
## GAMEINFO (gameconfig: the player's car id, paint and gearbox (1 automatic), the opponent's driver
## (0 none), car, paint and gearbox, the track's name, framespersec and game_recordedframes), then the
## track (td14_elem_map_main and td15_terr_map_main, 1802 bytes as in a .TRK), then td16_rpl_buffer:
## one byte per game tick, the input update_gamestate passes to player_op (get_kb_or_joy_flags & 0x33,
## plus 0x10 and 0x20 for the gear keys).

const HEADER_SIZE := 0x1A
const BUFFER_SIZE := 0x2EE0  # td16_rpl_buffer

var player_car := ""
var player_paint := 0
var player_transmission := 1
var opponent := 0
var opponent_car := ""
var opponent_paint := 0
var opponent_transmission := 0
var track_name := ""
var fps := 20
var frames := 0
var track: Track
var inputs := PackedByteArray()


## file_load_replay; null when the file is shorter than its header and track.
static func load_file(path: String) -> ReplayFile:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.size() < HEADER_SIZE + Track.FILE_SIZE:
		push_error("%s: not a replay (%d bytes)" % [path, bytes.size()])
		return null
	var r := ReplayFile.new()
	r.player_car = _id(bytes, 0)
	r.player_paint = bytes[4]
	r.player_transmission = bytes[5]
	r.opponent = bytes[6]
	r.opponent_car = _id(bytes, 7)
	r.opponent_paint = bytes[11]
	r.opponent_transmission = bytes[12]
	r.track_name = _cstr(bytes, 13, 9)
	r.fps = bytes.decode_u16(0x16)
	r.frames = bytes.decode_u16(0x18)
	r.track = Track.from_bytes(bytes.slice(HEADER_SIZE, HEADER_SIZE + Track.FILE_SIZE))
	r.inputs = bytes.slice(HEADER_SIZE + Track.FILE_SIZE, HEADER_SIZE + Track.FILE_SIZE + r.frames)
	if r.inputs.size() < r.frames:
		r.inputs.resize(r.frames)  # file_read_fatal reads what there is; the buffer's rest stays as it was
	return r


## The four id bytes as text (the original compares the four bytes; an id is up to four letters).
static func _id(bytes: PackedByteArray, at: int) -> String:
	return _cstr(bytes, at, 4)


static func _cstr(bytes: PackedByteArray, at: int, size: int) -> String:
	var out := PackedByteArray()
	for i in size:
		if bytes[at + i] == 0:
			break
		out.append(bytes[at + i])
	return out.get_string_from_ascii()
