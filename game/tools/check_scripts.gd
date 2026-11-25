extends HeadlessTool
## Compiles every script of the project, which the export does not, so parse
## and type errors show up as "SCRIPT ERROR" lines.


func _init() -> void:
	var failed := 0
	var paths := scripts("res://")
	for path in paths:
		var script := load(path) as GDScript
		# an @abstract class compiles but cannot be instantiated
		if script == null or not (script.can_instantiate() or script.is_abstract()):
			print("FAILED ", path)
			failed += 1
	print("scripts: %d loaded, %d failed" % [paths.size(), failed])
	finish(1 if failed else 0)
