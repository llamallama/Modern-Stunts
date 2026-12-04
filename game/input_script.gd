class_name InputScript
extends Node
## --input-script=FILE or --remote-input=FILE (debug): keys and mouse from a
## followed command file, as real input; commands in docs/flags.md.

const HOLD_MS := 100
## Real time that `screen` and `changed` wait before the game quits with 1.
const TIMEOUT_MS := 60000

var _path := ""
var _offset := 0
var _pending := PackedStringArray()
var _lines_done := 0
var _busy := false
var _mouse := Vector2.ZERO
var _buttons := 0
var _held := {}
var _last_shot: Image
var _log: FileAccess


func _init(path: String) -> void:
	_path = path
	name = "InputScript"
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -1000
	_log = FileAccess.open(path + ".log", FileAccess.WRITE)


func _write_log(text: String) -> void:
	print(text)
	if _log != null:
		_log.store_line(text)
		_log.flush()


func _error(text: String) -> void:
	push_error("input-script: " + text)
	_write_log("error: " + text)


func _process(_delta: float) -> void:
	if _busy:
		return
	if _pending.is_empty():
		_read_new_lines()
	if not _pending.is_empty():
		_run_next()


func _read_new_lines() -> void:
	var file := FileAccess.open(_path, FileAccess.READ)
	if file == null or file.get_length() <= _offset:
		return
	file.seek(_offset)
	var bytes := file.get_buffer(file.get_length() - _offset)
	var end := bytes.rfind(10)  # only whole lines; a line still being written waits
	if end < 0:
		return
	_offset += end + 1
	_pending.append_array(bytes.slice(0, end).get_string_from_utf8().split("\n"))


func _run_next() -> void:
	_busy = true
	var line := _pending[0]
	_pending.remove_at(0)
	var hash := line.find("#")
	if hash >= 0:
		line = line.substr(0, hash)
	line = line.strip_edges()
	if not line.is_empty():
		_write_log("%d: %s" % [_lines_done + 1, line])
		await _run(line)
	_lines_done += 1
	var ack := FileAccess.open(_path + ".ack", FileAccess.WRITE)
	if ack != null:
		ack.store_string("%d\n" % _lines_done)
	_busy = false


func _run(line: String) -> void:
	var f := line.split(" ", false)
	var cmd := f[0]
	var rest := line.substr(cmd.length()).strip_edges()
	match cmd:
		"key":
			var k := _keycode(f[1]) if f.size() > 1 else KEY_NONE
			if k != KEY_NONE:
				_key(k, true)
				await _wait_ms(int(f[2]) if f.size() > 2 else HOLD_MS)
				_key(k, false)
		"down", "up":
			var k := _keycode(f[1]) if f.size() > 1 else KEY_NONE
			if k != KEY_NONE:
				_key(k, cmd == "down")
		"type":
			for ch in rest:
				var code := ch.unicode_at(0)
				var k: Key = (ch.to_upper().unicode_at(0) if code < 128 else KEY_NONE) as Key
				_key(k, true, code)
				await NextFrame.of(get_tree())
				_key(k, false, code)
				await NextFrame.of(get_tree())
		"mouse":
			if f.size() > 2:
				_move(_from_screen(Vector2(float(f[1]), float(f[2]))))
		"mouse_px":
			if f.size() > 2:
				_move(Vector2(float(f[1]), float(f[2])))
		"click":
			var i := 1
			var button := MOUSE_BUTTON_LEFT
			if f.size() > i and f[i] in ["left", "right"]:
				button = MOUSE_BUTTON_LEFT if f[i] == "left" else MOUSE_BUTTON_RIGHT
				i += 1
			if f.size() > i + 1:
				_move(_from_screen(Vector2(float(f[i]), float(f[i + 1]))))
				i += 2
				await NextFrame.of(get_tree())
			_button(button, true)
			await _wait_ms(int(f[i]) if f.size() > i else HOLD_MS)
			_button(button, false)
		"mouse_down", "mouse_up":
			var button := MOUSE_BUTTON_RIGHT if f.size() > 1 and f[1] == "right" else MOUSE_BUTTON_LEFT
			_button(button, cmd == "mouse_down")
		"wait":
			await _wait_ms(int(f[1]) if f.size() > 1 else 0)
		"screen":
			await _until(func() -> bool: return (get_parent() as Game).waiting_screen() == rest, line)
		"changed":
			if _last_shot == null:
				_error("changed before any shot")
			else:
				await _until(func() -> bool: return _window_image().get_data() != _last_shot.get_data(), line)
		"frames":
			for n in (int(f[1]) if f.size() > 1 else 1):
				await NextFrame.of(get_tree())
		"shot":
			await RenderingServer.frame_post_draw
			var img := _window_image()
			_last_shot = img
			var file := LaunchFlags.from_start_dir(rest)
			var dir := file.get_base_dir()
			if dir != "":
				DirAccess.make_dir_recursive_absolute(dir)
			if img.save_png(file) != OK:
				_error("cannot save %s" % file)
		"menu_shot":
			await NextFrame.of(get_tree())
			var frame := (get_parent() as Game).menu_frame()
			var file := LaunchFlags.from_start_dir(rest)
			if frame == null:
				_error("no menu screen for %s" % file)
			else:
				DirAccess.make_dir_recursive_absolute(file.get_base_dir())
				if frame.save_png(file) != OK:
					_error("cannot save %s" % file)
		"log":
			_write_log(rest)
		"quit":
			get_tree().quit()
		"close":  # as the window's close button: Game's close request, then quit
			get_tree().root.propagate_notification(NOTIFICATION_WM_CLOSE_REQUEST)
			get_tree().quit()
		_:
			_error("unknown command: %s" % line)


func _window_image() -> Image:
	return get_viewport().get_texture().get_image()


## Frames until `done`; past TIMEOUT_MS the game quits with 1 and runs no
## further command, which could quit with 0 instead.
func _until(done: Callable, what: String) -> void:
	var end := Time.get_ticks_msec() + TIMEOUT_MS
	while not done.call():
		if Time.get_ticks_msec() >= end:
			_error("%s: timed out after %d ms" % [what, TIMEOUT_MS])
			set_process(false)
			get_tree().quit(1)
			return
		await NextFrame.of(get_tree())


func _wait_ms(ms: int) -> void:
	var t := 0.0
	while t * 1000.0 < ms:
		await NextFrame.of(get_tree())
		t += get_process_delta_time()


func _keycode(name: String) -> Key:
	var aliases := {"esc": "Escape", "return": "Enter", "ctrl": "Ctrl", "control": "Ctrl"}
	name = aliases.get(name.to_lower(), name)
	var k := OS.find_keycode_from_string(name)
	if k == KEY_NONE:
		k = OS.find_keycode_from_string(name.capitalize())
	if k == KEY_NONE:
		_error("unknown key: %s" % name)
	return k


func _key(k: Key, pressed: bool, unicode := -1) -> void:
	if pressed:
		_held[k] = true
	else:
		_held.erase(k)
	var e := InputEventKey.new()
	e.keycode = k
	e.physical_keycode = k
	e.pressed = pressed
	e.shift_pressed = _held.has(KEY_SHIFT)
	e.ctrl_pressed = _held.has(KEY_CTRL)
	e.alt_pressed = _held.has(KEY_ALT)
	if unicode < 0:
		unicode = 0
		if k == KEY_SPACE or (k >= 0x21 and k < 0x7F):
			unicode = k
			if k >= KEY_A and k <= KEY_Z and not e.shift_pressed:
				unicode = k + 32
	e.unicode = unicode
	Input.parse_input_event(e)


## The middle of 320x200 pixel `p`, as MenuScreen.to_screen maps it.
func _from_screen(p: Vector2) -> Vector2:
	var view := get_viewport().get_visible_rect().size
	var px := ViewRegistry.original_pixel(view)
	return ViewRegistry.original_rect(view).position + (p + Vector2(0.5, 0.5)) * px


func _move(pos: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = pos
	e.global_position = pos
	e.relative = pos - _mouse
	e.button_mask = _buttons
	_mouse = pos
	Input.parse_input_event(e)


func _button(button: MouseButton, pressed: bool) -> void:
	var bit := 1 << (button - 1)
	_buttons = (_buttons | bit) if pressed else (_buttons & ~bit)
	var e := InputEventMouseButton.new()
	e.button_index = button
	e.pressed = pressed
	e.position = _mouse
	e.global_position = _mouse
	e.button_mask = _buttons
	Input.parse_input_event(e)
