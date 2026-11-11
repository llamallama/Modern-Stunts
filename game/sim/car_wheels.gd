class_name CarWheels
extends RefCounted
## Port of restunts' update_player_state (stateply.c): the four wheels move
## along the car's forward direction, are tested against the track (surface,
## walls, the plane under them), fall with gravity or are pushed out of planes,
## and the car's position, heading, pitch and roll are rebuilt from them.
##
## Coordinates are the original's (x east, y up, z south, north-west corner of
## the map at the origin) and wheel positions are kept in 1/64 world units as
## whole numbers, like the original's long vectors.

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
var hard_landing := false
var _wall_pushed := false  # a wall moved the wheels this tick: later resets must keep that move

# Per tick working state.
var _wp: Array[Vector3] = []  # vecl_1C0, wheel positions in 1/64 units
var _wprev: Array[Vector3] = []  # vecl_176, positions at the start of the tick
var _wheel_ang: Array[int] = [0, 0, 0, 0]  # var_140someWhlData
var _ip: Array[int] = [0, 0, 0, 0]  # var_16, height above the plane
var _speed_scaled := 0
var _mat_unk := Basis.IDENTITY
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
	var m := _rot_zxy(0, 0, heading_units)
	var sum := 0.0
	for i in 4:
		var w := _mul(m, _wheel_local(i, 0)) / 64.0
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


static func _w(v: Vector3) -> Vector3i:
	return Vector3i((v / 64.0).floor())


static func _polar(z: float, y: float) -> int:
	if z == 0.0 and y == 0.0:
		return 0
	return roundi(atan2(z, y) * 1024.0 / TAU)


## One tick of update_player_state.
func move() -> void:
	var s := sim
	var map := s.track_map
	hard_landing = false
	_wall_pushed = false
	_saved_pose = [body, rot_x, rot_z, s.heading_units]
	_rot_y2 = -s.heading_units
	_rot_x2 = rot_x
	_rot_z2 = rot_z
	var f40 := (s.front_wheel_angle >> 2) if s.on_ground else 0
	_speed_scaled = (s.speed2 * 0x580) / 0x3C00
	_mat_unk = _rot_zxy(-rot_z, -rot_x, s.heading_units)
	if rot_x != 0 or rot_z != 0:
		s.pseudo_gravity = int(-_mul(_mat_unk, Vector3(0, 0, 0x82)).y)
	else:
		s.pseudo_gravity = 0
	var mat_z := Basis.IDENTITY
	var use_z := (s.angle_z & 0x3FF) != 0
	if use_z:
		mat_z = _rot_zxy(0, 0, -s.angle_z)
	# Upside down: stick to the surface above while fast enough.
	var up_y := _mul(_mat_unk, Vector3(0, 0x7530, 0)).y
	_f0 = 0
	_e4 = Vector3.ZERO
	if s.on_ground and up_y < 0.0:
		if s.speed2 > 0x1E00:
			_f0 = 192
			_e4 = _mul(_mat_unk, Vector3(0, -192, 0))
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
			local = _mul(mat_z, local)
		var p := _mul(_mat_unk, local) + body
		_wprev.append(p)
		var ang := s.wheel_angle36
		if f40 != 0 and i < 2:
			ang -= f40
		_wheel_ang[i] = ang
		if _speed_scaled != 0:
			p += _plane_move(-1, _speed_scaled, ang)
		_wp.append(p)

	# Stage 2: test the wheels, up to four passes while walls interfere.
	var pass_no := 0
	while true:
		pass_no += 1
		if pass_no == 5:
			s.wheel_angle36 = 0x200
			s.crash(1, "5 passes")
			break
		var wall_hit := false
		for i in 4:
			if _wheel_pass(i):
				wall_hit = true
				break
		if not wall_hit:
			break
	var water := true
	for i in 4:
		if s.surface_whl[i] != TrackMap.WATER:
			water = false
	if water:
		s.crash(2, "water")

	# Stage 3: record contact points, let the suspension settle, rebuild the pose.
	for i in 4:
		whl1[i] = Vector3(_w(_wp[i]))
		var ee := _suspension(_ip[i], i)
		if rot_z == 0 and rot_x == 0:
			_wp[i].y += ee + 0x180
		else:
			_wp[i] += _mul(_mat_unk, Vector3(0, ee + 0x180, 0))
	_update_pose()
	_check_top_points()
	_publish()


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
			v = Basis(Vector3.UP, -wheel_angle * UNIT) * v
		return _mul(_mat_unk, v)
	var p: TrackMap.TrackPlane = map.planes[plane]
	var yaw: int
	if p.xy == _rot_x2 and p.yz == _rot_z2:
		yaw = _rot_y2
	else:
		var moved := _mul(_mat_unk, v)
		var in_plane := p.rotation.transposed() * moved
		yaw = _polar(-in_plane.x, in_plane.z)
	yaw += wheel_angle
	if yaw != 0:
		v = Basis(Vector3.UP, -yaw * UNIT) * v
	return _mul(p.rotation, v)


## Tests wheel i; returns true when a wall changed the move and the pass must restart.
func _wheel_pass(i: int) -> bool:
	var s := sim
	var map := s.track_map
	var pos := _w(_wp[i])
	var hit := map.probe3(pos, Vector3i(whl1[i]))
	s.surface_whl[i] = hit.surface
	var ip := map.height_above(hit, pos.x, pos.y, pos.z)
	if hit.wall != TrackMap.NO_WALL and ip > hit.wall_min and ip < hit.wall_height:
		if _wall(hit, i):
			return true
	while true:
		if ip > 0:
			if _f0 > 0 and ip < 0x18:
				_wp[i] += _e4
				_ip[i] = ip
				return false
			s.wheel_fall[i] += FALL[i]
			_wp[i].y -= s.wheel_fall[i]
			pos = _w(_wp[i])
			ip = map.height_above(hit, pos.x, pos.y, pos.z)
			if ip > 0xC:
				s.surface_whl[i] = 0
		_ip[i] = ip
		if ip > 0:
			return false
		if ip == 0:
			_land(i)
			return false
		# Below the plane.
		var p: TrackMap.TrackPlane = map.planes[hit.plane]
		var origin := Vector3(p.origin.x + hit.center.x, p.origin.y + hit.terrain_height, p.origin.z + hit.center.y)
		var inverse := p.rotation.transposed()
		var old_rel := (inverse * (Vector3(_w(_wprev[i])) - origin)).floor()
		var new_rel := (inverse * (Vector3(_w(_wp[i])) - origin)).floor()
		var penalty := false
		if not hit.low_flag and old_rel.y < -12.0 and new_rel.y < -12.0:
			if new_rel.y <= -24.0:
				hit.plane = 0
				hit.low_flag = true
				pos = _w(_wp[i])
				ip = map.height_above(hit, pos.x, pos.y, pos.z)
				continue
			s.crash(5, "under structure")
			penalty = true
		if floorf(new_rel.y) == 0.0:
			_wp[i] -= _plane_move(hit.plane, 0x40, _wheel_ang[i])
		elif old_rel.y > 0.0 and new_rel.y < 0.0:
			if not _wall_pushed:
				_cross_plane(i, hit, old_rel, new_rel)
			_push_out(i, hit, penalty)
		else:
			if not _wall_pushed:
				_wp[i] = _wprev[i] + _plane_move(hit.plane, _speed_scaled, _wheel_ang[i])
			_push_out(i, hit, penalty)
		_land(i)
		return false
	return false


## The wheel went from above the plane to below it during the move: advance it
## to the crossing point, then the rest of the way along the plane.
func _cross_plane(i: int, hit: TrackMap.Hit, old_rel: Vector3, new_rel: Vector3) -> void:
	var a := Vector3(new_rel.x, new_rel.z, -new_rel.y)  # vec_1C after the y/z exchange
	var b := Vector3(old_rel.x, old_rel.z, -old_rel.y)  # vec_C
	# vector_op_unk: where the segment b -> a crosses z = 0.
	var t := 0.0 - b.z
	var u := a.z - b.z
	if u < 0.0:
		t /= 2.0
		u /= 2.0
	var cross := Vector3(0, 0, 0)
	if u != 0.0:
		cross.x = floorf((a.x - b.x) * t / u + b.x)
		cross.y = floorf((a.y - b.y) * t / u + b.y)
	var travelled := ((a - cross) * 64.0).length()
	var f4 := float(sim.wheel_fall[i] + _speed_scaled)
	var f2 := f4 - travelled
	var part := Vector3.ZERO
	if f4 != 0.0:
		part = ((_wp[i] - _wprev[i]) * f2 / f4).floor()
	_wp[i] = _wprev[i] + part + _plane_move(hit.plane, int(travelled), _wheel_ang[i])


## Lifts a wheel that is still under the plane straight out along the normal.
func _push_out(i: int, hit: TrackMap.Hit, penalty: bool) -> void:
	var pos := _w(_wp[i])
	var ip := sim.track_map.height_above(hit, pos.x, pos.y, pos.z)
	if ip >= 0:
		return
	if penalty:
		ip = -ip + 6
	var p: TrackMap.TrackPlane = sim.track_map.planes[hit.plane]
	_wp[i] += _mul(p.rotation, Vector3(0, -ip * 64.0, 0))


func _land(i: int) -> void:
	var s := sim
	if s.wheel_fall[i] > 0xFA:
		hard_landing = true
	if s.wheel_fall[i] > 0x5AEB:
		s.crash(1, "fall too fast")
	s.wheel_fall[i] = 0


## A wheel crossed a wall line: stop it there, push every wheel off the wall
## and slide the remainder of the move along it. Returns true if it did.
func _wall(hit: TrackMap.Hit, i: int) -> bool:
	var s := sim
	var start := Vector3(hit.wall_start.x, 0, hit.wall_start.y)
	var turn := Basis(Vector3.UP, (-hit.wall_orientation - 0x100) * UNIT)
	var old_pos := whl1[i]
	var new_pos := Vector3(_w(_wp[i]))
	var c := turn * Vector3(old_pos.x - start.x, 0, old_pos.z - start.z)  # vec_C
	var n := turn * Vector3(new_pos.x - start.x, 0, new_pos.z - start.z)  # vec_1C
	c = c.floor()
	n = n.floor()
	if n.z > 0 and c.z > 0:
		return false
	if n.z < 0 and c.z < 0:
		return false
	_wall_pushed = true
	var swapped := false
	if n.z > c.z:
		swapped = true
		var tmp := n
		n = c
		c = tmp
	var f4: float
	var f2: float
	if n.z == 0.0:
		f4 = _speed_scaled
		f2 = 0.0
	elif c.z == 0.0:
		f4 = 0.0
		f2 = _speed_scaled
	else:
		var t := 0.0 - c.z
		var u := n.z - c.z
		if u < 0.0:
			t /= 2.0
			u /= 2.0
		var cross := Vector3((n.x - c.x) * t / u + c.x, (n.y - c.y) * t / u + c.y, 0)
		cross = cross.floor()
		f2 = ((n - cross) * 64.0).length()
		f4 = _speed_scaled - f2
	var along := (s.heading_units - hit.wall_orientation) & 0x3FF
	var slide := Vector3(0, 0, f2)
	var wall_dir := hit.wall_orientation
	if along < 0x100 or along > 0x300:
		slide.x = 768.0
	else:
		wall_dir = (hit.wall_orientation + 0x200) & 0x3FF
		slide.x = -768.0
	if swapped:
		slide.x = -slide.x
	var wall_mat := _rot_zxy(-rot_z, -rot_x, wall_dir)
	var push := _mul(wall_mat, slide)
	var angle := (s.heading_units - wall_dir) & 0x3FF
	var negative := false
	if angle > 0x100:
		angle = 0x400 - angle
		negative = true
	var limit := (0x64 - ((angle * 0x46) >> 8)) << 8
	if s.speed2 > limit:
		s.wheel_angle36 = -angle * 2 if negative else angle * 2
		s.crash(1, "wall")
	for j in 4:
		var part := Vector3.ZERO
		if f4 != 0.0:
			part = ((_wp[j] - _wprev[j]) * f4 / _speed_scaled).floor()
		_wp[j] = part + push + _wprev[j]
	return true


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
	if ip < 0 and rc2[w] > -ip:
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
		if ip + rc2[w] > -288:
			rc2[w] += ip
		else:
			rc2[w] += (ip * 3) >> 2
			if rc2[w] < -384:
				rc2[w] = -384
		delta = old - rc2[w] + ip
	return old + delta


## Body position, heading, pitch and roll from the four wheel positions.
func _update_pose() -> void:
	var s := sim
	body = (_wp[0] + _wp[1] + _wp[2] + _wp[3]) / 4.0
	body = body.floor()
	var v: Array[Vector3] = []
	for i in 4:
		v.append(_wp[i] - body)
	if body.y < 0.0:
		body.y = 0.0
	body.x = clampf(body.x, 0xF00, 0x1DF0FF)
	body.z = clampf(body.z, 0xF00, 0x1DF0FF)
	var ee := v[3].x + v[2].x - v[0].x - v[1].x
	var f2 := v[3].z + v[2].z - v[0].z - v[1].z
	var minus_y := _polar(ee, -f2) & 0x3FF
	s.heading_units = (-minus_y) & 0x3FF
	var unyaw := Basis(Vector3.UP, minus_y * UNIT)
	for i in 4:
		v[i] = _mul(unyaw, v[i])
	f2 = v[3].z + v[2].z - v[0].z - v[1].z
	var f4 := v[3].y + v[2].y - v[0].y - v[1].y
	if f4 == 0.0 and f2 < 0.0:
		rot_x = 0
	else:
		rot_x = _polar(-f2, f4) - 0x100
		if absi(rot_x) < 2:
			rot_x = 0
	if rot_x != 0:
		var unpitch := Basis(Vector3.RIGHT, rot_x * UNIT)
		for i in 4:
			v[i] = _mul(unpitch, v[i])
	f2 = v[1].x + v[2].x - v[0].x - v[3].x
	f4 = v[1].y + v[2].y - v[0].y - v[3].y
	if f4 == 0.0 and f2 > 0.0:
		rot_z = 0
	else:
		rot_z = _polar(f2, f4) - 0x100
		if absi(rot_z) < 2:
			rot_z = 0


## The points on top of the car must not go through a plane: that is a crash.
func _check_top_points() -> void:
	var s := sim
	var map := s.track_map
	var m := _rot_zxy(-rot_z, -rot_x, s.heading_units)
	var top := s.car.collide_box.y * 64.0
	for i in 4:
		var raw := s.car.wheel_coords[i]
		var p := _mul(m, Vector3(raw.x, top, raw.z)) + body
		var pos := _w(p)
		var hit := map.probe3(pos, Vector3i(whl2[i]))
		var here := map.height_above(hit, pos.x, pos.y, pos.z)
		if hit.plane < 4:
			if here <= 0:
				s.crash(5, "top point under ground")
		else:
			var plane := hit.plane
			var before_pos := Vector3i(whl2[i])
			var hit2 := map.probe3(before_pos, pos)
			# update_player_state skips this check while game_replay_mode is 1 (the start sequence)
			if hit2.plane == plane and not s.intro_active:
				var was := map.height_above(hit2, before_pos.x, before_pos.y, before_pos.z)
				if (here < 0 and was > 0) or (here > 0 and was < 0):
					s.crash(5, "top point crossed plane")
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
		s.wheel_xz[i] = Vector2(whl1[i].x, whl1[i].z)
