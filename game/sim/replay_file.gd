class_name ReplayFile
extends RefCounted
## A .RPL file, as file_load_replay reads it into td13_rpl_header and what follows it: the 26-byte
## GAMEINFO (gameconfig: the player's car id, paint and gearbox (1 automatic), the opponent's driver
## (0 none), car, paint and gearbox, the track's name, framespersec and game_recordedframes), then the
## track (td14_elem_map_main and td15_terr_map_main, 1802 bytes as in a .TRK), then td16_rpl_buffer:
## one byte per game tick, the input update_gamestate passes to player_op (get_kb_or_joy_flags & 0x33,
## plus 0x10 and 0x20 for the gear keys).
## A replay made with sim or track plugins on (TrackView.race_plugins) has a sidecar beside it
## (not in the original): the same name with the extension RPX (rpx for a lower-case rpl), a ConfigFile
## (docs/formats.md): the plugins' ids and versions, the recorded plugin actions' names in bit order and
## each tick's action bits, the values of their options that change the race (PluginHost.
## option_values_of), which stand in for the settings while it plays, and the track's plugin
## pieces (Track's .TRX values; the .RPL holds their stand-ins), and whether a second player drove the
## opponent's car (human_opponent: [race] human_opponent; the .RPL names its stand-in driver). The .RPL itself stays the original's;
## a vanilla replay has no sidecar, and writing one without plugins removes a sidecar left there. A
## replay is refused (plugin_problem; the menus say why) when its sidecar names a plugin that is not
## running at that version (or failed, or no longer failed), when a sim or track plugin is running
## that it does not name (a vanilla replay with one on), when its track places a piece its plugin
## does not have or a recorded option value cannot be applied (PluginHost.race_option_problem), or
## when its sidecar cannot be read (SidecarText reads it: ConfigFile would build what an untrusted
## file names) or is of another format.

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
## The sidecar's: plugin id -> version (empty: a vanilla replay), the action names by bit, each tick's bits.
var plugins := {}
var action_names := PackedStringArray()
var bits := PackedInt64Array()
## The sidecar's: the opponent menu's second player drove the opponent's car (Race.human_opponent).
var human_opponent := false
## The sidecar's race option values: plugin id -> {key: value}; those of the track's pieces' plugins
## are its track's Track.options too.
var options := {}
## Format 2 has [options.<id>] sections; a sidecar without them is written as format 1.
const SIDECAR_FORMAT := 2


## file_load_replay; null when the file is shorter than its header and track.
static func load_file(path: String) -> ReplayFile:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.size() < HEADER_SIZE + Track.FILE_SIZE:
		push_error("%s: not a replay (%d bytes)" % [path, bytes.size()])
		return null
	var r := from_bytes(bytes)
	if r != null:
		r.read_sidecar(path)
	return r


## The sidecar's path for the replay at `path`: RPX beside an RPL (rpx beside rpl), else ".rpx" added.
static func sidecar_path(path: String) -> String:
	var ext := path.get_extension()
	if ext.to_lower() != "rpl":
		return path + ".rpx"
	return path.get_basename() + "." + ("RPX" if ext == ext.to_upper() else "rpx")


## The sidecar beside `path`, found in either case (a DOS name), "" when there is none.
static func find_sidecar(path: String) -> String:
	var own := sidecar_path(path)
	if FileAccess.file_exists(own):
		return own
	var dir := path.get_base_dir()
	var want := own.get_file().to_lower()
	if DirAccess.dir_exists_absolute(dir):
		for f in DirAccess.get_files_at(dir):
			if f.to_lower() == want:
				return dir.path_join(f)
	return ""


## The sidecar beside `path` read into plugins, action_names and bits (none: as they are, empty).
func read_sidecar(path: String) -> void:
	var file := find_sidecar(path)
	if file.is_empty():
		return
	var cfg: Variant = SidecarText.load_file(file)  # not ConfigFile: it builds what an untrusted file names
	if not (cfg is Dictionary):
		push_warning("%s: its plugin sidecar cannot be read; refused." % file)
		plugins = {"?": "an unreadable sidecar"}
		return
	var format := SidecarText.number(SidecarText.value(cfg, "sidecar", "format", 0))
	if format < 1 or format > SIDECAR_FORMAT:
		push_warning("%s: a sidecar of format %d (this game reads %d); refused." % [file, format, SIDECAR_FORMAT])
		plugins = {"?": "sidecar format %d" % format}
		return
	var listed: Dictionary = cfg.get("plugins", {})
	for id: String in listed:
		plugins[id] = str(listed[id])
	for section: String in cfg:
		if section.begins_with("options.") and section.length() > 8:
			options[section.substr(8)] = (cfg[section] as Dictionary).duplicate()
	var names: Variant = SidecarText.value(cfg, "actions", "names", PackedStringArray())
	action_names = names if names is PackedStringArray else PackedStringArray()
	human_opponent = SidecarText.value(cfg, "race", "human_opponent", false) == true
	var packed := Marshalls.base64_to_raw(str(SidecarText.value(cfg, "ticks", "bits", "")))
	var count := SidecarText.number(SidecarText.value(cfg, "ticks", "count", 0))
	if count > 0 and count <= 0xFFFF and not packed.is_empty():  # game_recordedframes is 16 bits
		bits = packed.decompress(count * 8, FileAccess.COMPRESSION_DEFLATE).to_int64_array()
	if bits.size() < frames:
		bits.resize(frames)
	if cfg.has("track") and track != null:
		track.take_pieces(SidecarText.value(cfg, "track", "versions", {}), SidecarText.value(cfg, "track", "tiles", []))
		if not track.sidecar_problem.is_empty():
			plugins["?"] = track.sidecar_problem
		track.options = {}  # its pieces' plugins' race options: the replay's (a race on its track uses them)
		for id: String in track.plugins:
			if options.has(id):
				track.options[id] = (options[id] as Dictionary).duplicate()


## Writes (or, with no sim or track plugin, removes) the sidecar of the replay written at `path`:
## `versions` (TrackView.race_plugins: PluginHost.sim_plugin_versions as the race began), the action
## names by bit, the first `frames` bits, `track`'s plugin pieces and `option_values` (TrackView.
## race_options: PluginHost.option_values_of as the race began), and `human` (Race.human_opponent).
## Returns 0, or the error of the write or removal.
static func write_sidecar(path: String, versions: Dictionary, names: PackedStringArray, tick_bits: PackedInt64Array, frames: int, track: Track = null, option_values := {}, human := false) -> int:
	var old := find_sidecar(path)
	if versions.is_empty():
		return DirAccess.remove_absolute(old) if not old.is_empty() else 0
	var cfg := ConfigFile.new()
	cfg.set_value("sidecar", "format", SIDECAR_FORMAT if not option_values.is_empty() else 1)
	cfg.set_value("sidecar", "frames", frames)
	for id: String in versions:
		cfg.set_value("plugins", id, str(versions[id]))
	for id: String in option_values:
		for key: String in option_values[id]:
			cfg.set_value("options." + id, key, option_values[id][key])
	cfg.set_value("actions", "names", names)
	if human:
		cfg.set_value("race", "human_opponent", true)
	var kept := tick_bits.slice(0, frames)
	kept.resize(frames)
	cfg.set_value("ticks", "count", frames)
	cfg.set_value("ticks", "bits", Marshalls.raw_to_base64(kept.to_byte_array().compress(FileAccess.COMPRESSION_DEFLATE)))
	if track != null and not track.pieces.is_empty():
		var value := track.pieces_value()
		cfg.set_value("track", "versions", value[0])
		cfg.set_value("track", "tiles", value[1])
	var target := old if not old.is_empty() else sidecar_path(path)
	return cfg.save(target)


## Why this replay cannot be played with the plugins running ("" it can): each plugin its sidecar
## names that is not running, or at another version or failed state (PluginHost.replay_version), then
## each sim or track plugin running (PluginHost.sim_plugin_versions) that it does not name; with
## none, each piece of its track its plugin does not have (TrackRegistry.missing_pieces) and each
## recorded race option value that cannot be applied (PluginHost.race_option_problem).
func plugin_problem(host: PluginHost) -> String:
	var lines := PackedStringArray()
	for id: String in plugins:
		var want := str(plugins[id])
		var info := host.info_of(id) if host != null else null
		if info == null or info.plugin == null:
			lines.append("%s %s (not on)" % [id, want])
		elif PluginHost.replay_version(info) != want:
			lines.append("%s %s (on: %s)" % [id, want, PluginHost.replay_version(info)])
	var now := host.sim_plugin_versions() if host != null else {}
	for id: String in now:
		if not plugins.has(id):
			lines.append("%s %s (on, not in it)" % [id, now[id]])
	if host != null and lines.is_empty():
		lines.append_array(TrackRegistry.missing_pieces(host, track))  # its [track] pieces, which the plugins must have
		lines.append_array(host.race_option_problem(options, plugins))
	return "\n".join(lines)


## The sidecar's bits in this launch's bit order (InputRouter.plugin_bit by name; an action not
## there now is dropped).
func bits_for(router: InputRouter) -> PackedInt64Array:
	if bits.is_empty():
		return PackedInt64Array()
	var map := PackedInt32Array()
	var same := true
	for i in action_names.size():
		var now := router.plugin_bit(action_names[i])
		map.append(now)
		same = same and now == i
	if same:
		return bits.duplicate()
	var out := PackedInt64Array()
	out.resize(bits.size())
	for t in bits.size():
		var b := bits[t]
		var v := 0
		for i in map.size():
			if map[i] >= 0 and b & (1 << i):
				v |= 1 << map[i]
		out[t] = v
	return out


## A replay from its file's bytes (null when too short, or its framespersec below 2).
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
	r.fps = bytes.decode_s8(0x16)  # mov al, byte ptr gameconfig.game_framespersec / cbw (seg005.asm)
	if r.fps < 2:
		return null  # the port divides by fps and fps >> 1 (the original faults the same way)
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
