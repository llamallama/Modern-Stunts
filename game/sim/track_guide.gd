class_name TrackGuide
extends RefCounted
## What the original's player_op does after the car has moved (asmorig/seg001.asm,
## loc_172CB onwards; the C port in state.c matches it): finds the piece of the track
## path the car is on (`detect_penalty`), keeps the next guide point ahead of the car on
## it (`car_vec_unk3`, from `sub_18D60`), its direction from the car (`field_48`),
## the wrong way / shortcut state (`field_45B`, `field_45C`, `field_45D`), the penalty
## and the start line crossings (`field_CD`). The trackside camera (`CameraRig`)
## follows the guide point. `detect_penalty` and `sub_18D60` run in `BtoVm`, translated
## from the asm; this is the glue between them, written label by label.
##
## Label 0x17771's `update_crash_state(3)` (the start line after a lap) is `CarSim._finish_check`
## (plugins.finish_check with plugins).

const NONE := -1
## detect_penalty's tile words (own_tile).
const TILE_VARS := ["state.game_startcol", "state.game_startcol2", "state.game_startrow", "state.game_startrow2"]

## state.field_2F2 / field_2F4: the path piece now and the one before.
var piece_now := 0
var piece_prev := 0
## state.field_45B (2: going back along the path), field_45C (a counter), field_45D (arrow).
var state45b := 0
var state45c := 0
var state45d := 0
## playerstate.car_trackdata3_index (-1: none), car_vec_unk3, field_CE, field_CD, field_48, field_B6.
var path_index := 0
var point := Vector3i.ZERO
var point_step := 0
var crossings := 0
var direction := 0
var field_b6 := 0  # written by sub_18D60 at +12h of car_vec_unk3; stops the right arrow
## The opponent's: car_vec_unk4 / car_vec_unk5 (the points beside its guide point, which it aims
## between when the player is close) and state.field_3F9 (its target speed, mph).
var left := Vector3i.ZERO
var right := Vector3i.ZERO
var target_speed := 0
## state.game_penalty, penalty_time, show_penalty_counter.
var penalty := 0
## Two cars on the guide's path (a second player, CarSim.human; SimPlugins.attach_to): the original
## keeps one car's tile in state.game_startcol/col2/row/row2, where detect_penalty returns at once
## while the car stays on it, so each guide keeps its own (tile, set around detect_penalty) and the
## other car's never makes it search the path again.
var own_tile := false
var tile := PackedInt32Array([0, 0, 0, 0])
var penalty_time := 0
var show_penalty := 0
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
	crossings = 0
	direction = 0
	penalty = 0
	penalty_time = 0
	show_penalty = 0
	field_b6 = 0
	if map == null or map.setup_error != 0:
		_map = null  # a track the original's track_setup rejects has no path to follow
		return
	var vm := map.vm
	vm.set_var("state.game_startcol", vm.get_byte("startcol2"))
	vm.set_var("state.game_startcol2", vm.get_byte("startcol2"))
	vm.set_var("state.game_startrow", vm.get_byte("startrow2"))
	vm.set_var("state.game_startrow2", vm.get_byte("startrow2"))
	tile = PackedInt32Array([vm.get_byte("startcol2"), vm.get_byte("startcol2"), vm.get_byte("startrow2"), vm.get_byte("startrow2")])
	var first := vm.guide_point(path_index, point_step)
	point = first.point
	field_b6 = first.word12  # sub_18D60 writes field_B6 when its output is car_vec_unk3
	point_step += 1


## init_game_state for the opponent: its route index (car_trackdata3_index) and step start at 0, and
## sub_18D60 gives the first guide point of trackdata3[0] with its target speed.
func reset_opponent(map: TrackMap) -> void:
	reset(map)
	point = Vector3i.ZERO
	point_step = 0
	field_b6 = 0
	if _map == null:
		return
	opponent_point()


## sub_18D60(trackdata3[car_trackdata3_index], &car_vec_unk3, field_CE++, &field_3F9) as opponent_op
## calls it; returns al (the route piece is done).
func opponent_point() -> bool:
	var got := _map.vm.opponent_point(path_index, point_step)
	point_step = (point_step + 1) & 0xFF
	point = got.point
	left = got.left
	right = got.right
	field_b6 = got.b6
	target_speed = got.speed
	return got.done != 0


## opponent_op's step to the next guide point: on to the next route piece when this one is done, and
## past the last piece (0 in trackdata3) back to the first with a lap counted (field_CD).
func opponent_advance() -> void:
	if opponent_point():
		path_index += 1
		if _map.vm.route_piece(path_index) == 0:
			crossings += 1
			path_index = 0
		point_step = 0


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
	# mat_rot_zxy(vz, vy, vx, 1): the car's matrix inverted, world to car axes
	var to_car := Mat14.rot_zxy(sim.wheels.rot_z, sim.wheels.rot_x, -sim.heading_units, 1)
	var old45b := state45b
	var piece := piece_now
	if own_tile:
		for i in TILE_VARS.size():
			vm.set_var(TILE_VARS[i], tile[i])
	var found := vm.detect_penalty(lx, lz, piece)
	if own_tile:
		for i in TILE_VARS.size():
			tile[i] = vm.get_var(TILE_VARS[i])
	if _map.pieces != null:
		_map.pieces.guide(found, lx, lz)  # a plugin piece's path callable on its tiles
	piece = found.piece
	var counter: int = found.counter
	var fps := sim.state.fps
	var depth := 0  # si
	var v32z := 0
	var v28 := Vector3i.ZERO
	var best := 0  # var_3A
	var step_i := 0  # var_2C
	var done := 0  # var_2A
	var label := 0x172CB if found.found != 0 else 0x173B3
	while true:
		match label:
			0x172CB:
				if counter == -2:
					state45b = 1
					label = 0x172E4
				else:
					label = 0x172D8
			0x172D8:
				if state45b == 1:
					state45b = 0
					label = 0x172E4
				else:
					label = 0x172E9
			0x172E4:
				state45c = 0
				label = 0x172E9
			0x172E9:
				label = 0x173AD if state45b != 0 else 0x172F3
			0x172F3:
				if piece == 0 and piece_prev != 0:
					crossings += 1
					label = 0x1737B
				else:
					label = 0x17308
			0x17308:
				if counter >= 0 and counter < 3:
					state45c = 0
					piece_now = piece
					label = 0x173AD
				else:
					label = 0x17322
			0x17322:
				if counter == -1:
					label = 0x1732E
				elif counter <= 3:
					label = 0x173AD
				else:
					label = 0x1732E
			0x1732E:
				if vm.path_link("td01_track_file_cpy", piece_prev) == piece or vm.path_link("td02_penalty_related", piece_prev) == piece:
					state45c += 1
				else:
					if vm.path_link("td01_track_file_cpy", piece) == piece_prev or vm.path_link("td02_penalty_related", piece) == piece_prev:
						state45b = 2
					state45c = 1
				label = 0x17374
			0x17374:
				label = 0x173AD if state45c < 3 else 0x1737B
			0x1737B:
				piece_now = piece
				state45c = 0
				if counter > 0:
					penalty_time = counter * fps * 3
					show_penalty = (fps << 2) & 0xFF
					penalty += penalty_time
					if sim.state != null and not sim.is_opponent:  # a second player's (CarSim.human) stays its own
						sim.state.penalty = penalty  # state.game_penalty
					elif sim.state != null and sim.two_players:
						sim.state.o_penalty = penalty
				label = 0x173AD
			0x173AD:
				piece_prev = piece
				label = 0x173B3
			0x173B3:
				state45d = 0
				if state45b == 1:
					return
				if state45b == 2:
					if sim.crash_state == 0:
						state45d = 3
					piece = piece_prev
					label = 0x174C9
				else:
					label = 0x173F6
			0x173F6:
				if path_index == NONE:
					depth = 0
					label = 0x174B3
				elif old45b != 0 and state45b == 0:
					label = 0x17431
				else:
					label = 0x1740F
			0x1740F:
				if path_index == piece_now or vm.path_link("td01_track_file_cpy", piece_now) == path_index or vm.path_link("td02_penalty_related", piece_now) == path_index:
					label = 0x1743A
				else:
					label = 0x17431
			0x17431:
				path_index = NONE
				depth = 0
				label = 0x174B3
			0x1743A:
				var d := point - car
				d.y = 0 if point.y == NONE else point.y - car.y
				v32z = Mat14.mul_vector(d, to_car).z
				depth = v32z
				label = 0x174B3
			0x174B3:
				if depth >= 0x113:
					label = 0x17699
				elif path_index != NONE:
					label = 0x1764C
				else:
					piece = piece_now
					label = 0x174C9
			0x174C9:
				label = 0x17771 if vm.path_link("td02_penalty_related", piece) != NONE else 0x174DD
			0x174DD:
				done = 0
				step_i = 0
				label = 0x174E5
			0x174E5:
				var g := vm.guide_point(piece, step_i)
				done = g.done
				point = g.point
				field_b6 = g.word12
				v28 = point - car
				v28.y = -car.y if point.y == NONE else point.y - car.y
				var z := Mat14.mul_vector(v28, to_car).z
				if step_i == 0 or (z < v32z and z > 0):
					best = step_i
					v32z = z
				step_i = (step_i + 1) & 0xFF
				label = 0x174E5 if done == 0 else 0x175A5
			0x175A5:
				label = 0x175AF if state45b == 2 else 0x17640
			0x175AF:
				var a: Vector3i
				var b: Vector3i
				if best == 0:
					a = vm.guide_point(piece, 0).point
					b = vm.guide_point(piece, 1).point
				else:
					a = vm.guide_point(piece, best - 1).point
					b = vm.guide_point(piece, best).point
				var along := BtoVm.polar_angle(a.x - b.x, b.z - a.z) & 0x3FF
				depth = (-sim.heading_units - along) & 0x3FF  # car_rotate.x is minus the heading
				label = 0x17631 if (depth > 0x380 or depth < 0x80) else 0x1764C
			0x17631:
				state45b = 0
				state45c = 1
				path_index = piece
				label = 0x17643
			0x17640:
				path_index = piece_now
				label = 0x17643
			0x17643:
				point_step = best & 0xFF
				label = 0x1764C
			0x1764C:
				var g2 := vm.guide_point(path_index, point_step)
				point_step = (point_step + 1) & 0xFF
				point = g2.point
				field_b6 = g2.word12
				if g2.done != 0:
					if vm.path_link("td02_penalty_related", piece_now) != NONE:
						path_index = NONE
					else:
						path_index = vm.path_link("td01_track_file_cpy", piece_now)
					point_step = 0
				label = 0x17699
			0x17699:
				if path_index == NONE or state45b != 0:
					label = 0x17771
				else:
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
					label = 0x17771
			0x17771:
				# the start / finish line (CarSim._finish_check)
				if sim.plugins == null:
					sim._finish_check()
				else:
					sim.plugins.finish_check.call(sim)
				return
			_:
				push_error("TrackGuide: bad label %x" % label)
				return
