extends StuntsPlugin
## Silly Horn: a "Horn" action that honks a silly horn while you drive, a different horn per car
## (picked on this plugin's settings screen: a clown honk, a goose honk, a slide whistle or a few bars
## of La Cucaracha, the WAV files in sounds/). Holding the button stretches the honk (each sound's
## middle part loops while held, sounds/loops.json gives where, in samples); honking fast raises the
## pitch. A "HONK!" pops over the car's nose in the outside cameras; in the cockpit view the steering
## wheel's centre flashes. Cosmetic only: it changes nothing the race simulates, honks only while you
## drive (not in replays or the idle demo) and nothing of it is played back. No flags or env vars;
## options in settings.cfg [plugin.silly_horn]: volume, horn_<car id>.
##
## Read this as the template for writing a plugin. A plugin is a folder with plugin.cfg (its manifest:
## id, entry script, layers, the features it requires, its [options]) and its entry script, which
## extends StuntsPlugin. The game makes one object of it per launch and calls the methods below; a
## method named "_" + a hook's name (PluginHost.HOOKS) joins that hook by itself. Its files are not
## imported by Godot, so it loads them with StuntsPlugin's loaders (load_sound, read_json ...).
##
## The methods, in the order the game calls them:
##   _plugin_loaded()   once, right after the object is made, before the menus: the place to add an
##                      action (game.input.add_action: "Horn" on H and, through the controller
##                      plugin, a controller's right face button (pad "face_right": B on an Xbox
##                      pad, Circle on a PlayStation one), both remappable on the Controls pages and
##                      kept in settings.cfg), declare options from code (declare_option: one horn
##                      per car there, cars()) and load assets (load_sound, read_json); without
##                      them it calls fail(why) and is taken out
##   _race_start(race), _race_restart(race), _race_resume(race)
##                      CALL notifications: a drive starts (or goes on from a replay); race["car"] is
##                      the player's car id, which picks the horn; race["replay"] / ["demo"] say it
##                      is not a drive
##   _replay_start(race), _race_end(race)
##                      CALL notifications: no drive any more, so no honking (and a held honk stops)
##   _action_pressed(action), _action_released(action)
##                      CALL, once a frame for each action that came down or was let go, by any key
##                      or device: the honk starts (game.sounds.play, at a pitch that rises when the
##                      last honk was a moment ago) and, let go, leaves its loop to play its end
##                      (game.sounds.stop_looping), once it has honked a moment (stop with a delay
##                      for a sound without an end part: fade_out)
##   _race_scene(scene) CALL, a race's scene built: its 2D overlay (scene["overlay"].call(order)) gets
##                      this plugin's "HONK!" label and the wheel flash; they go with the scene
##   _race_frame(frame) CALL, every picture drawn: the player's car's nose on screen (the frame's
##                      camera unprojecting cars[0]'s front), the camera (camera_mode 0 and
##                      dashboard: the cockpit) and the dashboard's steering wheel (steering_wheel:
##                      its centre and radius on screen), so the label follows the car and the flash
##                      sits on the wheel in the cockpit
##   _option_changed(plugin_id, key, value)
##                      CALL, a setting changed on a settings screen (any plugin's: check the id)
##   _plugin_unloading() switched off live on the Plugins page: what the host does not hold goes
##                      (the honk playing, the race's label and flash); its action, hooks and
##                      options the host takes away
## Nothing here is a FILTER on the race (race_input), so the race's input and the replays stay the
## original's; the Horn action is cosmetic (add_action's cosmetic: no per-tick bit, never recorded).

const ACTION := "silly_horn.honk"
const HORNS := ["Clown honk", "Goose honk", "Slide whistle", "La Cucaracha"]
const FILES := ["clown_honk", "goose_honk", "slide_whistle", "la_cucaracha"]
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
## The honk playing (SoundRegistry.play's; freed once it has played out, so never typed).
var _player: Variant = null
var _pitch := 1.0
var _last_press := -100.0
var _press_at := -100.0
var _release_at := -100.0
var _held := false
var _label: Label
var _flash: WheelFlash


func _plugin_loaded() -> void:
	if not game.input.add_action(ACTION, {"label": "Horn", "keys": ["H"], "pad": ["face_right"], "cosmetic": true}):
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
	# one setting per car there (the original's, cars/ folders', plugins' loaded before this one),
	# each car a different horn by default
	for car: Dictionary in cars():
		var label: String = car["name"] if car["name"] != "" else car["id"]
		if declare_option("horn_" + car["id"], {"type": "choice", "label": label, "choices": HORNS, "default": HORNS[_car_ids.size() % HORNS.size()]}):
			_car_ids.append(car["id"])
	log_info("%d cars, each with a horn" % _car_ids.size())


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
	_player = game.sounds.play(_streams[_horn()], linear_to_db(volume / 10.0), _pitch)
	_press_at = now
	_held = true


func _action_released(action: String) -> void:
	if action != ACTION or not _held:
		return
	_held = false
	_release_at = _now()
	var wav := _streams[_horn()]
	var shortest := (wav.loop_begin / float(wav.mix_rate) + MIN_LOOP) / _pitch
	var wait := maxf(0.0, shortest - (_release_at - _press_at))
	if _has_tail(wav):
		# the honk's end part after its loop plays out; its id, not the player, so that a player a
		# new honk has freed meanwhile is nothing to do (instance_from_id: null)
		var id: int = (_player as Object).get_instance_id() if is_instance_valid(_player) else 0
		game.get_tree().create_timer(wait).timeout.connect(func() -> void: game.sounds.stop_looping(instance_from_id(id) if id != 0 else null))
	else:
		game.sounds.fade_out(_player, 0.08, wait)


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
	var wheel: Dictionary = frame["steering_wheel"]
	var cockpit: bool = inside and bool(frame["dashboard"]) and not wheel.is_empty()
	# outside: over the car's nose; inside without the dashboard: low in the middle of the picture;
	# popping in bigger and settling, wobbling while held
	_label.visible = false
	if shown and not cockpit and camera != null:
		var above: Vector3 = (car["front"] as Vector3) + (car["transform"] as Transform3D).basis.y.normalized() * 1.0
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
	if cockpit:
		_flash.place(wheel["hub"], (wheel["radius"] as Vector2).y)
	_flash.set_glow(glow)


## Switched off on the Plugins page: the honk stops and the race's label and flash go (the host takes
## the Horn action, the hooks and the declared horns away itself).
func _plugin_unloading() -> void:
	_driving = false
	_stop(-1.0)
	for node in [_label, _flash]:
		if node != null and is_instance_valid(node):
			node.queue_free()
	_label = null
	_flash = null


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


## The honk playing stops: at once when `delay` is below 0, else faded out after `delay` seconds.
func _stop(delay: float) -> void:
	if delay < 0.0:
		game.sounds.stop(_player)
	else:
		game.sounds.fade_out(_player, 0.08, delay)
	_player = null


## The horn's WAV has a part after its loop, which it plays as it ends.
static func _has_tail(wav: AudioStreamWAV) -> bool:
	return wav.loop_end < int(wav.get_length() * wav.mix_rate) - 1


## Seconds since the game started: the honks' and pictures' clock (sound and view only, never the race).
static func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


## The cockpit's wheel flash: a yellow glow on the steering wheel's hub (the frame's steering_wheel:
## its centre, or the bottom of the picture under it for a wheel whose centre is below), a fifth of
## its height's radius wide.
class WheelFlash extends Control:
	var _glow := 0.0
	var _centre := Vector2.ZERO
	var _radius := 0.0

	func place(centre: Vector2, radius: float) -> void:
		if centre != _centre or radius != _radius:
			_centre = centre
			_radius = radius
			queue_redraw()

	func set_glow(glow: float) -> void:
		if glow != _glow:
			_glow = glow
			queue_redraw()

	func _draw() -> void:
		if _glow <= 0.0 or _radius <= 0.0:
			return
		var r := _radius * 0.2
		for k in 4:
			draw_circle(_centre, r * (1.0 + k * 0.35), Color(1.0, 0.9, 0.2, _glow * (0.5 - k * 0.11)))
		draw_string(ThemeDB.fallback_font, _centre + Vector2(-r * 0.9, r * 0.25), "HONK", HORIZONTAL_ALIGNMENT_CENTER, r * 1.8, int(r * 0.7), Color(0.5, 0.0, 0.3, _glow))
