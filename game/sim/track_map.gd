class_name TrackMap
extends RefCounted
## Collision view of a track: per-point surface type, the plane the point
## stands over (hills, ramps, elevated roads) and the wall that blocks a
## movement. A port of restunts' build_track_object (seg004.asm) for terrain,
## flat roads, highways, ramps and elevated pieces; banks, loops, pipes, corks
## and the highway entrance are not handled yet and count as open ground.
##
## Coordinates here are the original's: +X east, +Z south, the north-west
## corner of the map at (0, 0), 1024 units per tile. Both grids are indexed by
## memory row (0 = north): items as stored in the file, terrain reversed.

const SIZE := 30
const TILE := 1024

# Surface types (the original's numbering).
const ROAD := 1
const DIRT := 2
const ICE := 3
const GRASS := 4
const WATER := 5

const NO_WALL := -1
const DEFAULT_WALL_HEIGHT := -12
const PLATEAU_HEIGHT := 450
## Wheels higher than this above the terrain are on the elevated level (0x186).
const ELEVATED_Y := 0x186
const RAISED_WALL_HEIGHT := 0x2A

## Half width, height, half length and bounding radius of the box around each
## object (unk_3BD6A).
const OBJECT_BOX := Vector4(1, 10, 1, 10)
## Object offsets from the element centre per physical model (dseg.asm unk_3E640...).
const OBJECT_OFFSETS := {
	11: [Vector3(0, 0, 0)],
	18: [Vector3(-120, 0, -281), Vector3(-120, 0, -231), Vector3(-120, 0, 281), Vector3(-120, 0, 231),
		Vector3(120, 0, -281), Vector3(120, 0, -231), Vector3(120, 0, 281), Vector3(120, 0, 231)],
	32: [Vector3(-392, 0, 0), Vector3(-632, 0, 0)],
	33: [Vector3(392, 0, 0), Vector3(632, 0, 0)],
	34: [Vector3(23, 0, -255), Vector3(97, 0, -255), Vector3(-97, 0, 255), Vector3(-23, 0, 255)],
	35: [Vector3(-60, 0, -512), Vector3(60, 0, 512)],
	71: [Vector3(0, 0, 0)], 72: [Vector3(0, 0, 0)], 73: [Vector3(0, 0, 0)], 74: [Vector3(0, 0, 0)],
}

var items := PackedByteArray()  # memory order, row 0 = north
var terrain := PackedByteArray()
## Wall segments from GAME.PRE: [orientation, x, z] per wall index.
var walls: Array[Vector3i] = []
## Planes from GAME.PRE (4 per plane, one per element rotation).
var planes: Array[TrackPlane] = []
var vm := BtoVm.new()


## One of the 536 planes of GAME.PRE's `plan` chunk.
class TrackPlane:
	extends RefCounted
	var yz := 0  # tilt angles in 1/1024 turns
	var xy := 0
	var origin := Vector3i.ZERO
	var normal := Vector3i.ZERO  # 8192 = unit length
	var rotation := Basis.IDENTITY  # maps plane axes to world axes


class Hit:
	extends RefCounted
	var surface := GRASS
	var wall := NO_WALL
	var wall_height := DEFAULT_WALL_HEIGHT
	var wall_start := Vector2.ZERO
	var wall_orientation := 0
	## Walls only act while the height above the plane is in (wall_min, wall_height).
	var wall_min := -1000
	## Final plane index (4 per plane: one per element rotation) and ground level shift.
	var plane := 0
	var terrain_height := 0
	## Center of the element the plane origin is relative to (original coordinates).
	var center := Vector2.ZERO
	## byte_4392C: false on the upper part of a ramp or on an elevated deck.
	var low_flag := true
	var wall_orient_mod := 0


static func create(track: Track, wall_chunk: PackedByteArray, plane_chunk := PackedByteArray()) -> TrackMap:
	var m := TrackMap.new()
	m.items = track.items
	m.terrain = PackedByteArray()
	m.terrain.resize(SIZE * SIZE)
	for row in SIZE:
		for col in SIZE:
			m.terrain[row * SIZE + col] = track.terrain[(SIZE - 1 - row) * SIZE + col]
	for i in wall_chunk.size() / 6:
		m.walls.append(Vector3i(wall_chunk.decode_s16(i * 6), wall_chunk.decode_s16(i * 6 + 2), wall_chunk.decode_s16(i * 6 + 4)))
	for i in plane_chunk.size() / 34:
		var o := i * 34
		var p := TrackPlane.new()
		p.yz = plane_chunk.decode_s16(o)
		p.xy = plane_chunk.decode_s16(o + 2)
		p.origin = Vector3i(plane_chunk.decode_s16(o + 4), plane_chunk.decode_s16(o + 6), plane_chunk.decode_s16(o + 8))
		p.normal = Vector3i(plane_chunk.decode_s16(o + 10), plane_chunk.decode_s16(o + 12), plane_chunk.decode_s16(o + 14))
		var c := PackedFloat32Array()
		for k in 9:
			c.append(plane_chunk.decode_s16(o + 16 + k * 2) / 16384.0)
		# stored column by column
		p.rotation = Basis(Vector3(c[0], c[1], c[2]), Vector3(c[3], c[4], c[5]), Vector3(c[6], c[7], c[8]))
		m.planes.append(p)
	m.vm.load_track(m.items, m.terrain, m.walls)
	return m


## restunts plane_origin_op: height above the plane the probe found, measured
## along the plane normal (negative below it), integer arithmetic like the
## original. Level planes (0-3) just compare heights.
func height_above(hit: Hit, x: int, y: int, z: int, plane := -1) -> int:
	var idx := hit.plane if plane < 0 else plane
	var p := planes[idx]
	var oy := p.origin.y + hit.terrain_height
	if idx < 4:
		return y - oy
	var dx := x - (p.origin.x + int(hit.center.x))
	var dz := z - (p.origin.z + int(hit.center.y))
	var sum := p.normal.x * dx + p.normal.z * dz + p.normal.y * (y - oy)
	return int(sum / 0x2000)  # truncates toward zero like the original's long division


## World height of the plane under (x, z): where height_above would be zero.
func ground_height(hit: Hit, x: float, z: float) -> float:
	var p := planes[hit.plane]
	var oy := float(p.origin.y + hit.terrain_height)
	if hit.plane < 4 or p.normal.y == 0:
		return oy
	return oy - (p.normal.x * (x - (p.origin.x + hit.center.x)) + p.normal.z * (z - (p.origin.z + hit.center.y))) / p.normal.y


func item_at(col: int, row: int) -> int:
	return items[row * SIZE + col]


func terrain_at(col: int, row: int) -> int:
	return terrain[row * SIZE + col]


## Runs the original build_track_object for a wheel at `pos` (original
## coordinates) and height `y` that came from `prev`.
func probe(pos: Vector2, prev: Vector2, y := 0.0) -> Hit:
	var iy := floori(y)
	return probe3(Vector3i(floori(pos.x), iy, floori(pos.y)), Vector3i(floori(prev.x), iy, floori(prev.y)))


## Same with full 3D positions in world units (x east, y up, z south).
func probe3(pos: Vector3i, prev: Vector3i) -> Hit:
	vm.build_track_object(pos, prev)
	var hit := Hit.new()
	hit.surface = vm.get_byte("current_surf_type")
	hit.plane = vm.get_var("planindex") & 0xFFFF
	var wall := vm.get_var("wallindex")
	hit.wall = wall if wall >= 0 and wall < walls.size() else NO_WALL
	hit.wall_height = vm.get_var("wallHeight")
	hit.wall_min = vm.get_var("elRdWallRelated")
	hit.terrain_height = vm.get_var("terrainHeight")
	hit.center = Vector2(vm.get_var("elem_xCenter"), vm.get_var("elem_zCenter"))
	hit.low_flag = vm.get_byte("byte_4392C") != 0
	hit.wall_orientation = vm.get_var("wallOrientation") & 0x3FF
	hit.wall_start = Vector2(vm.get_var("wallStartX"), vm.get_var("wallStartZ"))
	return hit


## The element id on a tile (0 if none) and the centre its coordinates are
## relative to: fillers resolve to their anchor, multi-tile elements centre on
## the shared corner.
func _element_at(col: int, row: int) -> Array:
	var id := item_at(col, row)
	var acol := col
	var arow := row
	match id:
		0xFD:
			acol -= 1
			arow += 1
		0xFE:
			arow += 1
		0xFF:
			acol -= 1
	if id >= 0xFD:
		id = item_at(acol, arow) if acol >= 0 and arow < SIZE else 0
	if id == 0 or id >= TrackObjects.TABLE.size():
		return [0, Vector2((col + 0.5) * TILE, (row + 0.5) * TILE)]
	var span: int = TrackObjects.TABLE[id][4]
	var center := Vector2((acol + 0.5) * TILE, (arow + 0.5) * TILE)
	if span & 1:
		center.y = arow * TILE
	if span & 2:
		center.x = (acol + 1) * TILE
	return [id, center]


## Start/finish elements and the heading of the road through them.
const START_ELEMENTS := {
	0x01: 0, 0x86: 0, 0x87: 512, 0x88: 256, 0x89: 768,
	0x93: 0, 0x94: 512, 0x95: 256, 0x96: 768,
	0xB3: 512, 0xB4: 256, 0xB5: 768,
}
## Height, half width and bounding radius of the start gate posts (unk_3BD62).
const GATE_BOX := Vector4(6, 121, 6, 9)


## The start line's tile (column, memory row) and its heading, or null.
func start_line() -> Variant:
	for row in SIZE:
		for col in SIZE:
			var id := item_at(col, row)
			if START_ELEMENTS.has(id):
				return [Vector2i(col, row), START_ELEMENTS[id]]
	return null


## The two posts either side of the start line: world positions (x, base height, z).
func gate_posts() -> Array[Vector3]:
	var posts: Array[Vector3] = []
	var line: Variant = start_line()
	if line == null:
		return posts
	var tile: Vector2i = line[0]
	var angle: int = line[1]
	var base := float(PLATEAU_HEIGHT) if terrain_at(tile.x, tile.y) == 6 else 0.0
	var cx := (tile.x + 0.5) * TILE
	var cz := (tile.y + 0.5) * TILE
	for side in [0x100, 0x300]:
		var a: float = (angle + side) * TAU / 1024.0
		posts.append(Vector3(cx + sin(a) * 0x7E, base, cz + cos(a) * 0x7E))
	return posts


## Thin solid objects on the tile at `pos` (restunts bto_auxiliary1): elevated
## road pillars, highway median posts, slalom poles, trees. Returns world
## positions (x, base height, z) of boxes OBJECT_BOX in size.
func objects_near(pos: Vector2) -> Array[Vector3]:
	var result: Array[Vector3] = []
	var col := floori(pos.x / TILE)
	var row := floori(pos.y / TILE)
	if col < 0 or col >= SIZE or row < 0 or row >= SIZE:
		return result
	var found := _element_at(col, row)
	var id: int = found[0]
	if id == 0:
		return result
	var obj: Array = TrackObjects.TABLE[id]
	var offsets: Array = OBJECT_OFFSETS.get(int(obj[5]), [])
	var base := float(PLATEAU_HEIGHT) if terrain_at(col, row) == 6 else 0.0
	var center: Vector2 = found[1]
	for o in offsets:
		var p := Vector2(o.x, o.z)
		match int(obj[1]):
			0x100:
				p = Vector2(o.z, -o.x)
			0x200:
				p = Vector2(-o.x, -o.z)
			0x300:
				p = Vector2(-o.z, o.x)
		result.append(Vector3(center.x + p.x, base + o.y, center.y + p.y))
	return result
