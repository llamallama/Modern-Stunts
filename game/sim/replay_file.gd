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
	return from_bytes(bytes)


## A replay from its file's bytes (null when too short).
static func from_bytes(bytes: PackedByteArray) -> ReplayFile:
	if bytes.size() < HEADER_SIZE + Track.FILE_SIZE:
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


## file_write_replay: gameconfig's 13 words (`cfg`: the menus' car, paint, transmission, opp_*, track
## fields; framespersec and game_recordedframes given) into td13_rpl_header, then the header, the
## track (td14, td15) and the first `frames` inputs of td16 written by file_write_fatal. Returns 0, or
## an error code when the file could not be written (file_write_fatal then deletes it).
static func write_file(path: String, cfg: Dictionary, track: Track, inputs: PackedByteArray, fps: int, frames: int) -> int:
	var bytes := PackedByteArray()
	bytes.resize(HEADER_SIZE)
	bytes.fill(0)
	_put_str(bytes, 0, str(cfg.get("car", "")), 4)
	bytes[4] = int(cfg.get("paint", 0))
	bytes[5] = int(cfg.get("transmission", 1))
	bytes[6] = int(cfg.get("opponent", 0))
	var opp_car := str(cfg.get("opp_car", ""))
	if opp_car == "":
		bytes[7] = 0xFF  # game_opponentcarid 0xFF: none chosen
	_put_str(bytes, 7, opp_car, 4)
	bytes[11] = int(cfg.get("opp_paint", 0))
	bytes[12] = int(cfg.get("opp_transmission", 0))
	_put_str(bytes, 13, str(cfg.get("track", "")), 8)
	bytes.encode_u16(0x16, fps)
	bytes.encode_u16(0x18, frames)
	bytes.append_array(track.to_bytes())
	var buffer := inputs.slice(0, frames)
	buffer.resize(frames)
	bytes.append_array(buffer)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_buffer(bytes)
	var err := f.get_error()
	f.close()
	if err != OK:
		DirAccess.remove_absolute(path)
		return err
	return 0


static func _put_str(bytes: PackedByteArray, at: int, s: String, size: int) -> void:
	var b := s.to_ascii_buffer()
	for i in mini(b.size(), size):
		bytes[at + i] = b[i]
