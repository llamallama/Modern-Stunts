extends StuntsPlugin
## Silly Horn: a "Horn" action that honks a silly horn while you drive, a different horn per car
## (picked on this plugin's settings screen: a clown honk, a goose honk, a slide whistle or a few bars
## of La Cucaracha, the WAV files in sounds/). Holding the button stretches the honk (each sound's
## middle part loops while held, sounds/loops.json gives where, in samples); honking fast raises the
## pitch. A "HONK!" pops over the car in the outside cameras; in the cockpit view the steering wheel's
## centre flashes. Cosmetic only: it changes nothing the race simulates, honks only while you drive
## (not in replays or the idle demo) and nothing of it is played back. No flags or env vars; options
## in settings.cfg [plugin.silly_horn]: pad_button, volume, horn_<car id>.
##
## Read this as the template for writing a plugin. A plugin is a folder with plugin.cfg (its manifest:
## id, entry script, layers, the features it requires, its [options]) and its entry script, which
## extends StuntsPlugin. The game makes one object of it per launch and calls the methods below; a
## method named "_" + a hook's name (PluginHost.HOOKS) joins that hook by itself. Its files are not
## imported by Godot, so it loads them with StuntsPlugin's loaders (load_sound, read_json ...).
##
## The methods, in the order the game calls them:
##   _plugin_loaded()   once, right after the object is made, before the menus: the place to add an
##                      action (game.input.add_action: "Horn" on H, remappable on the Controls pages,
##                      kept in settings.cfg [input]), declare options from code (declare_option: one
##                      horn per car found in the game files, GameFiles.names) and load assets
##                      (load_sound, read_json); without them it calls fail(why) and is taken out
##   _input_frame(input, delta)
##                      CALL, every frame before the menus and the race read input: a controller's
##                      face button (the option pad_button) holds the Horn action, as a device does
##                      (InputRouter.set_held with a source name of its own)
##   _race_start(race), _race_restart(race), _race_resume(race)
##                      CALL notifications: a drive starts (or goes on from a replay); race["car"] is
##                      the player's car id, which picks the horn; race["replay"] / ["demo"] say it
##                      is not a drive
##   _replay_start(race), _race_end(race)
##                      CALL notifications: no drive any more, so no honking (and a held honk stops)
##   _action_pressed(action), _action_released(action)
##                      CALL, once a frame for each action that came down or was let go, by any key
##                      or device: the honk starts (game.sounds.play, at a pitch that rises when the
##                      last honk was a moment ago) and stops (a short fade) when let go
##   _race_scene(scene) CALL, a race's scene built: its 2D overlay (scene["overlay"].call(order)) gets
##                      this plugin's "HONK!" label and the wheel flash; they go with the scene
##   _race_frame(frame) CALL, every picture drawn: the player's car's place on screen (the frame's
##                      camera unprojecting cars[0]'s node), the camera (camera_mode 0 and dashboard:
##                      the cockpit), so the label follows the car and the flash shows in the cockpit
##   _option_changed(plugin_id, key, value)
##                      CALL, a setting changed on a settings screen (any plugin's: check the id)
## Nothing here is a FILTER on the race (race_input), so the race's input and the replays stay the
## original's; the Horn action is cosmetic (add_action's cosmetic: no per-tick bit, never recorded).

const ACTION := "silly_horn.honk"
const HORNS := ["Clown honk", "Goose honk", "Slide whistle", "La Cucaracha"]
const FILES := ["clown_honk", "goose_honk", "slide_whistle", "la_cucaracha"]
const PAD := {"Y": JOY_BUTTON_Y, "X": JOY_BUTTON_X, "B": JOY_BUTTON_B, "A": JOY_BUTTON_A,
	"LB": JOY_BUTTON_LEFT_SHOULDER, "RB": JOY_BUTTON_RIGHT_SHOULDER}
## Honks closer together than this (seconds) go up in pitch, two semitones each, up to an octave.
const FAST := 0.4
const STEP := 1.1225
const MAX_PITCH := 2.0
## A honk lasts at least its start and this much of its loop, however short the press.
const MIN_LOOP := 0.1
## How long the "HONK!" stays after the honk ends, and the flash fades.
const LINGER := 0.35

## Horn index -> its looping AudioStreamWAV.
var _streams: Array[AudioStreamWAV] = []
## Car id -> option key, for the cars found at load.
var _car_ids := PackedStringArray()
var _driving := false
var _car := ""
var _player: AudioStreamPlayer
var _tween: Tween
var _pitch := 1.0
var _last_press := -100.0
var _press_at := -100.0
var _release_at := -100.0
var _held := false
var _label: Label
var _flash: WheelFlash


func _plugin_loaded() -> void:
	if not game.input.add_action(ACTION, {"label": "Horn", "keys": ["H"], "cosmetic": true}):
		fail("the action %s is taken" % ACTION)
		return
	var loops: Variant = read_json("sounds/loops.json")
	if not (loops is Dictionary):
		fail("no sounds/loops.json")
		return
	for i in FILES.size():
		var wav := load_sound("sounds/%s.wav" % FILES[i]) as AudioStreamWAV
		var span: Variant = loops.get(FILES[i])
		if wav == null or not (span is Array) or span.size() != 2:
			fail("no sounds/%s.wav" % FILES[i])
			return
		# the middle part loops while the button is held; a release fades it out
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = int(span[0])
		wav.loop_end = int(span[1])
		_streams.append(wav)
	# one setting per car the game files have (the original's, cars/ folders', plugins' loaded
	# before this one), each car a different horn by default
	var names := Array(GameFiles.names(game.data_dir()))
	names.sort()
	for file: String in names:
		var upper := file.to_upper()
		if not (upper.begins_with("CAR") and upper.ends_with(".RES") and upper.length() == 11):
			continue
		var id := upper.substr(3, 4)
		var res := game_res(file)
		var label := id
		if res != null and res.chunks.has("gnam"):
			label = (res.chunks["gnam"] as PackedByteArray).get_string_from_ascii().strip_edges()
		if declare_option("horn_" + id, {"type": "choice", "label": label, "choices": HORNS, "default": HORNS[_car_ids.size() % HORNS.size()]}):
			_car_ids.append(id)
	log_info("%d cars, each with a horn" % _car_ids.size())


func _input_frame(input: InputRouter, _delta: float) -> void:
	var button: Variant = PAD.get(str(get_option("pad_button")))
	for device in Input.get_connected_joypads():
		input.set_held(ACTION, "silly_horn.pad%d" % device, button != null and Input.is_joy_button_pressed(device, button))


func _race_start(race: Dictionary) -> void:
	_drive(race)


func _race_restart(race: Dictionary) -> void:
	_drive(race)


func _race_resume(race: Dictionary) -> void:
	_drive(race)


func _replay_start(_race: Dictionary) -> void:
	_driving = false
	_stop(-1.0)


func _race_end(_race: Dictionary) -> void:
	_driving = false
	_stop(-1.0)


func _action_pressed(action: String) -> void:
	if action != ACTION or not _driving:
		return
	var now := _now()
	_pitch = minf(_pitch * STEP, MAX_PITCH) if now - _last_press < FAST else 1.0
	_last_press = now
	_stop(-1.0)
	var volume := int(get_option("volume"))
	if volume <= 0 or game.settings.effects() == 0:
		return
	var stream := _streams[_horn()]
	var db := linear_to_db(volume / 10.0)
	if _player != null and is_instance_valid(_player):
		# the player of the first honk, played again: SoundRegistry.play fails once a player it made
		# has been freed (a gap), so this plugin stops its player instead of freeing it
		_player.stream = stream
		_player.volume_db = db
		_player.pitch_scale = _pitch
		_player.play()
	else:
		_player = game.sounds.play(stream, db, _pitch)
	_press_at = now
	_held = true


func _action_released(action: String) -> void:
	if action != ACTION or not _held:
		return
	_held = false
	_release_at = _now()
	var wav := _streams[_horn()]
	var shortest := (wav.loop_begin / float(wav.mix_rate) + MIN_LOOP) / _pitch
	_stop(maxf(0.0, shortest - (_release_at - _press_at)))


func _race_scene(scene: Dictionary) -> void:
	var overlay: Control = (scene["overlay"] as Callable).call(10)
	_flash = WheelFlash.new()
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(_flash)
	_label = Label.new()
	_label.text = "HONK!"
	_label.add_theme_font_size_override("font_size", 56)
	_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.1))
	_label.add_theme_color_override("font_outline_color", Color(0.5, 0.0, 0.3))
	_label.add_theme_constant_override("outline_size", 14)
	_label.visible = false
	overlay.add_child(_label)
	_held = false
	_release_at = -100.0


func _race_frame(frame: Dictionary) -> void:
	if _label == null or not is_instance_valid(_label):
		return
	var now := _now()
	var since := now - _press_at
	var shown := _driving and (_held or now - _release_at < LINGER) and since >= 0.0
	var car: Dictionary = frame["cars"][0]
	var camera: Camera3D = frame["camera"]
	var inside: bool = int(frame["camera_mode"]) == 0 and int(frame["followed"]) == 0 and not car["drawn"]
	var cockpit: bool = inside and bool(frame["dashboard"])
	# outside: over the car; inside without the dashboard: low in the middle of the picture; popping
	# in bigger and settling, wobbling while held
	_label.visible = false
	if shown and not cockpit and camera != null:
		var above: Vector3 = (car["transform"] as Transform3D).origin + Vector3(0, 1.4, 0)
		var at := Vector2.ZERO
		if inside:
			at = _label.get_parent_control().size * Vector2(0.5, 0.75)
		elif car["drawn"] and not camera.is_position_behind(above):
			at = camera.unproject_position(above)
		if at != Vector2.ZERO:
			_label.reset_size()
			_label.pivot_offset = _label.size / 2.0
			_label.scale = Vector2.ONE * (1.0 + 0.8 * exp(-since * 12.0))
			_label.rotation = 0.12 * sin(since * 25.0) if _held else 0.0
			_label.position = at - _label.size / 2.0
			_label.modulate.a = 1.0 if _held else clampf(1.0 - (now - _release_at) / LINGER, 0.0, 1.0)
			_label.visible = true
	# cockpit: the wheel's centre flashes, pulsing while held
	var glow := 0.0
	if shown and cockpit:
		glow = 0.6 + 0.4 * sin(since * 30.0) if _held else clampf(1.0 - (now - _release_at) / LINGER, 0.0, 1.0)
	_flash.set_glow(glow)


func _option_changed(plugin_id: String, key: String, value: Variant) -> void:
	if plugin_id == info.id:
		log_info("%s is now %s" % [key, value])


func _drive(race: Dictionary) -> void:
	_driving = not bool(race.get("replay", false)) and not bool(race.get("demo", false))
	_car = str(race.get("car", ""))
	_stop(-1.0)


## This car's horn (its setting; a car not found at load, by its id's letters).
func _horn() -> int:
	var picked := str(get_option("horn_" + _car, ""))
	if picked in HORNS:
		return HORNS.find(picked)
	return absi(_car.hash()) % HORNS.size()


## The honk playing fades out after `delay` seconds; at once without a fade when `delay` is below 0.
## The player stays (stopped) for the next honk.
func _stop(delay: float) -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null
	if _player == null or not is_instance_valid(_player):
		return
	if delay < 0.0:
		_player.stop()
		return
	_tween = _player.create_tween()
	_tween.tween_interval(delay)
	_tween.tween_property(_player, "volume_db", _player.volume_db - 30.0, 0.08)
	_tween.tween_callback(_player.stop)


## Seconds since the game started: the honks' and pictures' clock (sound and view only, never the race).
static func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


## The cockpit's wheel flash: a yellow glow where the steering wheel's centre sits on the dashboard.
## The dashboard's wheel position is not in the plugin API: this assumes the bottom middle.
class WheelFlash extends Control:
	var _glow := 0.0

	func set_glow(glow: float) -> void:
		if glow != _glow:
			_glow = glow
			queue_redraw()

	func _draw() -> void:
		if _glow <= 0.0:
			return
		var centre := Vector2(size.x * 0.5, size.y * 0.86)
		var r := size.y * 0.07
		for k in 4:
			draw_circle(centre, r * (1.0 + k * 0.35), Color(1.0, 0.9, 0.2, _glow * (0.5 - k * 0.11)))
		draw_string(ThemeDB.fallback_font, centre + Vector2(-r * 0.9, r * 0.25), "HONK", HORIZONTAL_ALIGNMENT_CENTER, r * 1.8, int(r * 0.7), Color(0.5, 0.0, 0.3, _glow))
