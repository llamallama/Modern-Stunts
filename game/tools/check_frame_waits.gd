extends HeadlessTool
## Fails when game or plugin code waits on the engine's frame signals itself:
## every wait goes through NextFrame.of, which stops once the game quits.

const SKIP := ["res://tools", "res://next_frame.gd"]


func _init() -> void:
	var re := RegEx.new()
	re.compile("await\\b.*\\b(process_frame|physics_frame)\\b")
	var hits := 0
	for path in _scripts("res://"):
		var lines := FileAccess.get_file_as_string(path).split("\n")
		for n in lines.size():
			if re.search(lines[n]) != null:
				print("%s:%d waits on the engine, not NextFrame.of: %s" % [path, n + 1, lines[n].strip_edges()])
				hits += 1
	print("frame waits: %d outside NextFrame.of" % hits)
	finish(1 if hits else 0)


func _scripts(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	for name in DirAccess.get_files_at(dir):
		if name.ends_with(".gd") and not dir.path_join(name) in SKIP:
			out.append(dir.path_join(name))
	for name in DirAccess.get_directories_at(dir):
		if not name.begins_with(".") and not dir.path_join(name) in SKIP:
			out.append_array(_scripts(dir.path_join(name)))
	return out
