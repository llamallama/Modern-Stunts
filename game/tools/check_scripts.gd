extends HeadlessTool
## Compiles every script of the project (the export does not), so parse and type errors show up as
## "SCRIPT ERROR" lines. Prints "scripts: N loaded, M failed". Run headless from game/.


func _init() -> void:
	var failed := 0
	var paths := _scripts("res://")
	for path in paths:
		var script := load(path) as GDScript
		# an @abstract class compiles but cannot be instantiated
		if script == null or not (script.can_instantiate() or script.is_abstract()):
			print("FAILED ", path)
			failed += 1
	print("scripts: %d loaded, %d failed" % [paths.size(), failed])
	finish(1 if failed else 0)


func _scripts(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	for name in DirAccess.get_files_at(dir):
		if name.ends_with(".gd"):
			out.append(dir.path_join(name))
	for name in DirAccess.get_directories_at(dir):
		if not name.begins_with("."):
			out.append_array(_scripts(dir.path_join(name)))
	return out
