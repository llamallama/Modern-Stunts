class_name Debris
extends RefCounted
## Flying debris, ported from the original's state_op_unk (spawn) and sub_19BA0
## (one tick), asmorig/seg001.asm. Up to 24 pieces share the slots, as in the
## original's state arrays. A piece's owner is 0 or 1 for a crashed car (player,
## opponent) and 2 + the sign index for a knocked-over warning sign; its position
## is relative to that owner, in 1/64 world units.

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
## field_443 and field_42B: the owner and the index into sceneshapes3 (0-3 the
## exp0-exp3 shapes of GAME*.P3S, 4-7 the player car's, 8-11 the opponent's).
var owner: Array[int] = []
var shape: Array[int] = []

## g_kevinrandom_seed. The original seeds it with "kevin" and then advances it
## by a timing-dependent amount at start-up (random_wait); here it starts at "kevin".
var _seed := PackedByteArray([107, 101, 118, 105, 110, 0])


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


## get_kevinrandom_seed / init_kevinrandom.
func seed() -> PackedByteArray:
	return _seed.duplicate()


func set_seed(s: PackedByteArray) -> void:
	_seed = s.duplicate()


## get_kevinrandom: a byte.
func random() -> int:
	_seed[4] = (_seed[4] + _seed[5]) & 0xFF
	_seed[3] = (_seed[3] + _seed[4]) & 0xFF
	_seed[2] = (_seed[2] + _seed[3]) & 0xFF
	_seed[1] = (_seed[1] + _seed[2]) & 0xFF
	_seed[0] = (_seed[0] + _seed[1]) & 0xFF
	for i in range(5, -1, -1):
		_seed[i] = (_seed[i] + 1) & 0xFF
		if _seed[i] != 0:
			break
	return _seed[0]


## state_op_unk: throws pieces for `who` in a fan around `angle`, at least
## `base_speed` fast.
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
		roll[i] = _word(random() << 2)
		pitch[i] = _word(random() << 2)
		heading[i] = ((spread * made) / count + start) & 0x3FF
		var v := ((random() * 6) >> 2) + base_speed + 0x180
		speed[i] = _word(v)
		rise[i] = _word(lift * speed[i]) >> 2
		made += 1


## sub_19BA0: moves every piece one tick. A piece is gone once it is below the
## player car's height (the original compares every piece with the player car).
func update(car_y64: int, fps: int) -> void:
	var flying := false
	for i in SLOTS:
		if speed[i] == 0:
			continue
		var step := CarWheels._mul(CarWheels._rot_zxy(0, 0, heading[i]), Vector3(0, 0, speed[i]))
		rise[i] = _word(rise[i] - 0x13)
		offset[i] += Vector3i(int(step.x), rise[i], int(step.z))
		if fps == 10:  # the fall twice in a tick twice as long
			rise[i] = _word(rise[i] - 0x13)
			offset[i].y += rise[i]
		if offset[i].y + car_y64 < 0:
			speed[i] = 0
			continue
		flying = true
		roll[i] = _word(roll[i] + 0x10)
		pitch[i] = _word(pitch[i] + 0x10)
	active = flying


## A signed 16 bit word, as the original's arithmetic keeps it.
static func _word(v: int) -> int:
	v &= 0xFFFF
	return v - 0x10000 if v >= 0x8000 else v
