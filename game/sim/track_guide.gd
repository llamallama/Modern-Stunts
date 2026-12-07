class_name TrackGuide
extends RefCounted
## player_op from loc_172CB (seg001.asm), with its labels in the comments. It
## joins detect_penalty and sub_18D60 (BtoVm): path piece, guide point, penalty.

const NONE := -1
## detect_penalty's tile words (own_tile).
const TILE_VARS := ["state.game_startcol", "state.game_startcol2", "state.game_startrow", "state.game_startrow2"]

## state.field_2F2 / field_2F4: the path piece now and the one before.
var piece_now := 0
var piece_prev := 0
## state.field_45B (2: going back along the path), field_45C (count), field_45D
## (arrow).
var state45b := 0
var state45c := 0
var state45d := 0
## car_trackdata3_index (-1 none), car_vec_unk3, field_CE, field_CD, field_48.
var path_index := 0
var point := Vector3i.ZERO
var point_step := 0
var crossings := 0
var direction := 0
## Not the original's: the path piece and step `point` came from, for
## CarSim.guide_target.
var point_piece := NONE
var point_index := 0
var field_b6 := 0  # field_B6: sub_18D60's car_vec_unk3+12h; stops the right arrow
## Opponent: car_vec_unk4/5 (aimed between when the player is close) and
## state.field_3F9 (target speed, mph).
var left := Vector3i.ZERO
var right := Vector3i.ZERO
var target_speed := 0
## state.game_penalty, penalty_time, show_penalty_counter.
var penalty := 0
var penalty_time := 0
var show_penalty := 0
## With a second player each guide keeps detect_penalty's tile words itself, so
## the other car's tile never makes it search the whole path again.
var own_tile := false
var tile := PackedInt32Array([0, 0, 0, 0])
var _map: TrackMap


## init_game_state(-1) and init_carstate_from_simd: the guide starts on piece 0.
func reset(map: TrackMap) -> void:
	_map = map
	piece_now = 0
	piece_prev = 0
	state45b = 0
	state45c = 0
	state45d = 0
	path_index = 0
	point = Vector3i.ZERO
	point_step = 0
	point_piece = NONE
	crossings = 0
	direction = 0
	penalty = 0
	penalty_time = 0
	show_penalty = 0
	field_b6 = 0
	if map == null or map.setup_error != 0:
		_map = null  # track_setup rejected the track: no path
		return
	var vm := map.vm
	var col := vm.get_byte("startcol2")
	var row := vm.get_byte("startrow2")
	tile = PackedInt32Array([col, col, row, row])
	_put_words(tile)
	var first := vm.guide_point(path_index, point_step)
	point = first.point
	point_piece = path_index
	point_index = point_step
	field_b6 = first.word12
	point_step += 1


## init_game_state for the opponent: route index and step at 0, then sub_18D60's
## first guide point of trackdata3[0] with its target speed.
func reset_opponent(map: TrackMap) -> void:
	reset(map)
	point = Vector3i.ZERO
	point_step = 0
	point_piece = NONE
	field_b6 = 0
	if _map == null:
		return
	opponent_point()


## opponent_op's sub_18D60(trackdata3[index], &car_vec_unk3, field_CE++,
## &field_3F9); returns al, true when the route piece is done.
func opponent_point() -> bool:
	var got := _map.vm.opponent_point(path_index, point_step)
	point_piece = _map.vm.route_piece(path_index)
	point_index = point_step
	point_step = (point_step + 1) & 0xFF
	point = got.point
	left = got.left
	right = got.right
	field_b6 = got.b6
	target_speed = got.speed
	return got.done != 0


## opponent_op's next guide point; past the route's end (0 in trackdata3) back
## to the first piece, counting a lap (field_CD).
func opponent_advance() -> void:
	if opponent_point():
		path_index += 1
		if _map.vm.route_piece(path_index) == 0:
			crossings += 1
			path_index = 0
		point_step = 0


## A respawn point's path state: the pieces now and before, the crossings,
## detect_penalty's tile words and the computer driver's place on its route.
func place() -> Dictionary:
	var words := tile.duplicate() if own_tile or _map == null else _words()
	return {"piece": piece_now, "prev": piece_prev, "crossings": crossings, "tile": words,
		"route": [path_index, point_step, point, point_piece, point_index, left, right, field_b6, target_speed]}


## Puts back a place() for Race.respawn, going forwards with no arrow. The
## next tail finds the guide point again; the computer driver's `route` goes on.
func back_to(at: Dictionary, route: bool) -> void:
	piece_now = int(at["piece"])
	piece_prev = int(at["prev"])
	crossings = int(at["crossings"])
	if route:
		var r: Array = at["route"]
		path_index = r[0]
		point_step = r[1]
		point = r[2]
		point_piece = r[3]
		point_index = r[4]
		left = r[5]
		right = r[6]
		field_b6 = r[7]
		target_speed = r[8]
		return
	var words: PackedInt32Array = at["tile"]
	if own_tile:
		tile = words.duplicate()
	elif _map != null:
		_put_words(words)
	state45b = 0
	state45c = 0
	state45d = 0
	path_index = NONE
	point_step = 0


## detect_penalty's tile words as the VM holds them.
func _words() -> PackedInt32Array:
	var words := PackedInt32Array()
	for name in TILE_VARS:
		words.append(_map.vm.get_var(name))
	return words


func _put_words(words: PackedInt32Array) -> void:
	for i in TILE_VARS.size():
		_map.vm.set_var(TILE_VARS[i], words[i])


## The first thing player_op does.
func begin_tick() -> void:
	if show_penalty > 0:
		show_penalty -= 1


## player_op's crashed branch.
func crashed_tick() -> void:
	state45d = 0


## The rest of player_op after update_player_state.
func tail(sim: CarSim) -> void:
	if _map == null:
		return
	var vm := _map.vm
	var body := sim.wheels.body
	var lx := floori(body.x)
	var lz := floori(body.z)
	var car := CameraRig.car_position(sim)
	# mat_rot_zxy(vz, vy, vx, 1): world to car axes, facing the way it travels
	var to_car := Mat14.rot_zxy(sim.wheels.rot_z, sim.wheels.rot_x, -sim.travel_heading(), 1)
	var old45b := state45b
	if own_tile:
		_put_words(tile)
	var found := vm.detect_penalty(lx, lz, piece_now)
	if own_tile:
		tile = _words()
	if _map.pieces != null:
		_map.pieces.guide(found, lx, lz)
	if found.found != 0:
		_pass_piece(sim, found.piece, found.counter)
	state45d = 0  # loc_173B3
	if state45b == 1:
		return
	var aim := true
	if state45b == 2:
		if sim.crash_state == 0:
			state45d = 3
		aim = _scan_piece(sim, piece_prev, car, to_car)
	else:
		var depth := 0  # si
		if path_index != NONE:
			var still_on_path := false
			if not (old45b != 0 and state45b == 0):  # loc_173F6
				still_on_path = path_index == piece_now or _next(piece_now) == path_index \
						or _fork(piece_now) == path_index  # loc_1740F
			if still_on_path:
				var d := point - car  # loc_1743A
				d.y = 0 if point.y == NONE else point.y - car.y
				depth = Mat14.mul_vector(d, to_car).z
			else:
				path_index = NONE  # loc_17431
		if depth < 0x113:  # loc_174B3
			if path_index != NONE:
				_next_point()
			else:
				aim = _scan_piece(sim, piece_now, car, to_car)
	if aim:
		_aim(sim, car, to_car)
	# loc_17771: update_crash_state(3) at the start line after a lap
	if sim.plugins == null:
		sim._finish_check()
	else:
		sim.plugins.finish_check.call(sim)


## loc_172CB to loc_173AD. The car is on path piece `piece`. Counts start line
## crossings, the pieces passed in order and penalties.
func _pass_piece(sim: CarSim, piece: int, counter: int) -> void:
	if counter == -2:
		state45b = 1
		state45c = 0  # loc_172E4
	elif state45b == 1:
		state45b = 0
		state45c = 0
	if state45b == 0:  # loc_172E9
		var counts := false  # it reaches loc_1737B
		if piece == 0 and piece_prev != 0:
			crossings += 1
			counts = true
		elif counter >= 0 and counter < 3:  # loc_17308
			state45c = 0
			piece_now = piece
		elif counter == -1 or counter > 3:  # loc_17322
			if _next(piece_prev) == piece or _fork(piece_prev) == piece:  # loc_1732E
				state45c += 1
			else:
				if _next(piece) == piece_prev or _fork(piece) == piece_prev:
					state45b = 2
				state45c = 1
			counts = state45c >= 3  # loc_17374
		if counts:  # loc_1737B
			piece_now = piece
			state45c = 0
			if counter > 0:
				var fps := sim.state.fps
				penalty_time = counter * fps * 3
				show_penalty = (fps << 2) & 0xFF
				penalty += penalty_time
				if not sim.is_opponent:  # a driven opponent's stays its own
					sim.state.penalty = penalty  # state.game_penalty
	piece_prev = piece  # loc_173AD


## loc_174C9 to loc_1764C. Picks the guide point of `piece` nearest ahead of the
## car. False when the piece forks, and then nothing aims this tick.
func _scan_piece(sim: CarSim, piece: int, car: Vector3i, to_car: PackedInt32Array) -> bool:
	if _fork(piece) != NONE:
		return false
	var vm := _map.vm
	var best := 0  # var_3A
	var nearest := 0  # var_32's z
	var step_i := 0  # var_2C
	while true:  # loc_174E5
		var g := vm.guide_point(piece, step_i)
		point = g.point
		point_piece = piece
		point_index = step_i
		field_b6 = g.word12
		var v28 := point - car
		v28.y = -car.y if point.y == NONE else point.y - car.y
		var z := Mat14.mul_vector(v28, to_car).z
		if step_i == 0 or (z < nearest and z > 0):
			best = step_i
			nearest = z
		step_i = (step_i + 1) & 0xFF
		if g.done != 0:
			break
	if state45b == 2:  # loc_175AF
		var a: Vector3i
		var b: Vector3i
		if best == 0:
			a = vm.guide_point(piece, 0).point
			b = vm.guide_point(piece, 1).point
		else:
			a = vm.guide_point(piece, best - 1).point
			b = vm.guide_point(piece, best).point
		var along := BtoVm.polar_angle(a.x - b.x, b.z - a.z) & 0x3FF
		var turn := (-sim.travel_heading() - along) & 0x3FF  # car_rotate.x, along travel
		if turn > 0x380 or turn < 0x80:
			state45b = 0  # loc_17631
			state45c = 1
			path_index = piece
			point_step = best & 0xFF  # loc_17643
	else:
		path_index = piece_now  # loc_17640
		point_step = best & 0xFF
	_next_point()
	return true


## loc_1764C. Steps to the next guide point along path_index. After its last
## point, it goes on to the next piece.
func _next_point() -> void:
	var g := _map.vm.guide_point(path_index, point_step)
	point_piece = path_index
	point_index = point_step
	point_step = (point_step + 1) & 0xFF
	point = g.point
	field_b6 = g.word12
	if g.done != 0:
		if _fork(piece_now) != NONE:
			path_index = NONE
		else:
			path_index = _next(piece_now)
		point_step = 0


## loc_17699. Sets the guide point's direction from the car and the arrow.
func _aim(sim: CarSim, car: Vector3i, to_car: PackedInt32Array) -> void:
	if path_index == NONE or state45b != 0:
		return
	var e := point - car
	e.y = 0 if point.y == NONE else point.y - car.y
	var v := Mat14.mul_vector(e, to_car)
	direction = BtoVm.polar_angle(-v.x, v.z) & 0x3FF
	if sim.crash_state == 0:
		var octant := ((direction + 0x80) & 0x3FF) >> 8
		if octant == 1:
			state45d = 1
		elif octant == 3 and field_b6 == 0:
			state45d = 2
		else:
			state45d = 0


## The path piece after `piece` (td01_track_file_cpy).
func _next(piece: int) -> int:
	return _map.vm.path_link("td01_track_file_cpy", piece)


## The other piece after `piece` at a fork (td02_penalty_related), else NONE.
func _fork(piece: int) -> int:
	return _map.vm.path_link("td02_penalty_related", piece)
