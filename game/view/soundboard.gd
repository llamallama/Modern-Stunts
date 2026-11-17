class_name Soundboard
extends Control
## --soundboard (debug): the race's sounds outside the game. A Race on the track (--track, --car) runs
## at the game's tick rate with no input, the car standing at the start line, and the original's
## Sound plays it as in the game. The board sets, for the sound only, the engine's rpm and the bits
## of field_CF (1 the engine runs: audio_carstate stops its sound without it; 2 road, 4 dirt tyres),
## and adds the tick's sounds: a wall hit and a hard landing (update_player_state's audio_unk3 with
## field_CF | 0x10 / 0x20) and a crash (update_crash_state's audio_function2_wrap). With the opponent
## (OPP1) its car drives its route as in a race. The menus' songs (Sound.play_song,
## file_load_audiores) play over it. The sound card (--sound) switches while it runs: a new Sound with
## that driver, the race restarted.

var _dir := ""
var _flags := {}
var _car: CarData
var _race: Race
var _sound: Sound
var _player := SoundPlayer.new()
var _accum := 0.0
var _events: Array = []
var _rpm: HSlider
var _rpm_on: CheckButton
var _engine: CheckButton
var _road: CheckButton
var _dirt: CheckButton
var _opponent: CheckButton
var _camera_mode := 0
var _status: Label
var _cards: ButtonGroup


func _init(data_dir: String, flags: Dictionary) -> void:
	_dir = data_dir
	_flags = flags


func _ready() -> void:
	_scale_to_window()
	get_window().size_changed.connect(_scale_to_window)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.3, 0.3, 0.3)  # Godot's default clear colour: the buttons stand out on it
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var car_id := str(_flags.get("car", "COUN"))
	_car = CarData.load_car(StuntsData.car_dir(_dir, car_id), car_id)
	if _car == null:
		push_error("Cannot load car %s" % car_id)
		return
	_sound = Sound.new(_dir, Sound.NATIVE, false, str(_flags.get("sound", "ad")))
	if not _sound.ok:
		push_error("No sound (see the warning above).")
		return
	_build_ui(car_id)
	_new_race()
	_player.build(self, _sound)
	_rpm.grab_focus()


## A new Sound with the driver of `card` ("ad", "mt"; the AdLib if the MT-32 cannot start), on a new race.
func _switch_card(card: String) -> void:
	_player.stop()
	_sound.end_race()
	var next := Sound.new(_dir, Sound.NATIVE, false, card)
	if not next.ok:
		push_error("No sound with %s (see the warning above)." % card)
		next = Sound.new(_dir)
	_sound = next
	_new_race()
	_player.build(self, _sound)
	for b in _cards.get_buttons():
		b.set_pressed_no_signal(b.text == ("MT-32" if _sound.driver == "mt15" else "AdLib"))


## Everything (text, switches, buttons) scaled with the window, which the window manager may resize
## after the start: 720 rows show it at twice its size.
func _scale_to_window() -> void:
	get_window().content_scale_factor = maxf(1.0, get_window().size.y / 720.0)


func _exit_tree() -> void:
	_player.stop()
	if _sound != null:
		_sound.end_race()


func _build_ui(car_id: String) -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 40)
	add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	margin.add_child(box)
	var title := Label.new()
	title.text = "Soundboard: %s on %s" % [car_id, str(_flags.get("track", "DEFAULT.TRK")).get_file()]
	title.add_theme_font_size_override("font_size", 32)
	box.add_child(title)

	var rpm_row := HBoxContainer.new()
	_engine = CheckButton.new()
	_engine.text = "Engine on (field_CF 1)"
	_engine.button_pressed = false  # quiet until switched on
	rpm_row.add_child(_engine)
	_rpm_on = CheckButton.new()
	_rpm_on.text = "Engine rpm"
	rpm_row.add_child(_rpm_on)
	_rpm = HSlider.new()
	_rpm.min_value = _car.idle_rpm
	_rpm.max_value = _car.max_rpm
	_rpm.step = 50
	_rpm.value = _car.idle_rpm
	_rpm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rpm.value_changed.connect(func(_v: float) -> void: _rpm_on.button_pressed = true)
	rpm_row.add_child(_rpm)
	box.add_child(rpm_row)

	var tyres := HBoxContainer.new()
	_road = CheckButton.new()
	_road.text = "Tyres on road (field_CF 2)"
	tyres.add_child(_road)
	_dirt = CheckButton.new()
	_dirt.text = "Tyres on dirt (field_CF 4)"
	tyres.add_child(_dirt)
	box.add_child(tyres)

	var card_row := HBoxContainer.new()
	card_row.add_theme_constant_override("separation", 12)
	var card_label := Label.new()
	card_label.text = "Card"
	card_label.custom_minimum_size.x = 80
	card_row.add_child(card_label)
	_cards = ButtonGroup.new()
	for card in [["AdLib", "ad"], ["MT-32", "mt"]]:
		var b := Button.new()
		b.text = card[0]
		b.toggle_mode = true
		b.button_group = _cards
		b.button_pressed = (_sound.driver == "mt15") == (card[1] == "mt")
		b.custom_minimum_size = Vector2(120, 48)
		var id: String = card[1]
		b.pressed.connect(func() -> void: _switch_card(id))
		card_row.add_child(b)
	box.add_child(card_row)

	var shots := HBoxContainer.new()
	shots.add_theme_constant_override("separation", 12)
	_add_button(shots, "Wall hit", func() -> void: _events.append([RaceState.SOUND_HIT, 0, 0x10]))
	_add_button(shots, "Hard landing", func() -> void: _events.append([RaceState.SOUND_HIT, 0, 0x20]))
	_add_button(shots, "Crash", func() -> void: _events.append([RaceState.SOUND_CRASH, 0]))
	box.add_child(shots)

	var music := HBoxContainer.new()
	music.add_theme_constant_override("separation", 12)
	var music_label := Label.new()
	music_label.text = "Music"
	music_label.custom_minimum_size.x = 80
	music.add_child(music_label)
	for song in [["Title", "TITL"], ["Menu", "SLCT"], ["Victory", "VICT"], ["Game over", "OVER"]]:
		var part: String = song[1]
		_add_button(music, song[0], func() -> void: _play_song(part), 120)
	_add_button(music, "Stop", _stop_song, 120)
	box.add_child(music)

	var race_row := HBoxContainer.new()
	race_row.add_theme_constant_override("separation", 12)
	_opponent = CheckButton.new()
	_opponent.text = "Opponent (OPP1)"
	_opponent.toggled.connect(func(_on: bool) -> void:
		await _stop_song()
		_new_race())
	race_row.add_child(_opponent)
	_add_button(race_row, "Restart race", func() -> void:
		await _stop_song()
		_new_race())
	box.add_child(race_row)

	# buttons, not a dropdown: its popup window logs signal errors in Godot 4.4
	var cameras := HBoxContainer.new()
	cameras.add_theme_constant_override("separation", 12)
	var camera_label := Label.new()
	camera_label.text = "Camera"
	camera_label.custom_minimum_size.x = 80
	cameras.add_child(camera_label)
	var group := ButtonGroup.new()
	for mode in 4:
		var b := Button.new()
		b.text = ["Cockpit", "Trackside", "Chase", "Track fixed"][mode]
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = mode == 0
		b.custom_minimum_size = Vector2(120, 48)
		b.pressed.connect(func() -> void: _camera_mode = mode)
		cameras.add_child(b)
	box.add_child(cameras)

	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 20)
	box.add_child(_status)
	var help := Label.new()
	help.text = "Arrows move between controls, Left/Right move the slider, Space or Enter presses. Moving the slider sets the rpm; switch Engine rpm off for the car's own."
	help.autowrap_mode = TextServer.AUTOWRAP_WORD
	box.add_child(help)


func _add_button(parent: Node, text: String, pressed: Callable, width := 180) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(width, 48)
	b.pressed.connect(pressed)
	parent.add_child(b)


## The menus' order (audio_unload, then file_load_audiores): the playing song fades out before the
## next one loads.
func _play_song(part: String) -> void:
	await _stop_song()
	_sound.play_song("skid" + part.to_lower(), "skidms", part)


## audio_unload as Menus.audio_unload does it: the song stops and its fade runs out (3 s at most).
func _stop_song() -> void:
	if not _sound.song_loaded():
		return
	_sound.stop_song()
	var waited := 0.0
	while _sound.busy():
		if waited > 3.0:
			_sound.finish_waits()
			break
		await get_tree().process_frame
		waited += get_process_delta_time()


## A new race: the car at the start line (as game/tools/sound_wav.gd places it), racing at once.
func _new_race() -> void:
	if _sound == null:
		return
	var track := Track.load_file(_flags.get("track", _dir.path_join("DEFAULT.TRK")))
	var pre := ResFile.load_file(_dir.path_join("GAME.PRE"))
	var map := TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"])
	var driver: OpponentData = null
	if _opponent != null and _opponent.button_pressed:
		driver = OpponentData.load_driver(_dir, 1)
	_race = Race.new(map, _car, driver, _car if driver != null else null)
	var start := Vector2i.ZERO
	for r in 30:
		for c in 30:
			if TrackMap.START_ELEMENTS.has(map.item_at(c, r)):
				start = Vector2i(c, r)
	var center := Vector3((start.x + 0.5) * 1024.0, 0, (start.y + 0.5) * 1024.0 - CarSim.Z_OFFSET)
	_race.place(center - Vector3(0, 0, 1) * 210.0 + Vector3(1, 0, 0) * 36.0, 0.0)
	_events.clear()
	_sound.begin_race(_race)


func _process(delta: float) -> void:
	if _race == null:
		return
	var tick := 1.0 / CarSim.TICKS_PER_SECOND
	_accum += delta
	while _accum >= tick:
		_accum -= tick
		_tick()


## One game tick with the board's settings, for the sound only: the sim keeps its own rpm and field_CF.
func _tick() -> void:
	_race.camera.mode = _camera_mode
	_race.step(0)
	var car := _race.player
	var rpm := car.currpm
	var skid := car.skid
	if _rpm_on.button_pressed:
		car.currpm = int(_rpm.value)
	car.skid |= (2 if _road.button_pressed else 0) | (4 if _dirt.button_pressed else 0)
	if not _engine.button_pressed:
		car.skid &= ~1
	for e in _events:
		if e[0] == RaceState.SOUND_HIT:
			e[2] |= car.skid  # field_CF as update_player_state passes it
		_race.state.sound_events.append(e)
	_events.clear()
	_sound.tick(_race)
	_status.text = "%s   rpm %d   field_CF %02X%s" % ["MT-32" if _sound.driver == "mt15" else "AdLib", car.currpm, car.skid,
			"   opponent rpm %d" % _race.opponent.currpm if _race.opponent != null else ""]
	car.currpm = rpm
	car.skid = skid
