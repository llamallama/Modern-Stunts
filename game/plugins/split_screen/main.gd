extends StuntsPlugin
## Split screen plugin (sim): the opponent menu's Player 2 drives the opponent's
## car (drive_opponent), drawn beside the player's view (split_view.gd).

## Player 2's driving actions and the input byte bit each sets (CarSim's).
const DRIVE := {
	"split.p2_accelerate": {"mirrors": "race_accelerate", "label": "Player 2: accelerate", "keys": ["I"], "bit": CarSim.INPUT_ACCELERATE,
		"pad": ["trigger_right"]},
	"split.p2_brake": {"mirrors": "race_brake", "label": "Player 2: brake", "keys": ["K"], "bit": CarSim.INPUT_BRAKE,
		"pad": ["trigger_left"]},
	"split.p2_left": {"mirrors": "race_left", "label": "Player 2: steer left", "keys": ["J"], "bit": CarSim.INPUT_STEER_LEFT,
		"pad": ["left_stick_left"]},
	"split.p2_right": {"mirrors": "race_right", "label": "Player 2: steer right", "keys": ["L"], "bit": CarSim.INPUT_STEER_RIGHT,
		"pad": ["left_stick_right"]},
	"split.p2_shift_up": {"mirrors": "race_shift_up", "label": "Player 2: shift up", "keys": ["U"], "bit": 0x10, "pad": ["shoulder_right"]},
	"split.p2_shift_down": {"mirrors": "race_shift_down", "label": "Player 2: shift down", "keys": ["O"], "bit": 0x20, "pad": ["shoulder_left"]},
}
## The second view's camera actions and their DriveCamera.key codes.
const CAMERA := {
	"split.p2_camera": {"mirrors": "camera_cycle", "label": "Player 2: next camera", "keys": ["P"], "code": "c", "pad": ["face_right"]},
	"split.p2_dashboard": {"mirrors": "camera_dashboard", "label": "Player 2: dashboard", "keys": ["Semicolon"], "code": "d", "pad": ["select"]},
	"split.p2_follow": {"mirrors": "camera_follow", "label": "Player 2: follow the other car", "keys": ["Apostrophe"], "code": "t", "pad": ["stick_right"]},
}
## Player 1 cameras without a copy: never given by Player 2's controller.
const NOT_P1 := ["camera_1", "camera_2", "camera_3", "camera_4"]

## Player 2's picture: background (nearest palette colour) and ink index.
const HUMAN_BACK := Color(0.42, 0.0, 0.0)
const HUMAN_INK := 0
## The figure's shares of the picture's inner width and height; a design
## choice that makes a head and shoulders silhouette.
const HEAD_Y := 0.37
const HEAD_R := 0.22
const NECK_HALF_WIDTH := 0.1
const NECK_END := 0.64
const SHOULDER_RADII := Vector2(0.46, 0.38)
## Design choice: the shoulders' squareness, the superellipse's exponents.
const SHOULDER_POWERS := Vector2(4.0, 2.5)
## Screen pixels are this much taller than wide (320x200 on a 4:3 screen).
const PIXEL_TALL := 1.2
## A driver picture's white frame and right-hand shadow, in pixels.
const FRAME := 2
const SHADOW := 2

## Player 2's controller ("joy<n>", "" none); the controllers last routed.
var _p2_pad := ""
var _pads := []
## Action count at the last routing (other plugins' copies come and go).
var _actions := -1
## This race's container (split_view.gd) as a WeakRef; null before the first.
var _split: WeakRef
## Each player's statistics, kept by the race's state copies.
var _stats := Stats.new()
## The counts as copy_stats last took them (not in state copies), {} before.
var _shown := {}
## The race now (_sim_reset), a WeakRef.
var _race: WeakRef
## Player 2's crash_state as _p2_rumble last saw it.
var _p2_end := 0
## The game_frame _p2_rumble last felt, and Controllers.car_rumble's state
## for Player 2's car.
var _p2_frame := -1
var _p2_car := Controllers.new_car_rumble_state()


## Counts beside RaceState's (whose top_speed is either car's, as the
## original's): p_ the player's, o_ Player 2's.
class Stats:
	extends RefCounted
	var two := false
	var p_top := 0
	var o_trav := 0
	var o_impact := 0
	var o_top := 0
	var o_jumps := 0
	var o_ground := false
	var o_crashed := false


func _plugin_loaded() -> void:
	var added := true
	for action: String in DRIVE:
		var spec: Dictionary = DRIVE[action]
		added = game.input.add_action(action, {"label": spec["label"], "keys": spec["keys"], "pad": spec["pad"], "mirrors": spec["mirrors"]}) and added
	for action: String in CAMERA:
		var spec: Dictionary = CAMERA[action]
		added = game.input.add_action(action, {"label": spec["label"], "keys": spec["keys"], "pad": spec["pad"], "mirrors": spec["mirrors"], "cosmetic": true}) and added
	if not added:
		fail("an action name is taken or the plugin bits are used up")
		return
	drive_opponent(_opponent_input, {"stand_in": 1, "text": "Race a friend!]",
		"starts_race": true, "heard_as_player": true, "starts_swapped": true, "picture": _picture})
	set_race_container(_contain)
	register_sim_state(_stats)
	wrap_routine("update_car_speed", _count_speed)
	wrap_routine("update_grip", _ease_slide)
	wrap_routine("crash", _count_crash)
	game.input.set_player_label(1, "Player 1", info.id)
	# a split race's timers: each car's finish time as soon as it has finished
	game.views.replace("hud", func(view: TrackView, base: Callable) -> Hud:
		var hud: Hud = base.call(view)
		hud.finish_at_once = view.human_opponent()
		return hud, info.id)


## Side by side when Player 2 drives the opponent's car, else null (alone).
func _contain(view: TrackView) -> Control:
	_split = null
	if not view.human_opponent():
		return null
	var keys := {}
	for action: String in CAMERA:
		keys[action] = CAMERA[action]["code"]
	var split: Control = (load(path("split_view.gd")) as GDScript).new(view, keys)
	_split = weakref(split)
	return split


## No chase camera (its panel settings are the race's) in a split race: mode 3
## instead, so C goes from 1 to 3 and F3 acts as F4.
func _camera_mode(mode: int, _seat: int) -> int:
	var split: Variant = _split.get_ref() if _split != null else null
	if mode == 2 and split != null and split.leader.race != null and split.leader.race.opponent != null and split.leader.race.opponent.human:
		return 3
	return mode


## Replay panel camera keys (race halted or replaying) set both halves alike.
func _camera_changed(camera: Dictionary) -> void:
	var split: Variant = _split.get_ref() if _split != null else null
	var unchanged: bool = camera["mode"] == camera["from_mode"] and camera["dashboard"] == camera["from_dashboard"] \
		and camera["plugin_camera"] == camera["from_plugin_camera"]
	if split == null or unchanged:
		return
	var leader: TrackView = split.leader
	if leader.race != null and (leader.halted or leader.race.state.replaying):
		split.same_camera()


## Player 2 controls on the Controls page (p2_bindings.gd over PlayerBindings).
func _menus_ready(menus: Menus) -> void:
	menus.add_control({"id": "split_screen.rumble",
		"label": func() -> String:
			var state := "Off" if not bool(get_option("rumble", true)) else ("On" if _p2_off().is_empty() else "Some")
			return "Player 2 rumble: " + state,
		"run": func(menu: ControlsMenu, _config: Dictionary) -> Variant:
			await _rumble_menu(menu)
			return null}, "player_1")
	menus.add_control({"id": "split_screen.controls", "label": "Player 2 controls",
		"run": func(menu: ControlsMenu, _config: Dictionary) -> Variant:
			# made for each visit, so that it and the plugin do not hold each other
			await menu.edit((load(path("p2_bindings.gd")) as GDScript).new(PlayerBindings.new(game.input, game.controllers), game.input, "Player 2 controls"))
			return null})


func _plugin_unloading() -> void:
	_p2_pad = ""  # the host takes the actions, the routes and the race container away
	_split = null
	_pads = []
	_actions = -1


## Routes each controller to one player's actions ("mirrors" copies or not),
## the second one to Player 2's; redone when the controllers or actions change.
func _input_frame(input: InputRouter, _delta: float) -> void:
	_p2_light()
	_p2_rumble_switch()
	_p2_rumble()
	var pads := Input.get_connected_joypads()
	pads.sort()
	var want := "joy%d" % pads[1] if pads.size() > 1 else ""
	if want == _p2_pad and pads == _pads and input.order.size() == _actions:
		return
	for pad: int in _pads:
		input.unroute_source("joy%d" % pad)
	_p2_pad = want
	_pads = pads
	_actions = input.order.size()
	var not_p1 := {}
	for action: String in NOT_P1:
		not_p1[action] = ""
	var not_p2 := {}
	for action: String in input.order:
		var of := str(input.actions[action].get("mirrors", ""))
		if of != "":
			not_p2[action] = ""
			not_p1[of] = ""
	for pad: int in pads:
		var source := "joy%d" % pad
		input.route_source(source, not_p1 if source == want else not_p2, info.id)


## Player 2's controller lights in the opponent car's colour, or the car being
## picked for it, while Player 2 is picked on the opponent menu, else dark.
func _p2_light() -> void:
	var controllers: Controllers = game.controllers if game != null else null
	var menus: Menus = host.menus if host != null else null
	if controllers == null or menus == null:
		return
	var config := menus.config
	var colour := Color.BLACK
	if bool(config.get("human_opponent", false)) and int(config["opponent"]) != 0:
		var opp := str(config["opp_car"])
		colour = controllers.car_light(opp if opp != "" else str(config["car"]), int(config["opp_paint"]))
		var picked := controllers.picking_opponent
		if picked.size() == 2:
			colour = controllers.car_light(str(picked[0]), int(picked[1]))
	for pad: int in _pads:
		controllers.set_light(pad, colour if "joy%d" % pad == _p2_pad else null, info.id)


## The race's rumble kinds (Controllers.RUMBLE_KINDS) Player 2 switched off;
## kept in the undeclared option rumble_off.
func _p2_off() -> Array:
	var off: Variant = get_option("rumble_off", [])
	return (off as Array).duplicate() if off is Array else []


## Player 2's rumble on or off, then each kind, as Player 1's sub-menu; a
## kind switched on plays its rumble (ControlsMenu.rumble_sample).
func _rumble_menu(menu: ControlsMenu) -> void:
	var initial := 0
	while true:
		var all := bool(get_option("rumble", true))
		var off := _p2_off()
		var text := "Player 2 rumble]}[All: %s]" % ("On" if all else "Off")
		var greyed := [0]
		for kind: String in Controllers.RUMBLE_KINDS:
			text += "[%s]" % menu.fit("%s: %s" % [Controllers.RUMBLE_KINDS[kind], "Off" if kind in off else "On"])
			greyed.append(0 if all else 1)
		text += "}[Done]"
		greyed.append(0)
		var pick := await Dialog.show(menu.screen, 2, true, text, -1, -1, Dialog.BORDER_COLOUR, greyed, initial)
		initial = pick
		var kinds := Controllers.RUMBLE_KINDS.keys()
		if pick < 0 or pick > kinds.size():
			return
		var r: Array = ControlsMenu.DEFAULT_SAMPLE
		var on: bool
		if pick == 0:
			on = not all
			set_option("rumble", on)
			_p2_rumble_switch()
		else:
			var kind: String = kinds[pick - 1]
			on = kind in off
			if on:
				off.erase(kind)
			else:
				off.append(kind)
			set_option("rumble_off", off)
			r = ControlsMenu.rumble_sample(kind)
		if on and _p2_pad != "" and game.controllers != null:
			game.controllers.rumble(r[0], r[1], r[2], int(_p2_pad.trim_prefix("joy")))


## Player 2's controller follows the undeclared option rumble (the Controls
## page's Player 2 rumble), not Rumble, which is then Player 1's.
func _p2_rumble_switch() -> void:
	var controllers: Controllers = game.controllers if game != null else null
	if controllers == null:
		return
	var on := bool(get_option("rumble", true))
	for pad: int in _pads:
		controllers.set_device_rumble(pad, on if "joy%d" % pad == _p2_pad else null, info.id)


## Player 2's controller rumbles as Player 1's does: at walls, hard landings,
## skids, rough ground, a crash, water and the finish, outside replays.
func _p2_rumble() -> void:
	var race: Race = _race.get_ref() if _race != null else null
	if race == null or not _stats.two or game == null or game.controllers == null:
		return
	if _p2_pad != "" and not race.state.replaying and race.state.game_frame != _p2_frame:
		_p2_frame = race.state.game_frame
		var r := Controllers.car_rumble(race.opponent, _p2_off(), _p2_car)
		if r != Vector2.ZERO:
			game.controllers.rumble(r.x, r.y, Controllers.CAR_PULSE, int(_p2_pad.trim_prefix("joy")))
	var kind := race.opponent.crash_state
	if kind == _p2_end:
		return
	_p2_end = kind
	if _p2_pad != "" and Controllers.END_RUMBLE.has(kind) and not race.state.replaying \
			and not Controllers.END_KINDS[kind] in _p2_off():
		var r: Array = Controllers.END_RUMBLE[kind]
		game.controllers.rumble(r[0], r[1], r[2], int(_p2_pad.trim_prefix("joy")))


## Each start: Player 2's gearbox (a race option), the counts cleared.
func _sim_reset(race: Race) -> void:
	_stats.two = race.opponent != null and race.opponent.human
	if _stats.two:
		race.opponent.automatic = str(get_option("gears")) != "Manual"
	_stats.p_top = 0
	_stats.o_trav = 0
	_stats.o_impact = 0
	_stats.o_top = 0
	_stats.o_jumps = 0
	_stats.o_ground = race.opponent.on_ground if _stats.two else false
	_stats.o_crashed = false
	_shown = {}
	_race = weakref(race)
	_p2_car["landed_seen"] = race.opponent.landed_tick if race.opponent != null else -1
	_p2_end = 0


## After Player 2's player_op: speed2 summed (update_gamestate's game_travDist),
## a jump counted at take-off (update_player_state's game_jumpCount).
func _sim_after_opponent(race: Race) -> void:
	if not _stats.two:
		return
	var car := race.opponent
	# Back on the road after a crash: its impact speed is cleared.
	if _stats.o_crashed and car.crash_state == 0:
		_stats.o_impact = 0
	_stats.o_crashed = car.crash_state == 1 or car.crash_state == 2
	_stats.o_trav += car.speed2
	if _stats.o_ground and not car.on_ground:
		_stats.o_jumps += 1
	_stats.o_ground = car.on_ground


## update_car_speed's end (loc_17FBF): each player's own top speed.
func _count_speed(car: CarSim, input: int, original: Callable) -> void:
	original.call(car, input)
	if not _stats.two:
		return
	if car.is_opponent:
		_stats.o_top = maxi(_stats.o_top, car.speed2)
	else:
		_stats.p_top = maxi(_stats.p_top, car.speed2)


## 2 players: update_grip's ease of a negative wheel_angle36 redone towards 0;
## the original's sar leaves -1..-15 for good, turning the car straight-wheeled.
func _ease_slide(car: CarSim, original: Callable) -> void:
	var before := car.wheel_angle36
	original.call(car)
	if not _stats.two or before >= 0 or not car.on_ground or car.angle_z != 0:
		return
	if car.wheel_angle36 == _s16(before * 15) >> 4:
		car.wheel_angle36 = -(_s16(-before * 15) >> 4)


static func _s16(v: int) -> int:
	v &= 0xFFFF
	return v - 0x10000 if v & 0x8000 else v


## Player 2's impact speed, and the counts as copy_stats takes them (car not yet
## crashed, not an evaluation replay).
func _count_crash(car: CarSim, kind: int, why: String, original: Callable) -> void:
	var ran := car.crash_state == 0
	if ran and _stats.two and car.is_opponent and kind in [1, 2, 5]:
		_stats.o_impact = car.speed2
	original.call(car, kind, why)
	var race: Race = _race.get_ref() if _race != null else null
	if ran and _stats.two and race != null and not race.state.eval_replay:
		_shown = {"p_top": _stats.p_top, "o_trav": _stats.o_trav, "o_impact": _stats.o_impact,
			"o_top": _stats.o_top, "o_jumps": _stats.o_jumps, "o_penalty": race.opponent.guide.penalty}


## A 2-player evaluation: each player's statistics in a panel under "Player 1" /
## "Player 2" (the winner's " wins!"); no driver animation or table.
func _evaluation(shown: Dictionary, about: Dictionary) -> Dictionary:
	var race: Race = about["race"]
	if race == null or race.opponent == null or not race.opponent.human or _shown.is_empty():
		return shown
	var stats: Dictionary = about["stats"]
	var total := int(stats.get("total_finish", 0))
	var field_144 := int(stats.get("field_144", 0))
	var outcome := EvalScreen.outcome_of(total, field_144)
	var lines := []
	var p1 := {"trav_dist": stats.get("trav_dist", 0), "impact_speed": stats.get("impact_speed", 0),
		"top_speed": _shown["p_top"], "jump_count": stats.get("jump_count", 0)}
	var p2 := {"trav_dist": _shown["o_trav"], "impact_speed": _shown["o_impact"],
		"top_speed": _shown["o_top"], "jump_count": _shown["o_jumps"]}
	_player_lines(lines, about, 0x0C, 1, outcome == 0, total, int(stats.get("penalty", 0)), int(stats.get("p_end_frame", 0)), p1)
	_player_lines(lines, about, 0x69, 2, outcome == 1, field_144, int(_shown["o_penalty"]), int(stats.get("o_end_frame", 0)), p2)
	shown["lines"] = lines
	shown["outcome"] = outcome
	shown["driver"] = false
	shown["table"] = false
	return shown


## One player's statistics (see EvalScreen.stat_texts) as evaluation lines
## from row `y`, under its name.
func _player_lines(lines: Array, about: Dictionary, y: int, seat: int, won: bool, finish: int, pen: int, end_frame: int, stats: Dictionary) -> void:
	var t: Callable = about["text"]
	var texts: Array[String] = [("Player %d wins!" if won else "Player %d") % seat]
	texts.append_array(EvalScreen.time_texts(t, int(about["fps"]), finish, pen))
	texts.append_array(EvalScreen.stat_texts(t, end_frame, stats))
	for text in texts:
		lines.append([y, text])
		y += 10


## Player 2's input byte from its recorded action bits: every held action's
## bit, as InputRouter.race_input.
func _opponent_input(race: Race) -> int:
	var bits := race.state.plugin_bits
	var input := 0
	for action: String in DRIVE:
		if _on(bits, action):
			input |= int(DRIVE[action]["bit"])
	return input


func _on(bits: int, action: String) -> bool:
	var bit: int = game.input.plugin_bit(action) if game != null and game.input != null else -1
	return bit >= 0 and (bits >> bit) & 1 != 0


## Player 2's menu picture: opp1's frame round dark red and a black head and
## shoulders; top left at `at`, or where a driver's stands when at.x < 0.
func _picture(wnd: Bitmap8, sdosel: ResFile, palette: PackedColorArray, at: Vector2i) -> void:
	var sprite := StuntsSprite.parse(sdosel.chunks["opp1"])
	var back := _nearest(palette, HUMAN_BACK)
	var w := sprite.width
	var h := sprite.height
	var inner := Rect2i(FRAME, FRAME, w - 2 * FRAME - SHADOW, h - 2 * FRAME)
	var cx := inner.position.x + inner.size.x / 2.0
	var top := float(inner.position.y)
	var iw := float(inner.size.x)
	var ih := float(inner.size.y)
	# head (round on screen: pixels are taller than wide), neck, and as
	# shoulders the top of a squarish ellipse the frame's bottom cuts
	var head := Vector2(cx, top + ih * HEAD_Y)
	var head_r := iw * HEAD_R
	var body := Vector2(cx, top + ih)
	var body_r := Vector2(iw * SHOULDER_RADII.x, ih * SHOULDER_RADII.y)
	for y in range(inner.position.y, inner.end.y):
		for x in range(inner.position.x, inner.end.x):
			var p := Vector2(x + 0.5, y + 0.5)
			var in_head := pow((p.x - head.x) / head_r, 2) + pow((p.y - head.y) * PIXEL_TALL / head_r, 2) <= 1.0
			var in_neck := absf(p.x - cx) <= iw * NECK_HALF_WIDTH and p.y >= head.y and p.y <= top + ih * NECK_END
			var in_body := pow(absf(p.x - body.x) / body_r.x, SHOULDER_POWERS.x) + pow(absf(p.y - body.y) / body_r.y, SHOULDER_POWERS.y) <= 1.0
			sprite.pixels[y * w + x] = HUMAN_INK if in_head or in_neck or in_body else back
	sprite.hires = null  # opp1's sharper picture is the driver's, not this one
	if at.x < 0:
		wnd.put_shape_transparent(sprite)
	else:
		wnd.put_transparent_at(sprite, at.x, at.y)


## The index of `palette`'s colour nearest `colour`.
static func _nearest(palette: PackedColorArray, colour: Color) -> int:
	var best := 0
	var best_d := INF
	for i in mini(palette.size(), 256):
		var c := palette[i]
		var d := Vector3(c.r - colour.r, c.g - colour.g, c.b - colour.b).length_squared()
		if d < best_d:
			best_d = d
			best = i
	return best
