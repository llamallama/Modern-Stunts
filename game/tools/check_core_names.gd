extends HeadlessTool
## Fails when core code names a shipped plugin: its id, or an action id it adds
## ("boost.use"). Core is every script outside res://plugins/ and res://tools/.

const SKIP := ["res://plugins", "res://tools"]


func _init() -> void:
	var patterns := _patterns()
	var hits := 0
	for path in _scripts("res://"):
		var lines := FileAccess.get_file_as_string(path).split("\n")
		for n in lines.size():
			for plugin in patterns:
				if patterns[plugin].search(lines[n]) != null:
					print("%s:%d names %s: %s" % [path, n + 1, plugin, lines[n].strip_edges()])
					hits += 1
	print("core names: %d plugins, %d hits" % [patterns.size(), hits])
	finish(1 if hits else 0)


## Plugin id -> a regex for its names. An id with no "_" in it ("boost") is a
## plain word, so it counts only quoted or before "." or ":".
func _patterns() -> Dictionary:
	var out := {}
	for dir in DirAccess.get_directories_at("res://plugins"):
		var cfg := ConfigFile.new()
		if cfg.load("res://plugins/%s/plugin.cfg" % dir) != OK:
			continue
		var id := str(cfg.get_value("plugin", "id", dir))
		var names := PackedStringArray(['["&]%s\\b' % id, "\\b%s[.:]" % id])
		if "_" in id:
			names.append("\\b%s\\b" % id)
		for action in _actions(dir, id):
			names.append("\\b%s\\b" % action.replace(".", "\\."))
		var re := RegEx.new()
		re.compile("|".join(names))
		out[id] = re
	return out


## The "id.name" strings in a plugin's scripts: the action ids it adds.
func _actions(dir: String, id: String) -> PackedStringArray:
	var re := RegEx.new()
	re.compile('"(%s\\.[A-Za-z0-9_]+)"' % id)
	var out := PackedStringArray()
	for path in _scripts("res://plugins/" + dir):
		for m in re.search_all(FileAccess.get_file_as_string(path)):
			if not m.get_string(1) in out:
				out.append(m.get_string(1))
	return out


func _scripts(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	if dir in SKIP:
		return out
	for name in DirAccess.get_files_at(dir):
		if name.ends_with(".gd"):
			out.append(dir.path_join(name))
	for name in DirAccess.get_directories_at(dir):
		if not name.begins_with("."):
			out.append_array(_scripts(dir.path_join(name)))
	return out
