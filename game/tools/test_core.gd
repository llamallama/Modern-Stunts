extends HeadlessTool
## Core cases with no plugin in them: car scales, the car's rumble and its
## controller profiles, the scenery's drawings, and the circle button.

var _bad := 0


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	for check: Callable in [_check_scales, _check_car_rumble, _check_rumble_feel, _check_drawings,
			_check_circle]:
		check.call()
		if stop_on_error():
			return
		if _bad:
			finish(1)
			return
	finish(0)


func _expect(ok: bool, what: String) -> void:
	print("%s %s" % ["ok" if ok else "FAIL", what])
	if not ok:
		_bad += 1


## A car with no data but a mass, since a mass of 0 is refused.
func _blank_car() -> CarSim:
	var blank := PackedByteArray()
	blank.resize(CarData.SIMD_SIZE)
	blank.encode_u16(2, 1)
	return CarSim.new(CarData.parse(blank))


## A timed scale beats a lasting one set meanwhile, which follows when it ends.
func _check_scales() -> void:
	var car := _blank_car()
	car.set_power(128, 2)
	car.set_power(200)
	car.set_brakes(64, 1)
	var during := [car.power_scale, car.brake_scale]
	car.count_scales()
	var after_one := [car.power_scale, car.brake_scale]
	car.count_scales()
	var got := [during, after_one, car.power_scale, car.grip_scale]
	_expect(got == [[128, 64], [128, 256], 200, 256], "set_power, set_brakes timings: %s" % [got])


## A blank car on `surface` at `mph`, hitting a wall when `wall`, sliding when
## `slide`, and just landed from `fall` when it is above 0.
func _rumble_car(surface: int, mph: int, wall := false, slide := false, fall := 0) -> CarSim:
	var car := _blank_car()
	car.surface_whl = [surface, surface, surface, surface]
	car.speed2 = mph << 8
	car.skid = (0x10 if wall else 0) | (2 if slide else 0)
	if fall > 0:
		car.landed_tick = 7
		car.landed_fall = fall
	return car


## One tick's rumble for `car` from a fresh state, without the kinds in `off`.
func _rumble_once(car: CarSim, off := []) -> Vector2:
	return Controllers.car_rumble(car, off, Controllers.new_car_rumble_state())


## Each kind of car rumble works and switches off; none after a crash; a wall
## beats grass; a landing lasts its ticks, and a harder one is stronger.
func _check_car_rumble() -> void:
	const ROAD := 1
	const GRASS := 4
	var kinds := {"wall": _rumble_car(ROAD, 0, true), "landing": _rumble_car(ROAD, 0, false, false, 0x5AEB),
		"skid": _rumble_car(ROAD, 0, false, true), "ground": _rumble_car(GRASS, 120)}
	for kind: String in kinds:
		var on := _rumble_once(kinds[kind])
		var off := _rumble_once(kinds[kind], [kind])
		_expect(on != Vector2.ZERO and off == Vector2.ZERO, "rumble %s: %s on, %s off" % [kind, on, off])
	var crashed := _rumble_car(GRASS, 120, true, true, 0x5AEB)
	crashed.crash_state = 1
	_expect(_rumble_once(crashed) == Vector2.ZERO, "no rumble once crashed: %s" % _rumble_once(crashed))
	var wall := _rumble_once(_rumble_car(ROAD, 0, true))
	var grass := _rumble_once(_rumble_car(GRASS, 120, false, true))
	_expect(wall.length() > grass.length(), "a wall %s is stronger than grass %s" % [wall, grass])
	var car := _rumble_car(ROAD, 0, false, false, 0x5AEB)
	var state := Controllers.new_car_rumble_state()
	var ticks := 0
	while ticks <= Controllers.LANDING_TICKS and Controllers.car_rumble(car, [], state) != Vector2.ZERO:
		ticks += 1
	_expect(ticks == Controllers.LANDING_TICKS, "a landing rumbles %d ticks of %d" % [ticks, Controllers.LANDING_TICKS])
	var hard := _rumble_once(_rumble_car(ROAD, 0, false, false, 0x5AEB))
	var soft := _rumble_once(_rumble_car(ROAD, 0, false, false, 0x100))
	_expect(hard.y > soft.y, "a hard landing %s is stronger than a soft one %s" % [hard, soft])


## A controller's rumble profile: the dead zone gives 0, the gain scales,
## values pass as they are without one; each profile in controllers.json
## is whole.
func _check_rumble_feel() -> void:
	var dead := [Controllers._shaped(0.05, [0.1, 1.0, 1.0]), Controllers._shaped(0.1, [0.1, 1.0, 1.0])]
	_expect(dead == [0.0, 0.0], "rumble dead zone: %s" % [dead])
	var single := Controllers._shaped(0.5, [0.0, 0.6, 0.4])
	var double := Controllers._shaped(0.5, [0.0, 0.6, 0.8])
	_expect(single > 0.0 and is_equal_approx(double, 2.0 * single), "rumble gain: %s, doubled %s" % [single, double])
	var bare := Controllers._shaped(0.4, [])
	_expect(is_equal_approx(bare, 0.4), "rumble without a profile: 0.4 gives %s" % bare)
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(Controllers.DATA))
	var entries: Array = data.get("controllers", []) if data is Dictionary else []
	var broken := []
	for entry: Dictionary in entries:
		var feel: Dictionary = entry.get("rumble", {})
		for motor in ["weak", "strong"]:
			if feel.has(motor) and (feel[motor] as Array).size() != 3:
				broken.append("%s %s" % [entry.get("id", "?"), motor])
	_expect(not entries.is_empty() and broken.is_empty(), "rumble profiles of %d controllers, not whole: %s" % [entries.size(), broken])


## TrackScenery.tile_drawings: each tile of DEFAULT.TRK's elements has its
## drawings with their transforms, a bare tile has none; signs_standing.
func _check_drawings() -> void:
	var dir := OS.get_environment("STUNTS_DIR")
	if not FileAccess.file_exists(dir.path_join("DEFAULT.TRK")):
		_expect(false, "drawings: no DEFAULT.TRK in STUNTS_DIR")
		return
	var parent := Node3D.new()
	var scenery := TrackScenery.new(parent)
	var data := StuntsData.load_dir(dir)
	scenery.setup(Track.load_file(dir.path_join("DEFAULT.TRK")), TrackMesh.new(data))
	scenery.build()
	var found := 0
	var bare := 0
	for row in Track.SIZE:
		for col in Track.SIZE:
			var drawings := scenery.tile_drawings(col, row)
			var id := scenery.item_at(col, row)
			if id != 0 and id < TrackScenery.FILLER_MIN and not drawings.is_empty():
				var first: Dictionary = drawings[0]
				found += 1 if first["transform"] is Transform3D and data.shapes.has(first["shape_name"]) else 0
			elif id == 0 and drawings.is_empty():
				bare += 1
	_expect(found > 0 and bare > 0, "tile_drawings: %d element tiles, %d bare" % [found, bare])
	var signs: Array[Dictionary] = [{"type": 0, "pos": Vector3(15 * 1024, 0, 15 * 1024), "rotation": 0}]
	scenery.build_signs(signs)
	var before := scenery.signs_standing()
	scenery.update_signs([true] as Array[bool])
	var listed := scenery.drawings().filter(func(d: Dictionary) -> bool: return d["sign"] == 0)
	_expect(before == [true] and scenery.signs_standing() == [false] and scenery.changes == 1 and listed.size() == 1 and listed[0]["transform"] is Transform3D,
		"signs_standing: %s, then %s after a hit, %d changes" % [before, scenery.signs_standing(), scenery.changes])
	parent.free()


## Circle (pad b) by default: Next camera in a race, Back on the replay panel,
## and the Controls pages see no clash between the two.
func _check_circle() -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(Controllers.DATA))
	var pads: Dictionary = data["default_bindings"] if data is Dictionary else {}
	var input := InputRouter.new()
	var first := ""
	for group in ReplayPanel.GROUPS:
		if first == "" and group in ["menu", "camera"]:
			first = group
	var got := [pads.get("camera_cycle", []), "b" in pads.get("menu_back", []), first,
		input.share_context("camera_cycle", "menu_back"), input.share_context("camera_cycle", "race_accelerate")]
	input.free()
	_expect(got == [["b"], true, "menu", false, true], "circle: [camera pads, back on b, replay panel's first group, clash, race] %s" % [got])
