extends StuntsPlugin
## The split screen plugin (res://plugins/split_screen/, off until switched on: plugin.cfg's default_on;
## not in the original): two players. The opponent menu's Player 2, after the six drivers, races in the
## car picked for it there, driven by a second player (drive_opponent: CarSim.human, player_op with
## the player's rules and penalties; its .RPL names driver 1 in its place); a driver picked races as
## the computer, and the race is drawn twice side by side (split_view.gd, its race container: a seat
## view; above and below would squeeze the dashboards), the player's view on the left, the second
## player's on the right, each with its own camera and dashboard. The race is over once both cars have ended; the evaluation shows the
## second player's time as the opponent's (with its penalty). A race against the computer or
## the clock is the player's alone, in the whole window. A sim plugin: its races enter no high score table, its replays
## need it (the second player's input is recorded beside the .RPL as plugin action bits).
## No flags or env vars; its options are in user://settings.cfg's [plugin.split_screen]: controller (the
## second player's: "Second controller", "First controller" (the player then on the keyboard) or
## "None", the controllers counted in the order Godot numbers them) and gears (a race option: "Automatic" or "Manual", the second player's gearbox).
## Second player's keys (actions, remappable on the Controls pages' Player 2 controls): I accelerate, K brake, J left, L
## right, U shift up, O shift down (recorded: plugin action bits); P next camera, Semicolon dashboard,
## Apostrophe follow the other car (cosmetic). Their controller buttons are their own too (the
## game controllers' bindings of these actions, by default the same buttons as the player's), set on
## Player 2 controls too (p2_bindings.gd: player 1's Race and Cameras groups standing for these
## copies, add_action's "mirrors", which Player 1 controls leaves out): their
## controller gives only these, the player's controllers only the player's (InputRouter.route_source:
## the other player's actions and F1-F4 to none).

## The second player's driving actions and the input byte bit each gives (CarSim's).
const DRIVE := {
	"split.p2_accelerate": {"mirrors": "race_accelerate", "label": "Player 2: accelerate", "keys": ["I"], "bit": CarSim.INPUT_ACCELERATE,
		"pad": ["face_bottom", "trigger_right", "dpad_up", "left_stick_up"]},
	"split.p2_brake": {"mirrors": "race_brake", "label": "Player 2: brake", "keys": ["K"], "bit": CarSim.INPUT_BRAKE,
		"pad": ["face_left", "trigger_left", "dpad_down", "left_stick_down"]},
	"split.p2_left": {"mirrors": "race_left", "label": "Player 2: steer left", "keys": ["J"], "bit": CarSim.INPUT_STEER_LEFT,
		"pad": ["dpad_left", "left_stick_left"]},
	"split.p2_right": {"mirrors": "race_right", "label": "Player 2: steer right", "keys": ["L"], "bit": CarSim.INPUT_STEER_RIGHT,
		"pad": ["dpad_right", "left_stick_right"]},
	"split.p2_shift_up": {"mirrors": "race_shift_up", "label": "Player 2: shift up", "keys": ["U"], "bit": 0x10, "pad": ["shoulder_right"]},
	"split.p2_shift_down": {"mirrors": "race_shift_down", "label": "Player 2: shift down", "keys": ["O"], "bit": 0x20, "pad": ["shoulder_left"]},
}
## The second view's camera actions and their DriveCamera.key codes.
const CAMERA := {
	"split.p2_camera": {"mirrors": "camera_cycle", "label": "Player 2: next camera", "keys": ["P"], "code": "c", "pad": ["face_top"]},
	"split.p2_dashboard": {"mirrors": "camera_dashboard", "label": "Player 2: dashboard", "keys": ["Semicolon"], "code": "d", "pad": ["select"]},
	"split.p2_follow": {"mirrors": "camera_follow", "label": "Player 2: follow the other car", "keys": ["Apostrophe"], "code": "t", "pad": ["stick_right"]},
}
## What the second player's controller does not give besides each action a second player's copies
## ("mirrors", another plugin's too) stand for: the player's cameras that have no copy.
const NOT_P1 := ["camera_1", "camera_2", "camera_3", "camera_4"]

## Player 2's picture's background (the palette's colour nearest) and silhouette (palette index 0, black).
const HUMAN_BACK := Color(0.42, 0.0, 0.0)
const HUMAN_INK := 0
## A driver picture's frame: 2 white pixels round it, 2 of shadow beyond its right edge.
const FRAME := 2
const SHADOW := 2

## The second player's controller ("joy<n>", "" none) and the controllers routed for it.
var _p2_pad := ""
var _pads := []
## The actions there were when the controllers were routed (another plugin's copies come and go).
var _actions := -1
## The race container of the race now (split_view.gd), a WeakRef; null before the first.
var _split: WeakRef
## Each player's statistics (kept by the race's state copies: register_sim_state).
var _stats := Stats.new()
## The counts as update_crash_state copies its statistics (copy_stats; not kept by the state copies,
## cleared at a race's start as RaceState.stats is), {} before.
var _shown := {}
## The race now (_sim_reset), a WeakRef.
var _race: WeakRef


## A two-player race's own counts beside RaceState's (whose top_speed is either car's, as the
## original's): the player's top speed, the second player's speed2 added up, its speed at its crash,
## its top speed and its jumps.
class Stats:
	extends RefCounted
	var two := false
	var p_top := 0
	var o_trav := 0
	var o_impact := 0
	var o_top := 0
	var o_jumps := 0
	var o_ground := false


func _plugin_loaded() -> void:
	for action: String in DRIVE:
		var spec: Dictionary = DRIVE[action]
		game.input.add_action(action, {"label": spec["label"], "keys": spec["keys"], "pad": spec["pad"], "mirrors": spec["mirrors"]})
	for action: String in CAMERA:
		var spec: Dictionary = CAMERA[action]
		game.input.add_action(action, {"label": spec["label"], "keys": spec["keys"], "pad": spec["pad"], "mirrors": spec["mirrors"], "cosmetic": true})
	drive_opponent(_opponent_input, {"label": "Player 2", "stand_in": 1, "text": "Race a friend!]",
		"starts_race": true, "heard_as_player": true, "picture": _picture})
	set_race_container(_contain)
	register_sim_state(_stats)
	wrap_routine("update_car_speed", _count_speed)
	wrap_routine("update_grip", _ease_slide)
	wrap_routine("crash", _count_crash)
	game.input.set_player_label(1, "Player 1", info.id)
	# a split race's timers: each car's finish time as soon as it has finished
	game.views.replace("hud", func(view: TrackView, base: Callable) -> Hud:
		var hud: Hud = base.call(view)
		hud.finish_at_once = view.launch_flags.has("human-opponent") and view.launch_flags.has("opponent")
		return hud, info.id)


## A race's view into the window: split (split_view.gd, "columns") when the opponent menu's second
## player drives the opponent's car, else alone.
func _contain(view: TrackView) -> Control:
	_split = null
	if not view.launch_flags.has("human-opponent") or not view.launch_flags.has("opponent"):
		return null
	var keys := {}
	for action: String in CAMERA:
		keys[action] = CAMERA[action]["code"]
	var split: Control = (load(path("split_view.gd")) as GDScript).new(view, "columns", keys)
	_split = weakref(split)
	return split


## A split race skips the chase camera, whose replay panel settings are the race's alone: mode 3 in
## its place, so C goes from 1 to 3 and F3 is F4 (camera_mode).
func _camera_mode(mode: int, _seat: int) -> int:
	var split: Variant = _split.get_ref() if _split != null else null
	if mode == 2 and split != null and split.leader.race != null and split.leader.race.opponent != null and split.leader.race.opponent.human:
		return 3
	return mode


## The replay panel's camera keys (the race stands: halted or replaying) give the second view the
## player's camera mode and dashboard too, so both halves show the same camera, each on its own car.
func _camera_changed(camera: Dictionary) -> void:
	var split: Variant = _split.get_ref() if _split != null else null
	if split == null or (camera["mode"] == camera["from_mode"] and camera["dashboard"] == camera["from_dashboard"]):
		return
	var leader: TrackView = split.leader
	if leader.race != null and (leader.halted or leader.race.state.replaying):
		split.same_camera()


## The Controls page's Player 2 controls: p2_bindings.gd over a player's keys and buttons
## (PlayerBindings; keys only without controllers, in a scripted launch).
func _menus_ready(menus: Menus) -> void:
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


## Each frame: each controller gives one player's actions only (again when the controllers, the
## actions or the option change): the second player's none of the player's that have a copy, every
## other one none of the copies (add_action's "mirrors": this plugin's and another's, such as boost's).
func _input_frame(input: InputRouter, _delta: float) -> void:
	_p2_light()
	var pads := Input.get_connected_joypads()
	pads.sort()
	var want := ""
	match str(get_option("controller")):
		"Second controller":
			if pads.size() > 1:
				want = "joy%d" % pads[1]
		"First controller":
			if pads.size() > 0:
				want = "joy%d" % pads[0]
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


## The second player's controller's light the opponent's car's colour while Player 2 is picked on the
## opponent menu (gameconfig human_opponent), else dark.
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
	for pad: int in _pads:
		controllers.set_light(pad, colour if "joy%d" % pad == _p2_pad else null, info.id)


## The second player's gearbox (a race option), at each start of the race; the counts from 0.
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
	_shown = {}
	_race = weakref(race)


## Each racing tick after the second player's player_op: its speed2 added up (as update_gamestate's
## game_travDist), a jump counted as it leaves the ground (as update_player_state's game_jumpCount).
func _sim_after_opponent(race: Race) -> void:
	if not _stats.two:
		return
	var car := race.opponent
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


## A two-player race's slide angle a bump leaves (wheel_angle36) eases to 0 from either side, for both
## cars: the original's sar keeps one of -1 to -15 for good, and the car then turns with the wheel
## straight; a computer opponent seldom bumps the player, two players often. update_grip's ease
## (_s16(v * 15) >> 4, on the ground with no slide left) of a negative angle is redone towards 0.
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


## update_crash_state: the second player's impact speed, and the counts as it copies the statistics
## (copy_stats: whenever the car had not crashed yet, but in a replay from the evaluation).
func _count_crash(car: CarSim, kind: int, why: String, original: Callable) -> void:
	var ran := car.crash_state == 0
	if ran and _stats.two and car.is_opponent and kind in [1, 2, 5]:
		_stats.o_impact = car.speed2
	original.call(car, kind, why)
	var race: Race = _race.get_ref() if _race != null else null
	if ran and _stats.two and race != null and not race.state.eval_replay:
		_shown = {"p_top": _stats.p_top, "o_trav": _stats.o_trav, "o_impact": _stats.o_impact,
			"o_top": _stats.o_top, "o_jumps": _stats.o_jumps, "o_penalty": race.opponent.guide.penalty}


## The evaluation of a two-player race: each player's statistics, the player's in the upper panel and
## the second player's in the lower, under "Player 1" / "Player 2" (" wins!" the winner); no driver's
## animation or words, no table.
func _evaluation(shown: Dictionary, about: Dictionary) -> Dictionary:
	var race: Race = about["race"]
	if race == null or race.opponent == null or not race.opponent.human or _shown.is_empty():
		return shown
	var stats: Dictionary = about["stats"]
	var total := int(stats.get("total_finish", 0))
	var field_144 := int(stats.get("field_144", 0))
	var outcome := 2
	if field_144 == 0:
		if total != 0:
			outcome = 0
	elif total == 0 or field_144 < total:
		outcome = 1
	else:
		outcome = 0
	var lines := []
	_player_lines(lines, about, 0x0C, 1, outcome == 0, total, int(stats.get("penalty", 0)), int(stats.get("p_end_frame", 0)),
		int(stats.get("trav_dist", 0)), int(stats.get("impact_speed", 0)), int(_shown["p_top"]), int(stats.get("jump_count", 0)))
	_player_lines(lines, about, 0x69, 2, outcome == 1, field_144, int(_shown["o_penalty"]), int(stats.get("o_end_frame", 0)),
		int(_shown["o_trav"]), int(_shown["o_impact"]), int(_shown["o_top"]), int(_shown["o_jumps"]))
	shown["lines"] = lines
	shown["outcome"] = outcome
	shown["driver"] = false
	shown["table"] = false
	return shown


## One player's statistics from row `y`, as the evaluation's lower panel's lines, under its name.
func _player_lines(lines: Array, about: Dictionary, y: int, seat: int, won: bool, finish: int, pen: int, end_frame: int, trav: int, impact: int, top: int, jumps: int) -> void:
	var t: Callable = about["text"]
	var fps := int(about["fps"])
	var texts: Array[String] = [("Player %d wins!" if won else "Player %d") % seat]
	if finish != 0:
		texts.append(t.call("elt") + GameFont.format_time(finish - pen, fps, true))
		if pen != 0:
			texts.append(t.call("ppt") + GameFont.format_time(pen, fps, true))
	else:
		texts.append(t.call("elt") + t.call("dnf"))
	var average := 0
	if end_frame != 0:
		average = ((trav / end_frame) >> 8) & 0xFFFF
	texts.append(t.call("avs") + GameFont.pad_int(average, 3, false) + t.call("mph"))
	if impact != 0:
		texts.append(t.call("imp") + GameFont.pad_int(impact >> 8, 3, false) + t.call("mph"))
	texts.append(t.call("top") + GameFont.pad_int(top >> 8, 3, false) + t.call("mph"))
	if jumps != 0:
		texts.append(t.call("jum") + GameFont.pad_int(jumps, 3, false))
	for text in texts:
		lines.append([y, text])
		y += 10


## The second player's input byte for a tick from its recorded action bits: accelerate before brake,
## left before right, as the player's (InputRouter.race_input).
func _opponent_input(race: Race) -> int:
	var bits := race.state.plugin_bits
	var input := 0
	if _on(bits, "split.p2_accelerate"):
		input |= CarSim.INPUT_ACCELERATE
	elif _on(bits, "split.p2_brake"):
		input |= CarSim.INPUT_BRAKE
	if _on(bits, "split.p2_left"):
		input |= CarSim.INPUT_STEER_LEFT
	elif _on(bits, "split.p2_right"):
		input |= CarSim.INPUT_STEER_RIGHT
	for action in ["split.p2_shift_up", "split.p2_shift_down"]:
		if _on(bits, action):
			input |= int(DRIVE[action]["bit"])
	return input


func _on(bits: int, action: String) -> bool:
	var bit: int = game.input.plugin_bit(action) if game != null and game.input != null else -1
	return bit >= 0 and (bits >> bit) & 1 != 0


## Player 2's picture on the opponent and car menus (its drive_opponent entry's "picture"): where a
## driver's stands, or with its top left at `at`: a driver's
## (`sdosel`'s opp1) white frame and shadow, inside it dark red (the nearest of `palette`) with a
## person's silhouette, head and shoulders, in black.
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
	# a head (round on screen: a pixel is 1.2 times as tall as wide), a short neck, and broad shoulders,
	# the top of a wide squarish ellipse the frame's bottom cuts
	var head := Vector2(cx, top + ih * 0.37)
	var head_r := iw * 0.22
	var body := Vector2(cx, top + ih)
	var body_r := Vector2(iw * 0.46, ih * 0.38)
	for y in range(inner.position.y, inner.end.y):
		for x in range(inner.position.x, inner.end.x):
			var p := Vector2(x + 0.5, y + 0.5)
			var in_head := pow((p.x - head.x) / head_r, 2) + pow((p.y - head.y) * 1.2 / head_r, 2) <= 1.0
			var in_neck := absf(p.x - cx) <= iw * 0.1 and p.y >= head.y and p.y <= top + ih * 0.64
			var in_body := pow(absf(p.x - body.x) / body_r.x, 4) + pow(absf(p.y - body.y) / body_r.y, 2.5) <= 1.0
			sprite.pixels[y * w + x] = HUMAN_INK if in_head or in_neck or in_body else back
	sprite.hires = null  # opp1's sharper picture (ViewRegistry.set_picture) is the driver's, not this one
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
