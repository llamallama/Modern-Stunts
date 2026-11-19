class_name DriveRecorder
extends RefCounted
## Recording and replay of a drive (debug only). `--record=FILE` writes the keys of a
## normal play session per game tick, with the camera and restart keys as events, when
## the window closes (and every 20 ticks); `--replay=FILE` plays it back with the
## session's flags. For a capture: `stunts --write-movie out.avi --fixed-fps 60 -- --replay=FILE`
## (Godot's Movie Maker steps a fixed time per frame, so the replay is repeatable). Movie Maker records at project.godot's window size override, 1920x1440 (a window of
## another shape cropped to it); for another size, an override.cfg beside the executable with [display]
## window/size/window_width_override and window_height_override.

## The game tick being recorded or replayed.
var tick := 0
var _inputs: Array[int] = []
var _events: Array[String] = []
## The flags of the recorded session.
var replay_flags := {}
## The input of every recorded tick.
var replay_inputs := PackedInt32Array()
## Tick -> the event codes of that tick ("c", "1"-"4", "d", "t", "r", "s" for a key that ended the start sequence).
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
				changes.append(Vector2i(int(f[1]), int(f[2])))
			"e":
				replay_events[int(f[1])] = replay_events.get(int(f[1]), "") + f[2]
			"end":
				end = int(f[1])
	replay_inputs.resize(end)
	var value := 0
	var at := 0
	for t in end:
		while at < changes.size() and changes[at].x <= t:
			value = changes[at].y
			at += 1
		replay_inputs[t] = value
	replaying = true


## A camera or restart key at the current tick.
func add_event(code: String) -> void:
	_events.append("e %d %s" % [tick, code])


## The input of the current tick.
func add_input(input: int) -> void:
	_inputs.append(input)


## Writes the recording to flags["record"]: the session's flags, input changes, events and the length.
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
