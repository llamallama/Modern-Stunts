class_name TrackMap
extends RefCounted
## A track as the original sees it: track_setup and build_track_object in BtoVm.
## Original coordinates (+Z north); row is Z >> 10, `terrain` rows reversed.

const SIZE := Track.SIZE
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

## Collision boxes: half width, height, half length, bounding radius (dseg.asm).
const OBJECT_BOX := Vector4(1, 10, 1, 10)  # unk_3BD6A
const SIGN_BOX := Vector4(5, 40, 5, 10)  # unk_3BD5A
const GATE_BOX := Vector4(6, 121, 6, 9)  # unk_3BD62

var items := PackedByteArray()  # file order: row 0 is the southmost (Z >> 10)
var terrain := PackedByteArray()
## Wall segments from GAME.PRE: [orientation, x, z] per wall index.
var walls: Array[Vector3i] = []
## Planes from GAME.PRE (4 per plane, one per element rotation).
var planes: Array[TrackPlane] = []
var vm := BtoVm.new()
## track_setup's result: 0 for a valid track.
var setup_error := 0
## Warning signs: {pos, rotation (1/1024 turns), type (index past element 212)}
var signs: Array[Dictionary] = []
## Sign index per tile (row * SIZE + col), 0xFF for none (trackdata19).
var sign_tiles := PackedByteArray()
## track_setup's path pieces in path order, read-only; empty for a rejected
## track. col, row (from the south), element, next, fork, tiles, centre.
var path: Array[Dictionary] = []
## Set when a plugin joined the track_point hook: it may change each probe's
## result after build_track_object.
var plugins: SimPlugins
## Plugin pieces, null without; their point callables change the stand-in's
## probe results.
var pieces: PieceMap
var _guide := {}  # guide_points per path piece, made on the first ask


## One of the 536 planes of GAME.PRE's `plan` chunk.
class TrackPlane:
	extends RefCounted
	var yz := 0  # tilt angles in 1/1024 turns
	var xy := 0
	var origin := Vector3i.ZERO
	var normal := Vector3i.ZERO  # 8192 = unit length
	var matrix := PackedInt32Array()  # the original's 9 words, plane axes to world axes (Mat14)


## A probe's results. CarWheels refills its own three at every probe.
class Hit:
	extends RefCounted
	var surface: int
	var wall: int
	var wall_height: int
	var wall_start: Vector2
	var wall_orientation: int
	## (wall_min, wall_height): heights above the plane where walls act.
	var wall_min: int
	## Final plane index (4 per plane, one per rotation) and ground level shift.
	var plane: int
	var terrain_height: int
	## Center of the element the plane origin is relative to (original coordinates).
	var center: Vector2
	## byte_4392C: false on the upper part of a ramp or on an elevated deck.
	var low_flag: bool

	func _init() -> void:
		reset()

	## Grass, no wall, plane 0: what a new Hit holds.
	func reset() -> void:
		surface = GRASS
		wall = NO_WALL
		wall_height = DEFAULT_WALL_HEIGHT
		wall_start = Vector2.ZERO
		wall_orientation = 0
		wall_min = -1000
		plane = 0
		terrain_height = 0
		center = Vector2.ZERO
		low_flag = true

	## Fills the fields from BtoVm.PROBE_RESULTS' values. A wall index past
	## `wall_count` means no wall.
	func read_probe(r: PackedInt32Array, wall_count: int) -> void:
		surface = r[0]
		plane = r[1] & 0xFFFF
		wall = r[2] if r[2] >= 0 and r[2] < wall_count else NO_WALL
		wall_height = r[3]
		wall_min = r[4]
		terrain_height = r[5]
		center = Vector2(r[6], r[7])
		low_flag = r[8] != 0
		wall_orientation = r[9] & 0x3FF
		wall_start = Vector2(r[10], r[11])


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
		for k in 9:
			p.matrix.append(plane_chunk.decode_s16(o + 16 + k * 2))
		m.planes.append(p)
	while m.planes.size() < 536:  # a short chunk: the missing planes stay flat
		var flat := TrackPlane.new()
		flat.matrix.resize(9)
		m.planes.append(flat)
	m.vm.planes = m.planes
	m.vm.load_planes(plane_chunk)
	m.vm.load_track(m.items, m.terrain, m.walls)
	m.vm.attach_native()  # the track routines in C++ when available
	m._run_track_setup()
	# game_inputmode 0 raises the start line's east half (planes 0x83/0x84);
	# RaceState.set_input_mode sets 0 before the start.
	m.vm.set_byte("state.game_inputmode", 1)
	return m


func _run_track_setup() -> void:
	setup_error = vm.track_setup()
	for i in vm.get_byte("byte_45635"):
		signs.append({
			"pos": Vector3i(vm.far_s16("td10_track_check_rel", i * 6), vm.far_s16("td10_track_check_rel", i * 6 + 2), vm.far_s16("td10_track_check_rel", i * 6 + 4)),
			"rotation": vm.far_s16("td08_direction_related", i * 2),
			"type": vm.far_byte("trackdata23", i),
		})
	sign_tiles.resize(SIZE * SIZE)
	for i in SIZE * SIZE:
		sign_tiles[i] = vm.far_byte("trackdata19", i)
	_read_path()


## Each piece's anchor tile (fillers resolved), links (-1 for none), the tiles
## it covers (Rect2i) and its centre in original units.
func _read_path() -> void:
	if setup_error != 0:
		return
	for i in vm.get_var("track_pieces_counter"):
		var col := vm.far_byte("td21_col_from_path", i)
		var row := 29 - vm.far_byte("td22_row_from_path", i)
		var element := vm.far_byte("td17_trk_elem_ordered", i)
		var span: int = TrackObjects.TABLE[element][4] if element < TrackObjects.TABLE.size() else 0
		var piece := {
			"col": col, "row": row, "element": element,
			"next": vm.path_link("td01_track_file_cpy", i),
			"fork": vm.path_link("td02_penalty_related", i),
			"tiles": Rect2i(col, row - 1 if span & 1 else row, 2 if span & 2 else 1, 2 if span & 1 else 1),
			"centre": element_at(col, row)[1],
		}
		piece.make_read_only()
		path.append(piece)
	path.make_read_only()


## The computer driver's line through path piece `piece` (sub_18D60's guide
## points) in probe3's units; y is -1 where the line gives no height.
func guide_points(piece: int) -> Array[Vector3i]:
	if piece < 0 or piece >= path.size():
		return []
	if not _guide.has(piece):
		_guide[piece] = vm.guide_points(piece)
	return (_guide[piece] as Array[Vector3i]).duplicate()


## plane_origin_op for the probe's plane (or `plane`) at (x, y, z).
func height_above(hit: Hit, x: int, y: int, z: int, plane := -1) -> int:
	var idx := hit.plane if plane < 0 else plane
	return plane_origin_op(planes[idx], idx, hit.terrain_height, int(hit.center.x), int(hit.center.y), x, y, z)


## plane_origin_op (seg001.asm): height above plane `p` along its normal, origin
## relative to element centre (`cx`, `cz`); planes 0-3 compare heights.
static func plane_origin_op(p: TrackPlane, idx: int, terrain_height: int, cx: int, cz: int, x: int, y: int, z: int) -> int:
	var origin := p.origin
	var oy := origin.y + terrain_height
	if idx < 4:
		return y - oy
	var normal := p.normal
	var dx := x - (origin.x + cx)
	var dz := z - (origin.z + cz)
	var sum := normal.x * dx + normal.z * dz + normal.y * (y - oy)
	return int(sum / 0x2000)  # truncates toward zero like the original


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


## Same in 3D, in a new Hit.
func probe3(pos: Vector3i, prev: Vector3i, hooks := true) -> Hit:
	var hit := Hit.new()
	probe_into(hit, pos, prev, hooks)
	return hit


## Fills `hit` with the probe's results. `hooks` false skips the pieces' point
## callables and track_point (SimPlugins.surface_at) for the stand-in's results.
func probe_into(hit: Hit, pos: Vector3i, prev: Vector3i, hooks := true) -> void:
	hit.read_probe(vm.probe_track_object(pos, prev), walls.size())
	if pieces != null and hooks:
		pieces.point(hit, pos, prev)
	if plugins != null and hooks:
		plugins.track_point(hit, pos, prev)


## [element id (0 if none), Vector2 centre]: fillers resolve to their anchor,
## multi-tile elements centre on the shared corner (span_centre).
func element_at(col: int, row: int) -> Array:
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
		return [0, Vector2(span_centre(col, row, 0))]
	var span: int = TrackObjects.TABLE[id][4]
	return [id, Vector2(span_centre(acol, arow, span))]


## The centre of an element anchored at (col, row): span bit 1 moves it to the
## tile's south edge, bit 2 to its east edge.
static func span_centre(col: int, row: int, span: int) -> Vector2i:
	var centre := Vector2i(col * TILE + TILE / 2, row * TILE + TILE / 2)
	if span & 1:
		centre.y = row * TILE
	if span & 2:
		centre.x = (col + 1) * TILE
	return centre


## hillHeightConsts[hillFlag]: the start's ground height.
func start_height() -> int:
	return PLATEAU_HEIGHT if vm.get_byte("hillFlag") != 0 else 0


## Start/finish elements and the heading of the road through them.
const START_ELEMENTS := {
	0x01: 0, 0x86: 0, 0x87: 512, 0x88: 256, 0x89: 768,
	0x93: 0, 0x94: 512, 0x95: 256, 0x96: 768,
	0xB3: 512, 0xB4: 256, 0xB5: 768,
}


## Where a car waits at the line: [position, heading], 210 behind the last start
## tile's centre and 36 to the left. `item_of` is a (col, row) -> item lookup.
static func start_pose(item_of: Callable) -> Array:
	var col := 15
	var row := 15
	var angle := 512
	for r in Track.SIZE:
		for c in Track.SIZE:
			var id: int = item_of.call(c, r)
			if START_ELEMENTS.has(id):
				col = c
				row = r
				angle = START_ELEMENTS[id]
	var heading := angle * TAU / 1024.0
	var fwd := Vector3(sin(heading), 0.0, cos(heading))
	var left := Vector3(cos(heading), 0.0, -sin(heading))
	var center := Vector3((col + 0.5) * 1024.0, 0.0, (row + 0.5) * 1024.0 - CarSim.Z_OFFSET)
	return [center - fwd * 210.0 + left * 36.0, heading]


## The start line's tile as (col, tile_south).
func gate_tile() -> Vector2i:
	return Vector2i(vm.get_byte("startcol2"), vm.get_byte("startrow2"))


## The start tile's centre in world units (trackcenterpos2[startcol2],
## trackcenterpos[startrow2]).
func gate_centre() -> Vector2i:
	var tile := gate_tile()
	return Vector2i((tile.x << 10) + 0x200, ((Track.SIZE - 1 - tile.y) << 10) + 0x200)


## `p` mirrored across the start tile's centre line along track_angle.
func mirror_at_start(p: Vector3i) -> Vector3i:
	var centre := gate_centre()
	if vm.get_var("track_angle") & 0x100 == 0:
		p.x = (centre.x << 1) - p.x
	else:
		p.z = (centre.y << 1) - p.z
	return p


## The two posts either side of the start line (update_player_state).
func gate_posts() -> Array[Vector3i]:
	var centre := gate_centre()
	var angle := vm.get_var("track_angle")
	var y := start_height()
	var posts: Array[Vector3i] = []
	for side in [0x100, 0x300]:
		posts.append(Vector3i(
			centre.x + BtoVm.multiply_and_scale(BtoVm.sin_fast(angle + side), 0x7E),
			y,
			centre.y + BtoVm.multiply_and_scale(BtoVm.cos_fast(angle + side), 0x7E)))
	return posts


## bto_auxiliary1's solid objects on a tile, then a plugin piece's solids
## callable.
func objects_near(col: int, tile_south: int) -> Array[Vector3i]:
	var out := vm.auxiliary_objects(col, tile_south)
	if pieces != null:
		pieces.solids(out, col, (SIZE - 1) - tile_south)
	return out
