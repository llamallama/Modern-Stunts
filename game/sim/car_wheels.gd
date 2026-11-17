class_name CarWheels
extends RefCounted
## Port of the original's update_player_state (asmorig/seg001.asm; the names of restunts'
## stateply.c): the four wheels move along the car's forward direction, are tested against the
## track (surface, walls, the plane under them), fall with gravity or are pushed out of planes,
## and the car's position, heading, pitch and roll are rebuilt from them.
##
## Coordinates are the original's (x east, y up, z north, south-west corner of the map at the
## origin) and wheel positions are kept in 1/64 world units as whole numbers, like the original's
## long vectors.

const FALL := [21, 21, 15, 15]  # word_3BD72, per tick gravity step
const UNIT := TAU / 1024.0

var sim: CarSim
## Body centre in 1/64 units (pState_lvec1).
var body := Vector3.ZERO
## Pitch (nose up positive) and roll (minusRotate z) in 1/1024 turns.
var rot_x := 0
var rot_z := 0
var rc2: Array[int] = [0, 0, 0, 0]  # suspension
var rc4: Array[int] = [0, 0, 0, 0]
var rc5: Array[int] = [0, 0, 0, 0]
## Wheel contact positions after the last tick, world units (car_whlWorldCrds1), and the
## positions of the points on top of the car (car_whlWorldCrds2).
var whl1: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var whl2: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var passes := 0  # wheel passes the last tick took (5: gave up, the "5 passes" crash)
## Set when this tick used a wheel's stored angle (var_140someWhlData) although the car had no speed: the
## original only stores that angle while moving and otherwise reads what an earlier call left on the stack.
var stale_angle_used := false
var debug := false  # test_physics_diff.gd: print the wheel passes of this tick

# Per tick working state.
var _wp: Array[Vector3] = []  # vecl_1C0, wheel positions in 1/64 units
var _wprev: Array[Vector3] = []  # vecl_176, positions at the start of the tick
var _wheel_ang: Array[int] = [0, 0, 0, 0]  # var_140someWhlData
var _ip: Array[int] = [0, 0, 0, 0]  # var_16, height above the plane
var _speed_scaled := 0
var _mat_unk := Mat14.identity()
var _f0 := 0
var _e4 := Vector3.ZERO
var _saved_pose := []  # body, pitch, roll, heading at the start of the tick
var _rot_y2 := 0  # minusRotate_y_2: minus the heading at the start of the tick
var _rot_x2 := 0
var _rot_z2 := 0


func _init(owner: CarSim) -> void:
	sim = owner


## Places the car on the ground under (x, z) with the given heading.
func reset(x: float, z: float, heading_units: int, y: float) -> void:
	rot_x = 0
	rot_z = 0
	rc2 = [0, 0, 0, 0]
	rc4 = [0, 0, 0, 0]
	rc5 = [0, 0, 0, 0]
	sim.wheel_fall = [0, 0, 0, 0]
	var m := _mat(0, 0, heading_units)
	var sum := 0.0
	for i in 4:
		var w := _imul(m, _wheel_local(i, 0)) / 64.0
		var at := Vector3(x + w.x, y, z + w.z).floor()
		if sim.track_map != null:
			var hit := sim.track_map.probe3(Vector3i(at), Vector3i(at))
			at.y = floorf(sim.track_map.ground_height(hit, at.x, at.z))
		whl1[i] = at
		whl2[i] = at
		sum += at.y
	body = Vector3(x, sum / 4.0 + 6.0, z) * 64.0
	_publish()


func _wheel_local(i: int, rc: int) -> Vector3:
	var raw := sim.car.wheel_coords[i]
	return Vector3(raw.x, -(rc + 0x180), raw.z)


## Y rotation applied last: v' = Y(y) X(x) Z(z) v, angles in 1/1024 turns.
static func _rot_zxy(z: int, x: int, y: int) -> Basis:
	return Basis(Vector3.UP, y * UNIT) * Basis(Vector3.RIGHT, x * UNIT) * Basis(Vector3.BACK, z * UNIT)


static func _mul(m: Basis, v: Vector3) -> Vector3:
	return (m * v).floor()


## The 14 bit fixed point versions the physics uses, as the original does (Mat14).
static func _mat(z: int, x: int, y: int) -> PackedInt32Array:
	return Mat14.rot_zxy(z, x, y, 0)


static func _imul(m: PackedInt32Array, v: Vector3) -> Vector3:
	return Vector3(Mat14.mul_vector(Vector3i(v), m))


## vector_op_unk(a, b, out, 0) of seg012.asm: where the segment b -> a crosses z = 0, 16 bit words,
## `imul`/`idiv`, and a LOGICAL `shr` when a.z - b.z is negative. Returns (x, y, 0).
static func _vector_op_unk(a: Vector3i, b: Vector3i) -> Vector3i:
	var var4 := CarSim._s16(0 - b.z) & 0xFFFF
	var var2 := CarSim._s16(a.z - b.z) & 0xFFFF
	if var2 >= 0x8000:
		var4 >>= 1
		var2 >>= 1
	return Vector3i(
		CarSim._s16(_tdiv(CarSim._s16(a.x - b.x) * CarSim._s16(var4), CarSim._s16(var2)) + b.x),
		CarSim._s16(_tdiv(CarSim._s16(a.y - b.y) * CarSim._s16(var4), CarSim._s16(var2)) + b.y),
		0)


## polarRadius3D of (a - cross) << 6, the length the wall and plane crossings travel.
static func _crossing_length(a: Vector3i, cross: Vector3i) -> int:
	var d := Vector3i(CarSim._s16((a.x - cross.x) << 6), CarSim._s16((a.y - cross.y) << 6), CarSim._s16((a.z - cross.z) << 6))
	# the result is a 16 bit word that the callers go on to use as a signed number
	return CarSim._s16(BtoVm.polar_radius(CarSim._s16(BtoVm.polar_radius(d.x, d.y)), d.z))


## A 32 bit product as __aFlmul leaves it (wrapped), then divided like __aFldiv (truncating).
static func _muldiv32(a: int, b: int, divisor: int) -> int:
	var product := (a * b) & 0xFFFFFFFF
	if product >= 0x80000000:
		product -= 0x100000000
	return _tdiv(product, divisor)


static func _w(v: Vector3) -> Vector3i:
	return Vector3i((v / 64.0).floor())


## One tick of update_player_state. `other`: the opponent, for the player's call (its stopped crashed
## car reads words the opponent's wheel positions left).
func move(other: CarSim = null) -> void:
	var s := sim
	var map := s.track_map
	var res: RaceState = s.state
	if res != null:
		for i in 4:  # the contact distances start from what update_car_speed and update_grip left there
			_ip[i] = res.residue_grip[i]
	stale_angle_used = false
	_saved_pose = [body, rot_x, rot_z, s.heading_units]
	_rot_y2 = -s.heading_units
	_rot_x2 = rot_x
	_rot_z2 = rot_z
	var f40 := (s.front_wheel_angle >> 2) if s.on_ground else 0
	_speed_scaled = (s.speed2 * 0x580) / (0x1E00 if s.state.fps == 10 else 0x3C00)
	_mat_unk = _mat(-rot_z, -rot_x, s.heading_units)
	if rot_x != 0 or rot_z != 0:
		s.pseudo_gravity = int(-_imul(_mat_unk, Vector3(0, 0, 0x82)).y)
	else:
		s.pseudo_gravity = 0
	var mat_z := Mat14.identity()
	var use_z := (s.angle_z & 0x3FF) != 0
	if use_z:
		mat_z = _mat(0, 0, -s.angle_z)
	# Upside down: stick to the surface above while fast enough.
	var up_y := _imul(_mat_unk, Vector3(0, 0x7530, 0)).y
	_f0 = 0
	_e4 = Vector3.ZERO
	if s.on_ground and up_y < 0.0:
		if s.speed2 > 0x1E00:
			_f0 = 192
			_e4 = _imul(_mat_unk, Vector3(0, -192, 0))
		else:
			_f0 = -192

	# Stage 1: wheels at the body's pose, moved along its forward direction.
	_wp = []
	_wprev = []
	for i in 4:
		var local := _wheel_local(i, rc2[i])
		if _f0 < 0:
			local.y -= _f0
		if use_z:
			local = _imul(mat_z, local)
		var p := _imul(_mat_unk, local) + body
		_wprev.append(p)
		var ang := s.wheel_angle36
		if f40 != 0 and i < 2:
			ang -= f40
		if _speed_scaled != 0 or res == null:
			_wheel_ang[i] = ang
			if res != null:  # var_140someWhlData is only stored while moving
				res.residue_plane[i] = CarSim._s16(ang)
				if s.is_opponent:
					res.residue_opp[i] = CarSim._s16(ang)
			if _speed_scaled != 0:
				if sim.plugins == null:
					p += _plane_move(-1, _speed_scaled, ang)
				else:
					p += sim.plugins.plane_move.call(self, -1, _speed_scaled, ang)
		_wp.append(p)
	if _speed_scaled == 0 and res != null:
		# stopped: the angles are whatever an earlier call left in that stack slot
		for i in 4:
			_wheel_ang[i] = res.residue_opp[i] if s.is_opponent else res.residue_plane[i]
		if not s.is_opponent and other != null and s.last_speed != 0 and s.crash_state != 0:
			var words := other.wheels.rear_wheel_words()
			for i in 4:
				_wheel_ang[i] = words[i]
				res.residue_plane[i] = words[i]

	# Stage 2: test the wheels, up to four passes while walls interfere.
	var pass_no := 0
	while true:
		pass_no += 1
		passes = pass_no
		if pass_no == 5:
			s.wheel_angle36 = 0x200
			if s.plugins == null:
				s.crash(1, "5 passes")
			else:
				s.plugins.crash.call(s, 1, "5 passes")
			break
		var wall_hit := false
		for i in 4:
			if sim.plugins == null:
				if _wheel_pass(i):
					wall_hit = true
					break
			elif sim.plugins.wheel_pass.call(self, i):
				wall_hit = true
				break
		if not wall_hit:
			break
	var water := true
	for i in 4:
		if s.surface_whl[i] != TrackMap.WATER:
			water = false
	if water:
		if s.plugins == null:
			s.crash(2, "water")
		else:
			s.plugins.crash.call(s, 2, "water")

	# Stage 3: record contact points, let the suspension settle, rebuild the pose.
	for i in 4:
		whl1[i] = Vector3(_w(_wp[i]))
		var ee: int
		if sim.plugins == null:
			ee = _suspension(_ip[i], i)
		else:
			ee = sim.plugins.suspension.call(self, _ip[i], i)
		if rot_z == 0 and rot_x == 0:
			_wp[i].y += ee + 0x180
		else:
			_wp[i] += _imul(_mat_unk, Vector3(0, ee + 0x180, 0))
	_update_pose()
	if s.state.input_mode != 2:  # game_inputmode 2 jumps from loc_1620A to loc_16840
		_check_top_points()
	_publish()


## The player's wall and plane rotations: their words 4-7 lie where a stopped opponent reads its wheel
## angles.
func _keep_rotation_words(m: PackedInt32Array) -> void:
	if sim.state != null and not sim.is_opponent:
		for k in 4:
			sim.state.residue_opp[k] = CarSim._s16(m[4 + k])


## The words a stopped, crashed player car reads as wheel angles: the opponent's rear wheels in world
## coordinates, as its update left them (the high word of wheel 2's z, wheel 3's x low and high, its
## y low), from its present pose (Chocolate's restore_crash_wheel_headings).
func rear_wheel_words() -> PackedInt32Array:
	var s := sim
	var m := _mat(-rot_z, -rot_x, s.heading_units)
	var adjust := 0
	if s.on_ground and s.speed2 <= 0x1E00 and _imul(m, Vector3(0, 30000, 0)).y < 0.0:
		adjust = 192
	var use_z := (s.angle_z & 0x3FF) != 0
	var mat_z := _mat(0, 0, -s.angle_z) if use_z else Mat14.identity()
	var w := PackedInt32Array()
	for i in [2, 3]:
		var local := _wheel_local(i, rc2[i])
		local.y = CarSim._s16(int(local.y) + adjust)
		if use_z:
			local = _imul(mat_z, local)
		var r := Mat14.mul_vector(Vector3i(local), m)
		if i == 2:
			w.append(CarSim._s16(((int(body.z) + CarSim._s16(r.z)) & 0xFFFFFFFF) >> 16))
		else:
			var x := (int(body.x) + CarSim._s16(r.x)) & 0xFFFFFFFF
			w.append(CarSim._s16(x))
			w.append(CarSim._s16(x >> 16))
			w.append(CarSim._s16(int(body.y) + CarSim._s16(r.y)))
	return w


## A solid object was hit: the original returns before storing the new pose.
func undo_pose() -> void:
	body = _saved_pose[0]
	rot_x = _saved_pose[1]
	rot_z = _saved_pose[2]
	sim.heading_units = _saved_pose[3]
	_publish()


## plane_rotate_op: a movement of `length` (1/64 units) along the ground in the
## car's direction, bent onto plane `plane` (-1 for none: the car's own tilt).
func _plane_move(plane: int, length: int, wheel_angle: int) -> Vector3:
	var v := Vector3(0, 0, length)
	var map := sim.track_map
	if plane < 0:
		if wheel_angle != 0:
			v = _imul(Mat14.rot_y(-wheel_angle), v)
		return _imul(_mat_unk, v)
	var p: TrackMap.TrackPlane = map.planes[plane]
	var yaw: int
	if p.xy == _rot_x2 and p.yz == _rot_z2:
		yaw = _rot_y2
	else:
		var moved := _imul(_mat_unk, v)
		var in_plane := _imul(Mat14.transpose(p.matrix), moved)
		yaw = BtoVm.polar_angle(-int(in_plane.x), int(in_plane.z))
	yaw += wheel_angle
	if yaw != 0:
		v = _imul(Mat14.rot_y(-yaw), v)
	return _imul(p.matrix, v)


## Tests wheel i; returns true when a wall changed the move and the pass must restart.
func _wheel_pass(i: int) -> bool:
	var s := sim
	var map := s.track_map
	var pos := _w(_wp[i])
	var hit := _probe(pos, Vector3i(whl1[i]))
	s.surface_whl[i] = hit.surface
	var ip := _height(hit, pos)  # loc_15257
	if debug:
		print("  port pass: wheel %d pos %s ip %d plane %d wall %d (%d..%d) surf %d fall %d" % [i, pos, ip, hit.plane, hit.wall, hit.wall_min, hit.wall_height, hit.surface, s.wheel_fall[i]])
	if hit.wall != TrackMap.NO_WALL and ip > hit.wall_min and ip < hit.wall_height:
		if s.plugins == null:
			if _wall(hit, i):
				return true
		elif s.plugins.wall.call(self, hit, i):
			return true
	while true:
		if ip > 0:
			if _f0 > 0 and ip < 0x18:
				_wp[i] += _e4
				_ip[i] = ip
				return false
			s.wheel_fall[i] += FALL[i]
			_wp[i].y -= s.wheel_fall[i]
			if s.state.fps == 10:  # twice the fall in a tick twice as long
				s.wheel_fall[i] += FALL[i]
				_wp[i].y -= s.wheel_fall[i]
			pos = _w(_wp[i])
			ip = _height(hit, pos)  # loc_156D6
			if ip > 0xC:
				s.surface_whl[i] = 0
		_ip[i] = ip
		if ip > 0:
			return false
		if ip == 0:
			if sim.plugins == null:
				_land(i)
			else:
				sim.plugins.land.call(self, i)
			return false
		# Below the plane.
		var p: TrackMap.TrackPlane = map.planes[hit.plane]
		var origin := Vector3(p.origin.x + hit.center.x, p.origin.y + hit.terrain_height, p.origin.z + hit.center.y)
		_keep_rotation_words(p.matrix)
		var inverse := Mat14.transpose(p.matrix)
		var old_rel := _imul(inverse, Vector3(_w(_wprev[i])) - origin)
		var new_rel := _imul(inverse, Vector3(_w(_wp[i])) - origin)
		if debug:
			print("  port below: wheel %d old_rel %s new_rel %s wp %s wprev %s" % [i, old_rel, new_rel, _wp[i], _wprev[i]])
		if _speed_scaled == 0:
			stale_angle_used = true
		var penalty := false
		if not hit.low_flag and old_rel.y < -12.0 and new_rel.y < -12.0:
			if new_rel.y <= -24.0:
				hit.plane = 0
				hit.low_flag = true
				pos = _w(_wp[i])
				ip = map.height_above(hit, pos.x, pos.y, pos.z)
				continue
			if s.plugins == null:
				s.crash(5, "under structure")
			else:
				s.plugins.crash.call(s, 5, "under structure")
			penalty = true
		if floorf(new_rel.y) == 0.0:
			if sim.plugins == null:
				_wp[i] -= _plane_move(hit.plane, 0x40, _wheel_ang[i])
			else:
				_wp[i] -= sim.plugins.plane_move.call(self, hit.plane, 0x40, _wheel_ang[i])
		elif old_rel.y > 0.0 and new_rel.y < 0.0:
			if sim.plugins == null:
				_cross_plane(i, hit, old_rel, new_rel)
			else:
				sim.plugins.cross_plane.call(self, i, hit, old_rel, new_rel)
			if s.plugins == null:
				_push_out(i, hit, penalty)
			else:
				s.plugins.push_out.call(self, i, hit, penalty)
		else:
			# asmorig `loc_159AD`: from the start-of-tick position again, also after a wall moved the wheels
			if sim.plugins == null:
				_wp[i] = _wprev[i] + _plane_move(hit.plane, _speed_scaled, _wheel_ang[i])
			else:
				_wp[i] = _wprev[i] + sim.plugins.plane_move.call(self, hit.plane, _speed_scaled, _wheel_ang[i])
			if s.plugins == null:
				_push_out(i, hit, penalty)
			else:
				s.plugins.push_out.call(self, i, hit, penalty)
		if debug:
			print("  port after: wheel %d wp %s" % [i, _wp[i]])
		if sim.plugins == null:
			_land(i)
		else:
			sim.plugins.land.call(self, i)
		return false
	return false


## The wheel's tile (build_track_object); in game_inputmode 2 (the intro's drive, loc_15D94) none: no
## wall, tarmac, plane 0, the other results as the last probe left them.
func _probe(pos: Vector3i, prev: Vector3i) -> TrackMap.Hit:
	if sim.state.input_mode != 2:
		return sim.track_map.probe3(pos, prev)
	var hit := TrackMap.Hit.new()
	hit.surface = TrackMap.ROAD  # tarmac
	hit.wall = TrackMap.NO_WALL
	hit.plane = 0
	return hit


## The height above the wheel's plane (plane_origin_op); in game_inputmode 2 the wheel's y.
func _height(hit: TrackMap.Hit, pos: Vector3i) -> int:
	if sim.state.input_mode == 2:
		return pos.y
	return sim.track_map.height_above(hit, pos.x, pos.y, pos.z)


## The wheel went from above the plane to below it during the move: advance it
## to the crossing point, then the rest of the way along the plane.
func _cross_plane(i: int, hit: TrackMap.Hit, old_rel: Vector3, new_rel: Vector3) -> void:
	# asmorig/seg001.asm `loc_15A30`: both points swap y and z (z = -y), vector_op_unk finds the crossing
	var a := Vector3i(int(new_rel.x), int(new_rel.z), int(-new_rel.y))  # vec_1C
	var b := Vector3i(int(old_rel.x), int(old_rel.z), int(-old_rel.y))  # vec_C
	var cross := _vector_op_unk(a, b)
	var travelled := _crossing_length(a, cross)  # var_EE
	var f4 := CarSim._s16(sim.wheel_fall[i] + _speed_scaled)
	var f2 := CarSim._s16(f4 - travelled)
	var delta := Vector3i(_wp[i]) - Vector3i(_wprev[i])
	var part := Vector3i(CarSim._s16(_muldiv32(delta.x, f2, f4)), CarSim._s16(_muldiv32(delta.y, f2, f4)), CarSim._s16(_muldiv32(delta.z, f2, f4)))
	if sim.plugins == null:
		_wp[i] = _wprev[i] + Vector3(part) + _plane_move(hit.plane, travelled, _wheel_ang[i])
	else:
		_wp[i] = _wprev[i] + Vector3(part) + sim.plugins.plane_move.call(self, hit.plane, travelled, _wheel_ang[i])


## Lifts a wheel that is still under the plane straight out along the normal.
func _push_out(i: int, hit: TrackMap.Hit, penalty: bool) -> void:
	var pos := _w(_wp[i])
	var ip := sim.track_map.height_above(hit, pos.x, pos.y, pos.z)
	if ip >= 0:
		return
	if penalty:
		ip = -ip + 6
	var p: TrackMap.TrackPlane = sim.track_map.planes[hit.plane]
	_wp[i] += _imul(p.matrix, Vector3(0, CarSim._s16(-ip << 6), 0))  # neg ax; shl ax, 6 on a word


func _land(i: int) -> void:
	var s := sim
	if s.plugins != null and s.wheel_fall[i] > 0:
		s.plugins.event("landing", s, {"wheel": i, "fall": s.wheel_fall[i]})
	if s.wheel_fall[i] > 0xFA:
		s.skid |= 0x20  # field_CF, for the sound
	if s.wheel_fall[i] > 0x5AEB:
		if s.plugins == null:
			s.crash(1, "fall too fast")
		else:
			s.plugins.crash.call(s, 1, "fall too fast")
	s.wheel_fall[i] = 0


## A wheel crossed a wall line: stop it there, push every wheel off the wall
## and slide the remainder of the move along it. Returns true if it did.
## Follows asmorig/seg001.asm (update_player_state, from `loc_1527C`) in 16 bit words and the
## 14 bit matrices (Mat14), and seg012.asm vector_op_unk, whose `shr` is a LOGICAL shift: the
## restunts C port (`>> 1` on a long) and the earlier float port here computed another crossing point.
func _wall(hit: TrackMap.Hit, i: int) -> bool:
	var s := sim
	var start_x := int(hit.wall_start.x)
	var start_z := int(hit.wall_start.y)
	var turn := Mat14.rot_y(-hit.wall_orientation - 0x100)
	_keep_rotation_words(turn)
	var old_pos := Vector3i(whl1[i])
	var new_pos := _w(_wp[i])
	var c := Mat14.mul_vector(Vector3i(CarSim._s16(old_pos.x - start_x), 0, CarSim._s16(old_pos.z - start_z)), turn)  # vec_C
	var n := Mat14.mul_vector(Vector3i(CarSim._s16(new_pos.x - start_x), 0, CarSim._s16(new_pos.z - start_z)), turn)  # vec_1C
	if n.z > 0 and c.z > 0:
		return false
	if n.z < 0 and c.z < 0:
		return false
	var swapped := false
	if n.z > c.z:
		swapped = true
		var tmp := n
		n = c
		c = tmp
	var speed := _speed_scaled
	var f4: int
	var f2: int
	if n.z == 0:
		f4 = speed
		f2 = 0
	elif c.z == 0:
		f4 = 0
		f2 = speed
	else:
		var cross := _vector_op_unk(n, c)
		f2 = _crossing_length(n, cross)
		f4 = CarSim._s16(speed - f2)
	var along := (s.heading_units - hit.wall_orientation) & 0x3FF
	var slide := Vector3i(0, 0, f2)
	var wall_dir := hit.wall_orientation
	if along < 0x100 or along > 0x300:
		slide.x = 768
	else:
		wall_dir = (hit.wall_orientation + 0x200) & 0x3FF
		slide.x = -768  # 0xFD00
	if swapped:
		slide.x = -slide.x
	var wall_mat := Mat14.rot_zxy(-rot_z, -rot_x, wall_dir, 0)
	var push := Mat14.mul_vector(slide, wall_mat)
	if debug:
		print("  port wall: wheel %d c %s n %s swapped %s f2 %d f4 %d speed %d slide %s dir %d push %s orient %d start %d,%d" % [i, c, n, swapped, f2, f4, speed, slide, wall_dir, push, hit.wall_orientation, start_x, start_z])
	var angle := (s.heading_units - wall_dir) & 0x3FF
	var negative := false
	if angle > 0x100:
		angle = 0x400 - angle
		negative = true
	var limit := ((0x64 - ((angle * 0x46) >> 8)) & 0xFF) << 8
	if s.speed2 > limit:
		s.wheel_angle36 = -angle * 2 if negative else angle * 2
		if s.plugins == null:
			s.crash(1, "wall")
		else:
			s.plugins.crash.call(s, 1, "wall")
	s.skid |= 0x10  # field_CF, for the sound
	if s.plugins != null:
		s.plugins.event("wall", s, {"wheel": i, "speed": s.speed2})
	for j in 4:
		var part := Vector3i.ZERO
		if f4 != 0:
			var delta := Vector3i(_wp[j]) - Vector3i(_wprev[j])
			part = Vector3i(CarSim._s16(_muldiv32(delta.x, f4, speed)), CarSim._s16(_muldiv32(delta.y, f4, speed)), CarSim._s16(_muldiv32(delta.z, f4, speed)))
		_wp[j] = Vector3(part + push + Vector3i(_wprev[j]))
	return true


## Integer division truncating towards zero, as idiv and __aFldiv do.
static func _tdiv(a: int, b: int) -> int:
	if b == 0:
		return 0
	var q := absi(a) / absi(b)
	return -q if (a < 0) != (b < 0) else q


## carState_rc_op: suspension travel of wheel w given its height above the plane.
func _suspension(ip: int, w: int) -> int:
	var old := rc2[w]
	var delta := 0
	if rc5[w] != 0:
		if rc5[w] < 0:
			rc5[w] += 4
			if rc5[w] > 0:
				rc5[w] = 0
		else:
			rc5[w] -= 4
			if rc5[w] < 0:
				rc5[w] = 0
	# carState_rc_op works in 16 bit words; the contact distance can be a stack leftover of any size
	ip = CarSim._s16(ip)
	if ip < 0 and rc2[w] > CarSim._s16(-ip):
		ip = 0
	if ip == 0:
		if rc2[w] > rc5[w]:
			rc2[w] -= 0x80
			if rc2[w] < rc5[w]:
				rc2[w] = rc5[w]
			delta = old - rc2[w]
		elif rc2[w] < rc5[w]:
			rc2[w] += 0x80
			if rc2[w] > rc5[w]:
				rc2[w] = rc5[w]
	elif ip > 0:
		rc2[w] += mini(ip, 0xC0)
		if rc2[w] > 0x180:
			rc2[w] = 0x180
		rc4[w] = 0
	else:
		if CarSim._s16(ip + rc2[w]) > -288:
			rc2[w] = CarSim._s16(rc2[w] + ip)
		else:
			rc2[w] = CarSim._s16(rc2[w] + (CarSim._s16(ip * 3) >> 2))
			if rc2[w] < -384:
				rc2[w] = -384
		delta = CarSim._s16(old - rc2[w] + ip)
	return CarSim._s16(old + delta)


## Body position, heading, pitch and roll from the four wheel positions
## (asmorig/seg001.asm from `code_update_globalPos`): 16 bit words, polarAngle's table, Mat14.
func _update_pose() -> void:
	var s := sim
	body = ((_wp[0] + _wp[1] + _wp[2] + _wp[3]) / 4.0).floor()  # the sum >> 2
	var v: Array[Vector3i] = []
	for i in 4:
		var d := _wp[i] - body
		v.append(Vector3i(CarSim._s16(int(d.x)), CarSim._s16(int(d.y)), CarSim._s16(int(d.z))))
	if body.y < 0.0:
		body.y = 0.0
	body.x = _clamp_position(body.x)
	body.z = _clamp_position(body.z)
	var ee := CarSim._s16(v[3].x + v[2].x - v[0].x - v[1].x)
	var f2 := CarSim._s16(v[3].z + v[2].z - v[0].z - v[1].z)
	var minus_y := BtoVm.polar_angle(ee, CarSim._s16(-f2)) & 0x3FF
	s.heading_units = (-minus_y) & 0x3FF
	var unyaw := Mat14.rot_y(minus_y)
	for i in 4:
		v[i] = Mat14.mul_vector(v[i], unyaw)
	f2 = CarSim._s16(v[3].z + v[2].z - v[0].z - v[1].z)
	var f4 := CarSim._s16(v[3].y + v[2].y - v[0].y - v[1].y)
	if f4 == 0 and f2 < 0:
		rot_x = 0
	else:
		rot_x = CarSim._s16(BtoVm.polar_angle(CarSim._s16(-f2), f4) - 0x100)
		if absi(rot_x) < 2:
			rot_x = 0
	if rot_x != 0:
		var unpitch := Mat14.rot_x(rot_x)
		for i in 4:
			v[i] = Mat14.mul_vector(v[i], unpitch)
	f2 = CarSim._s16(v[1].x + v[2].x - v[0].x - v[3].x)
	f4 = CarSim._s16(v[1].y + v[2].y - v[0].y - v[3].y)
	if f4 == 0 and f2 > 0:
		rot_z = 0
	else:
		rot_z = CarSim._s16(BtoVm.polar_angle(f2, f4) - 0x100)
		if absi(rot_z) < 2:
			rot_z = 0


## The position clamp of the asm: past 0x1DF100 it becomes 0x1DF0FF, below 0xF00 it becomes 0xF00.
static func _clamp_position(v: float) -> float:
	if v > 0x1DF100:
		return 0x1DF0FF
	if v < 0xF00:
		return 0xF00
	return v


## The points on top of the car must not go through a plane: that is a crash.
func _check_top_points() -> void:
	var s := sim
	var map := s.track_map
	# asmorig/seg001.asm `loc_16336`: mat_rot_zxy(-rot.z, -rot.x, -rot.y, 0) on (wheel x, collide_points.y2 << 6, wheel z)
	var m := Mat14.rot_zxy(-rot_z, -rot_x, s.heading_units, 0)
	var top := int(s.car.collide_box.y) * 64
	for i in 4:
		var raw := s.car.wheel_coords[i]
		var p := Vector3(Mat14.mul_vector(Vector3i(int(raw.x), top, int(raw.z)), m)) + body
		var pos := _w(p)
		var hit := map.probe3(pos, Vector3i(whl2[i]))
		var here := map.height_above(hit, pos.x, pos.y, pos.z)
		if hit.plane < 4:
			if here <= 0:
				if s.plugins == null:
					s.crash(5, "top point under ground")
				else:
					s.plugins.crash.call(s, 5, "top point under ground")
		else:
			var plane := hit.plane
			var before_pos := Vector3i(whl2[i])
			var hit2 := map.probe3(before_pos, pos)
			# update_player_state skips this check while game_replay_mode is 1 (the start sequence)
			if hit2.plane == plane and not s.state.intro_active:
				var was := map.height_above(hit2, before_pos.x, before_pos.y, before_pos.z)
				if (here < 0 and was > 0) or (here > 0 and was < 0):
					if s.plugins == null:
						s.crash(5, "top point crossed plane")
					else:
						s.plugins.crash.call(s, 5, "top point crossed plane")
		whl2[i] = Vector3(pos)


## Copies the pose into the simulation's public fields.
func _publish() -> void:
	var s := sim
	var c := (whl1[0] + whl1[1] + whl1[2] + whl1[3]) / 4.0
	s.position = Vector3(c.x, c.y, c.z - CarSim.Z_OFFSET)
	s.pitch = rot_x * UNIT
	s.roll = rot_z * UNIT
	for i in 4:
		s.wheel_y[i] = whl1[i].y
