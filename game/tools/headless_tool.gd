class_name HeadlessTool
extends SceneTree
## Base of the headless tools: any engine or script error (not warnings) makes
## them exit 1, even one that stopped _init before it called `finish`.


class ErrorCount:
	extends Logger
	var errors := 0
	var _lock := Mutex.new()

	func _log_error(_function: String, _file: String, _line: int, _code: String, _rationale: String,
			_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		_lock.lock()
		errors += 1
		_lock.unlock()

	func count() -> int:
		_lock.lock()
		var n := errors
		_lock.unlock()
		return n


## A member initializer, since a tool's own _init replaces this class's.
var _errors := _install()
var _finished := false


static func _install() -> ErrorCount:
	var errors := ErrorCount.new()
	OS.add_logger(errors)
	return errors


## Every .gd file under `dir`, skipping dot folders and any path in `skip`.
static func scripts(dir: String, skip: Array = []) -> PackedStringArray:
	var out := PackedStringArray()
	for name in DirAccess.get_files_at(dir):
		if name.ends_with(".gd") and not dir.path_join(name) in skip:
			out.append(dir.path_join(name))
	for name in DirAccess.get_directories_at(dir):
		if not name.begins_with(".") and not dir.path_join(name) in skip:
			out.append_array(scripts(dir.path_join(name), skip))
	return out


func errors_logged() -> int:
	return _errors.count()


## True once an error was logged, after ending the tool with 1; loops that
## never yield a frame call it each tick, since _process cannot run.
func stop_on_error() -> bool:
	if _finished or _errors.count() == 0:
		return _finished
	print("stopped after an error")
	finish(1)
	return true


## Ends the tool with `code`, or with 1 when it was 0 and an error was logged.
func finish(code := 0) -> void:
	var errors := _errors.count()
	if errors > 0 and code == 0:
		print("%d engine or script errors logged" % errors)
		code = 1
	_finished = true
	quit(code)


func _process(_delta: float) -> bool:
	if not _finished and _errors.count() > 0:
		print("stopped after an error")
		finish(1)
	return false
