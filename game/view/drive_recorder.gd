class_name DriveRecorder
extends RefCounted
## --record and --replay (debug): a session's flags, keys per tick and events.
## Saved every 20 ticks and on close; see docs/flags.md.

## Longest recording a replay accepts (one hour).
const MAX_TICKS := 72000

var tick := 0
var _inputs: Array[int] = []
var _events: Array[String] = []
var replay_flags := {}
var replay_inputs := PackedInt32Array()
## Tick -> event codes: "c", "1"-"4", "d", "t", "r"; "s" a key ending the start.
var replay_events := {}
var replaying := false
## Frames drawn after the last recorded tick.
var replay_end_frames := 0


func load_replay(path: String) -> void:
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		push_error("Cannot read the recording %s" % path)
		return
	var changes: Array[Vector2i] = []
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
					changes.append(Vector2i(int(f[1]), int(f[2])))
			"e":
				if f.size() >= 3:
					replay_events[int(f[1])] = replay_events.get(int(f[1]), "") + f[2]
			"end":
				if f.size() >= 2:
					end = clampi(int(f[1]), 0, MAX_TICKS)
	replay_inputs.resize(end)
	var value := 0
	var at := 0
	for t in end:
		while at < changes.size() and changes[at].x <= t:
			value = changes[at].y
			at += 1
		replay_inputs[t] = value
	replaying = true


func add_event(code: String) -> void:
	_events.append("e %d %s" % [tick, code])


func add_input(input: int) -> void:
	_inputs.append(input)


func save(flags: Dictionary) -> void:
	var lines: PackedStringArray = ["# stunts recording v1, 20 ticks per second"]
	for name in flags:
		if name != "record" and name != "replay":
			lines.append("flag %s" % name if flags[name] is bool else "flag %s=%s" % [name, flags[name]])
	var last := -1
	for t in _inputs.size():
		if _inputs[t] != last:
			last = _inputs[t]
			lines.append("i %d %d" % [t, last])
	lines.append_array(_events)
	lines.append("end %d" % _inputs.size())
	var file := FileAccess.open(flags["record"], FileAccess.WRITE)
	if file != null:
		file.store_string("\n".join(lines) + "\n")
