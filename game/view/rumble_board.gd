class_name RumbleBoard
extends Control
## --rumble-board (debug): Controllers' race rumbles and each controller
## type's profile on sliders, each played on one controller; Save: SAVE.

const SAVE := "user://rumble_board.json"
const TICK := 0.05

var game: Game
var pads: Controllers
## Scenario id -> {label, kind ("hold", "once", "landing"), values {name: v}}.
var _scenarios := {}
var _order: Array[String] = []
## Device -> {scenario id: true} held; device -> a landing's ticks left.
var _holding := {}
var _thump_left := {}
var _accum := 0.0
var _devices_box: VBoxContainer
var _profiles_box: VBoxContainer
var _status: Label
## Holds the board's controls; rebuilt to show new numbers.
var _ui: Control


func _init(owner: Game) -> void:
	game = owner


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var flags := LaunchFlags.read()
	var size := str(flags.get("window", "")).split("x")
	if size.size() == 2:
		get_window().mode = Window.MODE_WINDOWED
		get_window().size = Vector2i(int(size[0]), int(size[1]))
	_scale_to_window()
	get_window().size_changed.connect(_scale_to_window)
	game.settings.path = ""  # nothing the board changes is kept as a setting
	var router := InputRouter.new(game.settings)
	add_child(router)
	pads = Controllers.new(game, router, game.settings)
	_defaults()
	_load()
	_build_ui()
	Input.joy_connection_changed.connect(func(_d: int, _c: bool) -> void: _rebuild.call_deferred())


func _exit_tree() -> void:
	if pads != null:
		pads.stop_rumble()
		pads.quit()


## Scaled 1x per 720 window rows, as the soundboard is.
func _scale_to_window() -> void:
	get_window().content_scale_factor = maxf(1.0, get_window().size.y / 720.0)


## The numbers the game uses now (Controllers' constants).
func _defaults() -> void:
	_scenarios.clear()
	_order.clear()
	var w := Controllers.WALL_RUMBLE
	_add("wall", "Wall scrape", "hold", {"weak": w.x, "strong": w.y})
	_add("landing", "Hard landing", "landing", {"weak": Controllers.LANDING_WEAK,
		"strong soft": Controllers.LANDING_STRONG.x, "strong hard": Controllers.LANDING_STRONG.y,
		"ticks": Controllers.LANDING_TICKS, "fall": 0.5})
	for surface: int in [1, 2, 3, 4]:
		var skid: Vector2 = Controllers.SKID_RUMBLE[surface]
		_add("skid_%d" % surface, "Skid on " + _surface(surface), "hold", {"weak": skid.x, "strong": skid.y})
	for surface: int in [2, 4]:
		var rough: Vector2 = Controllers.ROUGH_RUMBLE[surface]
		_add("rough_%d" % surface, "Driving on " + _surface(surface), "hold",
			{"weak": rough.x, "strong": rough.y, "speed": 1.0})
	for kind: int in [1, 2, 3]:
		var end: Array = Controllers.END_RUMBLE[kind]
		_add("end_%d" % kind, ["", "Crash", "Into water", "Finish"][kind], "once",
			{"weak": end[0], "strong": end[1], "seconds": end[2]})


func _add(id: String, label: String, kind: String, values: Dictionary) -> void:
	_scenarios[id] = {"label": label, "kind": kind, "values": values}
	_order.append(id)


static func _surface(id: int) -> String:
	return ["", "road", "dirt", "ice", "grass"][id]


## A slider's range by the value's name.
static func _range(name: String) -> Vector2:
	match name:
		"ticks":
			return Vector2(1, 10)
		"seconds":
			return Vector2(0.05, 2.0)
		"curve":
			return Vector2(0.2, 3.0)
		"gain":
			return Vector2(0.0, 2.0)
		"dead zone":
			return Vector2(0.0, 0.5)
	return Vector2(0.0, 1.0)


func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui = Control.new()
	_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_ui)
	var bg := ColorRect.new()
	bg.color = Color(0.3, 0.3, 0.3)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui.add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	_ui.add_child(margin)
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 10)
	margin.add_child(page)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	var title := Label.new()
	title.text = "Rumble board"
	title.add_theme_font_size_override("font_size", 28)
	top.add_child(title)
	_button(top, "Stop all", _stop_all)
	_button(top, "Save", _save)
	_button(top, "Game's numbers", func() -> void:
		_stop_all()
		_defaults()
		_rebuild())
	_status = Label.new()
	top.add_child(_status)
	page.add_child(top)
	_devices_box = VBoxContainer.new()
	page.add_child(_devices_box)
	var columns := HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 24)
	page.add_child(columns)
	columns.add_child(_scroll(_scenarios_column()))
	_profiles_box = VBoxContainer.new()
	columns.add_child(_scroll(_profiles_box))
	_show_devices()


func _rebuild() -> void:
	_ui.queue_free()
	_build_ui()


func _scroll(inner: Control) -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(inner)
	return scroll


func _scenarios_column() -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.add_child(_heading("Rumbles, as on a PS4"))
	for id in _order:
		var s: Dictionary = _scenarios[id]
		var row := HBoxContainer.new()
		var label := Label.new()
		label.text = s["label"]
		label.custom_minimum_size.x = 170
		row.add_child(label)
		for d: int in pads.devices():
			_play_button(row, id, d)
		box.add_child(row)
		var values: Dictionary = s["values"]
		for name: String in values:
			box.add_child(_slider(name, values, name))
	return box


## Plays scenario `id` on device `d` alone: held ones until pressed again.
func _play_button(row: HBoxContainer, id: String, d: int) -> void:
	var v: Dictionary = _scenarios[id]["values"]
	var b := _button(row, _short_name(d), Callable())
	b.custom_minimum_size.x = 150
	match str(_scenarios[id]["kind"]):
		"hold":
			b.toggle_mode = true
			b.button_pressed = _holding.get(d, {}).has(id)
			b.toggled.connect(func(on: bool) -> void:
				var held: Dictionary = _holding.get_or_add(d, {})
				if on:
					held[id] = true
				else:
					held.erase(id))
		"landing":
			b.pressed.connect(func() -> void: _thump_left[d] = int(v["ticks"]))
		"once":
			b.pressed.connect(func() -> void: pads.rumble(v["weak"], v["strong"], v["seconds"], d))


## The controller type's name without its bracketed part.
func _short_name(d: int) -> String:
	return str(pads.entry_of(d).get("name", "Controller")).get_slice(" (", 0)


## A row per connected controller and its type.
func _show_devices() -> void:
	if _devices_box == null:
		return
	for child in _devices_box.get_children():
		child.queue_free()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	var types := []
	for d: int in pads.devices():
		var entry := pads.entry_of(d)
		var info := Label.new()
		info.text = "%d: %s (%s)" % [d, Input.get_joy_name(d), entry.get("id", "?")]
		row.add_child(info)
		if not str(entry.get("id", "")) in types:
			types.append(str(entry.get("id", "")))
	if pads.devices().is_empty():
		var none := Label.new()
		none.text = "No controller connected"
		row.add_child(none)
	_devices_box.add_child(row)
	_show_profiles(types)


## Each connected type's profile; editing it changes controllers.json's entry
## in memory, so every controller of that type plays it at once.
func _show_profiles(types: Array) -> void:
	for child in _profiles_box.get_children():
		child.queue_free()
	_profiles_box.add_child(_heading("Controller profiles"))
	for d: int in pads.devices():
		var entry := pads.entry_of(d)
		if not str(entry.get("id", "")) in types:
			continue
		types.erase(str(entry.get("id", "")))
		var feel := _feel_of(entry)
		_profiles_box.add_child(_heading(str(entry.get("name", "Controller"))))
		for motor in ["weak", "strong"]:
			var parts: Array = feel[motor]
			for i in 3:
				var name: String = ["dead zone", "curve", "gain"][i]
				_profiles_box.add_child(_slider("%s %s" % [motor, name], parts, i, name))
		_profiles_box.add_child(_slider("blend", feel, "blend"))


## The entry's rumble, made whole: a missing motor passes values as they are.
static func _feel_of(entry: Dictionary) -> Dictionary:
	var feel: Dictionary = entry.get("rumble", {})
	for motor in ["weak", "strong"]:
		if not (feel.get(motor) is Array) or (feel[motor] as Array).size() != 3:
			feel[motor] = [0.0, 1.0, 1.0]
	if not feel.has("blend"):
		feel["blend"] = 0.0
	entry["rumble"] = feel
	return feel


## A slider over `holder[key]`; `kind` picks the range (the key's own name).
func _slider(label_text: String, holder: Variant, key: Variant, kind := "") -> HBoxContainer:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = "    " + label_text
	label.custom_minimum_size.x = 170
	row.add_child(label)
	var span := _range(kind if kind != "" else str(key))
	var slider := HSlider.new()
	slider.min_value = span.x
	slider.max_value = span.y
	slider.step = 1.0 if str(key) == "ticks" else 0.01
	slider.value = float(holder[key])
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.custom_minimum_size.x = 200
	row.add_child(slider)
	var shown := Label.new()
	shown.custom_minimum_size.x = 50
	shown.text = "%.2f" % slider.value
	row.add_child(shown)
	slider.value_changed.connect(func(v: float) -> void:
		holder[key] = v
		shown.text = "%.2f" % v)
	return row


func _heading(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 22)
	return label


func _button(parent: Control, text: String, run: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(90, 32)
	if run.is_valid():
		b.pressed.connect(run)
	parent.add_child(b)
	return b


func _stop_all() -> void:
	_holding.clear()
	_thump_left.clear()
	pads.stop_rumble()
	_rebuild.call_deferred()


## The game's tick: the strongest of what plays, a pulse of CAR_PULSE seconds
## each tick, as Controllers._watch_car sends it.
func _process(delta: float) -> void:
	_accum += delta
	while _accum >= TICK:
		_accum -= TICK
		for d: int in pads.devices():
			var r := _tick_rumble(d)
			if r != Vector2.ZERO:
				pads.rumble(r.x, r.y, Controllers.CAR_PULSE, d)


func _tick_rumble(d: int) -> Vector2:
	var r := Vector2.ZERO
	for id: String in _holding.get(d, {}):
		var v: Dictionary = _scenarios[id]["values"]
		r = r.max(Vector2(v["weak"], v["strong"]) * float(v.get("speed", 1.0)))
	if int(_thump_left.get(d, 0)) > 0:
		var v: Dictionary = _scenarios["landing"]["values"]
		r = r.max(Vector2(v["weak"], lerpf(v["strong soft"], v["strong hard"], v["fall"])))
		_thump_left[d] = int(_thump_left[d]) - 1
	return r


func _save() -> void:
	var out := {"rumbles": {}, "profiles": {}}
	for id in _order:
		out["rumbles"][id] = _scenarios[id]["values"]
	for d: int in pads.devices():
		var entry := pads.entry_of(d)
		out["profiles"][str(entry.get("id", ""))] = entry.get("rumble", {})
	var text := JSON.stringify(out, "\t")
	var f := FileAccess.open(SAVE, FileAccess.WRITE)
	if f == null:
		_status.text = "Cannot write %s" % SAVE
		return
	f.store_string(text)
	f.close()
	print("[rumble board] saved to %s:\n%s" % [ProjectSettings.globalize_path(SAVE), text])
	_status.text = "Saved to " + ProjectSettings.globalize_path(SAVE)


## A save from an earlier run, over the game's numbers; its profiles apply
## when a controller of that type connects (Controllers reads its entries).
func _load() -> void:
	if not FileAccess.file_exists(SAVE):
		return
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE))
	if not d is Dictionary:
		return
	var rumbles: Dictionary = (d as Dictionary).get("rumbles", {})
	for id: String in rumbles:
		if _scenarios.has(id) and rumbles[id] is Dictionary:
			for name: String in rumbles[id]:
				if _scenarios[id]["values"].has(name):
					_scenarios[id]["values"][name] = float(rumbles[id][name])
	var profiles: Dictionary = (d as Dictionary).get("profiles", {})
	for entry: Dictionary in pads.data.get("controllers", []):
		var saved: Variant = profiles.get(str(entry.get("id", "")))
		if saved is Dictionary and not (saved as Dictionary).is_empty():
			entry["rumble"] = saved
