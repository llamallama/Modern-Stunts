class_name HeadlessTool
extends SceneTree
## Base of the headless tools (game/tools/*.gd, run with --headless --script): every engine or script
## error logged while one runs (a Logger installed with OS.add_logger; warnings do not count) makes
## `finish` exit 1 where the tool's own verdict was 0. A tool still running a frame after an error,
## such as one whose _init stopped at a script error and so never called `finish`, exits 1 then
## instead of waiting forever. tools/run_tests.sh also gives every tool a time limit.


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


## Installed as the tool is made (a member's initializer: a tool's own _init replaces this class's).
var _errors := _install()
var _finished := false


static func _install() -> ErrorCount:
	var errors := ErrorCount.new()
	OS.add_logger(errors)
	return errors


## The errors logged so far.
func errors_logged() -> int:
	return _errors.count()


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
