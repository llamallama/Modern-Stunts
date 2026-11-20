class_name PieceMap
extends RefCounted
## A race's plugin pieces (docs/plugins/track-pieces.md), null without any: the
## asm runs on each stand-in, then the piece's callables change the results.

const SIZE := 30
const TILE := 1024

## Per tile (row * SIZE + col, row 0 southmost): 0 none, else 1 + placed index.
var tiles := PackedInt32Array()
## {spec (TrackRegistry's), tile (the read-only Dictionary its callables get)}.
var placed: Array[Dictionary] = []


## The pieces `registry` has on anchors still holding their stand-in (DOS Stunts
## may have changed the .TRK); null when there is none.
static func create(registry: TrackRegistry, track: Track) -> PieceMap:
	if registry == null or track == null or track.pieces.is_empty():
		return null
	var m := PieceMap.new()
	m.tiles.resize(SIZE * SIZE)
	for p in track.pieces:
		var spec := registry.piece(str(p["plugin"]), str(p["piece"]))
		var col := int(p["col"])
		var row := int(p["row"])
		if spec.is_empty() or track.items[row * SIZE + col] != int(spec["stand_in"]):
			continue
		var span := int(spec["span"])
		if (span & 2 and col >= SIZE - 1) or (span & 1 and row < 1):
			continue
		var center := Vector2i(col * TILE + TILE / 2, row * TILE + TILE / 2)
		if span & 1:
			center.y = row * TILE
		if span & 2:
			center.x = (col + 1) * TILE
		var tile := {"plugin": spec["plugin"], "piece": spec["name"], "stand_in": spec["stand_in"], "col": col, "row": row, "span": span, "center": center}
		tile.make_read_only()
		m.placed.append({"spec": spec, "tile": tile})
		var k := m.placed.size()
		for dc in (2 if span & 2 else 1):
			for dr in (2 if span & 1 else 1):
				m.tiles[(row - dr) * SIZE + col + dc] = k
	return m if not m.placed.is_empty() else null


## The piece on tile (col, row), {} for none.
func at(col: int, row: int) -> Dictionary:
	if col < 0 or col >= SIZE or row < 0 or row >= SIZE:
		return {}
	var k := tiles[row * SIZE + col]
	return placed[k - 1] if k != 0 else {}


## The piece whose anchor is (col, row), {} for none.
func anchored(col: int, row: int) -> Dictionary:
	var p := at(col, row)
	return p if not p.is_empty() and int(p["tile"]["col"]) == col and int(p["tile"]["row"]) == row else {}


## id -> PluginHost.replay_version of each placed piece's plugin, for replays.
func plugin_versions(host: PluginHost) -> Dictionary:
	var out := {}
	for p in placed:
		var id := str(p["spec"]["plugin"])
		var info := host.info_of(id) if host != null else null
		if info != null and not out.has(id):
			out[id] = PluginHost.replay_version(info)
	return out


## TrackMap.probe3: the piece's point callable on its tiles' results.
func point(hit: TrackMap.Hit, pos: Vector3i, prev: Vector3i) -> void:
	var p := at(pos.x >> 10, pos.z >> 10)
	if p.is_empty():
		return
	var fn: Variant = p["spec"].get("point")
	if fn is Callable and (fn as Callable).is_valid():
		(fn as Callable).call(hit, pos, prev, p["tile"])


## TrackMap.objects_near: the solids callable on bto_auxiliary1's objects of
## tile (col, row).
func solids(objects: Array[Vector3i], col: int, row: int) -> void:
	var p := at(col, row)
	if p.is_empty():
		return
	var fn: Variant = p["spec"].get("solids")
	if fn is Callable and (fn as Callable).is_valid():
		(fn as Callable).call(objects, Vector2i(col, row), p["tile"])


## TrackGuide.tail: the path callable on detect_penalty's result for the body at
## (lx, lz) in 1/64 units.
func guide(found: Dictionary, lx: int, lz: int) -> void:
	var p := at(lx >> 16, lz >> 16)
	if p.is_empty():
		return
	var fn: Variant = p["spec"].get("path")
	if fn is Callable and (fn as Callable).is_valid():
		(fn as Callable).call(found, p["tile"])
