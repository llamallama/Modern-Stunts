class_name Debris
extends RefCounted
## Flying debris: state_op_unk (spawn) and sub_19BA0 (tick), seg001. Offsets
## are from the owner in 1/64 units: car 0 or 1, 2 + index for a sign.

const SLOTS := 24

## field_42A: some piece is still flying.
var active := false
## field_38E: horizontal speed; 0 marks a free slot.
var speed: Array[int] = []
## field_3BE: vertical speed.
var rise: Array[int] = []
## field_35E, field_32E, field_2FE: heading, pitch and roll in 1/1024 turns.
var heading: Array[int] = []
var pitch: Array[int] = []
var roll: Array[int] = []
## game_longs1..3: offset from the owner.
var offset: Array[Vector3i] = []
## field_443, field_42B: owner and sceneshapes3 index (0-3 exp0-exp3 of
## GAME*.P3S, 4-7 the player car's, 8-11 the opponent's).
var owner: Array[int] = []
var shape: Array[int] = []

## The original's global random bytes; StateCopy copies it with the debris.
var kevin := KevinRandom.new()


func _init() -> void:
	clear()


func clear() -> void:
	active = false
	for list in [speed, rise, heading, pitch, roll, owner, shape]:
		list.clear()
		list.resize(SLOTS)
		list.fill(0)
	offset.clear()
	offset.resize(SLOTS)
	offset.fill(Vector3i.ZERO)


## state_op_unk: a fan of pieces about `angle`, at least `base_speed` fast.
func spawn(who: int, angle: int, base_speed: int) -> void:
	var start: int
	var spread: int
	var most: int
	var first_shape: int
	var lift: int
	if who < 2:  # a crashed car: 18 pieces all round, its own debris shapes
		start = angle
		spread = 0x400
		most = 0x12
		first_shape = who * 4 + 4
		lift = 6
	else:  # a sign: 8 pieces in a 0xC0 fan
		start = angle - 0x60
		spread = 0xC0
		most = 8
		first_shape = 0
		lift = 1
	active = true
	var free := speed.count(0)
	var count := mini(free, most)
	var made := 0
	for i in SLOTS:
		if made == count:
			break
		if speed[i] != 0:
			continue
		owner[i] = who
		shape[i] = (made & 3) + first_shape
		offset[i] = Vector3i.ZERO
		roll[i] = CarSim._s16(kevin.random() << 2)
		pitch[i] = CarSim._s16(kevin.random() << 2)
		heading[i] = ((spread * made) / count + start) & 0x3FF
		var v := ((kevin.random() * 6) >> 2) + base_speed + 0x180
		speed[i] = CarSim._s16(v)
		rise[i] = CarSim._s16(lift * speed[i]) >> 2
		made += 1


## sub_19BA0; a piece is gone below the player car's height, whoever owns it.
func update(car_y64: int, fps: int) -> void:
	var flying := false
	for i in SLOTS:
		if speed[i] == 0:
			continue
		var step := Mat14.mul_vector(Vector3i(0, 0, speed[i]), Mat14.rot_zxy(0, 0, heading[i], 1))
		rise[i] = CarSim._s16(rise[i] - 0x13)
		offset[i] += Vector3i(step.x, rise[i], step.z)
		if fps == 10:  # a tick twice as long falls twice
			rise[i] = CarSim._s16(rise[i] - 0x13)
			offset[i].y += rise[i]
		if offset[i].y + car_y64 < 0:
			speed[i] = 0
			continue
		flying = true
		roll[i] = CarSim._s16(roll[i] + 0x10)
		pitch[i] = CarSim._s16(pitch[i] + 0x10)
	active = flying
