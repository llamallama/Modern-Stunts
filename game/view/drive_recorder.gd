class_name DriveRecorder
extends RefCounted
## --record and --replay (debug): a session's flags, keys per tick and events.
## Saved every 20 ticks and on close; see docs/flags.md.

## Longest recording a replay accepts (one hour).
const MAX_TICKS := 72000

var tick := 0
var _changes := PackedStringArray()
var _count := 0
var _last := -1
var _last_bits := 0
var _events: Array[String] = []
var replay_flags := {}
var replay_inputs := PackedInt32Array()
var replay_bits := PackedInt64Array()
## Tick -> event codes: "c", "1"-"4", "d", "t", "r"; "s" a key ending the start.
var replay_events := {}
var replaying := false
## Frames drawn after the last recorded tick.
var replay_end_frames := 0


func load_replay(path: String) -> void:
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		push_warning("Cannot read the recording %s" % path)
		return
	var change_ticks := PackedInt64Array()
	var change_inputs := PackedInt64Array()
	var change_bits := PackedInt64Array()
	var end := 0
	for line in text.split("\n", false):
		var f := line.split(" ", false)
		if f.size() == 0:
			continue
		match f[0]:
			"flag":
				var parts := line.substr(5).split("=", true, 1)
				replay_flags[parts[0]] = parts[1] if parts.size() > 1 else true
			"i":
				if f.size() >= 3:
					change_ticks.append(int(f[1]))
					change_inputs.append(int(f[2]))
					change_bits.append(int(f[3]) if f.size() > 3 else 0)
			"e":
				if f.size() >= 3:
					replay_events[int(f[1])] = replay_events.get(int(f[1]), "") + f[2]
			"end":
				if f.size() >= 2:
					end = clampi(int(f[1]), 0, MAX_TICKS)
					if int(f[1]) > MAX_TICKS:
						push_error("%s: only %d of %d ticks replay" % [path, MAX_TICKS, int(f[1])])
	replay_inputs.resize(end)
	replay_bits.resize(end)
	var value := 0
	var bits := 0
	var at := 0
	for t in end:
		while at < change_ticks.size() and change_ticks[at] <= t:
			value = change_inputs[at]
			bits = change_bits[at]
			at += 1
		replay_inputs[t] = value
		replay_bits[t] = bits
	replaying = true


func add_event(code: String) -> void:
	_events.append("e %d %s" % [tick, code])


func add_input(input: int, bits := 0) -> void:
	if input != _last or bits != _last_bits:
		_last = input
		_last_bits = bits
		_changes.append("i %d %d %d" % [_count, input, bits])
	_count += 1


func save(flags: Dictionary) -> void:
	var lines: PackedStringArray = ["# stunts recording v1, 20 ticks per second"]
	for name in flags:
		if name != "record" and name != "replay":
			lines.append("flag %s" % name if flags[name] is bool else "flag %s=%s" % [name, flags[name]])
	lines.append_array(_changes)
	lines.append_array(_events)
	lines.append("end %d" % _count)
	var file := FileAccess.open(flags["record"], FileAccess.WRITE)
	if file != null:
		file.store_string("\n".join(lines) + "\n")
