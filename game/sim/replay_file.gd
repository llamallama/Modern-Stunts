class_name ReplayFile
extends RefCounted
## A .RPL and its .RPX plugin sidecar (docs/formats.md). Each input byte is what
## update_gamestate passes to player_op (get_kb_or_joy_flags & 0x33).

const HEADER_SIZE := 0x1A
## The header, the track and the most frames its 16-bit count can state.
const MAX_FILE_SIZE := 0x1A + 1802 + 0xFFFF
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
## Sidecar: plugin id -> version (empty: vanilla), action names, tick bits.
var plugins := {}
var action_names := PackedStringArray()
var bits := PackedInt64Array()
## Sidecar: a second player drove the opponent's car (Race.human_opponent).
var human_opponent := false
## Sidecar race option values: plugin id -> {key: value}; the track's pieces'
## plugins' values are copied to Track.options too.
var options := {}
## Format 2 has [options.<id>] sections; a sidecar without them is written as 1.
const SIDECAR_FORMAT := 2


## file_load_replay; null when the file is shorter than its header and track.
static func load_file(path: String) -> ReplayFile:
	var bytes := ResFile.read_capped(path, MAX_FILE_SIZE)
	if bytes.size() < HEADER_SIZE + Track.FILE_SIZE:
		push_warning("%s: not a replay" % path)
		return null
	var r := from_bytes(bytes)
	if r != null:
		r.read_sidecar(path)
	return r


## RPX beside an RPL (rpx beside rpl), else ".rpx" appended.
static func sidecar_path(path: String) -> String:
	var ext := path.get_extension()
	if ext.to_lower() != "rpl":
		return path + ".rpx"
	return path.get_basename() + "." + ("RPX" if ext == ext.to_upper() else "rpx")


## The sidecar beside `path` in either case (DOS names), "" when there is none.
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


## The opponent's car id, empty when the replay has no opponent.
func opponent_car_or_none() -> String:
	return opponent_car if opponent != 0 else ""


## The sidecar beside `path` into plugins, options, action_names and bits.
func read_sidecar(path: String) -> void:
	var file := find_sidecar(path)
	if file.is_empty():
		return
	var cfg: Variant = SidecarText.load_file(file)  # not ConfigFile: untrusted file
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
	if not _names_fit(action_names):
		push_warning("%s: its action names do not fit the plugin bits; refused." % file)
		action_names = PackedStringArray()
		plugins = {"?": "an unreadable sidecar"}
		return
	var opponent: Variant = SidecarText.value(cfg, "race", "human_opponent", false)
	if opponent is bool:
		human_opponent = opponent
	else:
		plugins["?"] = "a malformed race setting"
	var text := str(SidecarText.value(cfg, "ticks", "bits", ""))
	var packed := Marshalls.base64_to_raw(text) if _is_base64(text) else PackedByteArray()
	var count := SidecarText.number(SidecarText.value(cfg, "ticks", "count", 0))
	if count > 0 and count <= 0xFFFF and not packed.is_empty():  # game_recordedframes is 16 bits
		var raw := Inflate.run(packed, count * 8)
		if raw.size() == count * 8:
			bits = raw.to_int64_array()
	if (cfg.has("ticks") or not action_names.is_empty()) and bits.size() < frames:
		plugins["?"] = "unreadable tick bits"
	if bits.size() < frames:
		bits.resize(frames)
	if cfg.has("track") and track != null:
		track.take_pieces(SidecarText.value(cfg, "track", "versions", {}), SidecarText.value(cfg, "track", "tiles", []))
		if not track.sidecar_problem.is_empty():
			plugins["?"] = track.sidecar_problem
		track.options = {}  # the replay's values, for a race on its track
		for id: String in track.plugins:
			if options.has(id):
				track.options[id] = (options[id] as Dictionary).duplicate()


static func _is_base64(text: String) -> bool:
	if text.length() % 4 != 0:
		return false
	for i in text.length():
		var c := text.unicode_at(i)
		var ok := (c >= 48 and c <= 57) or (c >= 65 and c <= 90) or (c >= 97 and c <= 122) \
				or c == 43 or c == 47 or (c == 61 and i >= text.length() - 2)
		if not ok:
			return false
	return true


## Writes, or with empty `versions` removes, the replay's sidecar; `versions`
## and `option_values` are as the race began. Returns the error, 0 for none.
static func write_sidecar(path: String, versions: Dictionary, names: PackedStringArray, tick_bits: PackedInt64Array, frames: int, track: Track = null, option_values := {}, human := false) -> int:
	var old := find_sidecar(path)
	if versions.is_empty():
		return DirAccess.remove_absolute(old) if not old.is_empty() else 0
	if SafeWrite.any_link([old, sidecar_path(path)]):
		return ERR_FILE_NO_PERMISSION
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


## Why this replay cannot play with the plugins running, one line each ("Name:
## On" or "Name: Off"); "" when it can. Pieces and options come once they match.
func plugin_problem(host: PluginHost) -> String:
	var lines := PackedStringArray()
	for id: String in plugins:
		var want := str(plugins[id])
		var info := host.info_of(id) if host != null else null
		var name := info.name if info != null else id
		if info == null or info.plugin == null:
			lines.append("%s: On" % name)
		elif PluginHost.replay_version(info) != want:
			lines.append("%s %s: On" % [name, want])  # another version is on
	var now := host.sim_plugin_versions() if host != null else {}
	for id: String in now:
		if not plugins.has(id):
			lines.append("%s: Off" % host.info_of(id).name)
	if host != null and lines.is_empty():
		lines.append_array(TrackRegistry.missing_pieces(host, track))
		lines.append_array(host.race_option_problem(options, plugins))
	return "\n".join(lines)


## The switches that make the running plugins this replay's: [on, off] lists of
## PluginInfo; [] when none do (a plugin missing, failed or another version).
func plugin_switches(host: PluginHost) -> Array:
	if host == null:
		return []
	var on: Array[PluginInfo] = []
	var off: Array[PluginInfo] = []
	for id: String in plugins:
		var info := host.info_of(id)
		if info == null or not info.problem.is_empty() or info.version != str(plugins[id]):
			return []
		if info.plugin == null:
			on.append(info)
		elif PluginHost.replay_version(info) != str(plugins[id]):
			return []
	for id: String in host.sim_plugin_versions():
		if not plugins.has(id):
			off.append(host.info_of(id))
	if on.is_empty() and off.is_empty():
		return []
	return [on, off]


## At most the plugin bits, none named twice (a freed bit is an empty name).
static func _names_fit(names: PackedStringArray) -> bool:
	if names.size() > InputRouter.PLUGIN_BITS:
		return false
	var seen := {}
	for n in names:
		if n != "" and seen.has(n):
			return false
		seen[n] = true
	return true


## The sidecar's bits in this launch's order (InputRouter.plugin_bit by name);
## actions missing now are dropped.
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
	var used := PackedInt32Array()
	for i in map.size():
		if map[i] >= 0:
			used.append(i)
	var out := PackedInt64Array()
	out.resize(bits.size())
	for t in bits.size():
		var b := bits[t]
		var v := 0
		for i in used:
			if b & (1 << i):
				v |= 1 << map[i]
		out[t] = v
	return out


## A replay from its bytes; null when too short or framespersec is below 2.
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
	r.fps = bytes.decode_s8(0x16)  # game_framespersec / cbw (seg005.asm)
	if r.fps < 2:
		return null  # fps and fps >> 1 are divisors (the original faults)
	r.frames = bytes.decode_u16(0x18)
	r.track = Track.from_bytes(bytes.slice(HEADER_SIZE, HEADER_SIZE + Track.FILE_SIZE))
	r.inputs = bytes.slice(HEADER_SIZE + Track.FILE_SIZE, HEADER_SIZE + Track.FILE_SIZE + r.frames)
	if r.inputs.size() < r.frames:
		r.inputs.resize(r.frames)  # file_read_fatal reads what there is
	return r


## The four id bytes as text, up to four letters.
static func _id(bytes: PackedByteArray, at: int) -> String:
	return _cstr(bytes, at, 4)


static func _cstr(bytes: PackedByteArray, at: int, size: int) -> String:
	var out := PackedByteArray()
	for i in size:
		if bytes[at + i] == 0:
			break
		out.append(bytes[at + i])
	return out.get_string_from_ascii()


## file_write_replay: the menus' `cfg` as header, track, first `frames` inputs.
## Returns an error code, 0 for none; file_write_fatal deletes a failed file.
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
	if SafeWrite.is_link(path):
		return ERR_FILE_NO_PERMISSION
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
