extends StuntsPlugin
## Respawn plugin (sim): each car keeps, per path piece, the guide point it
## last passed on its road. A respawn stands it on that point: the button the
## last piece (driven cars), a crash BACK_PIECES back after RESPAWN_SECONDS.
## Another car on a point skips it.

const ACTION := "respawner.use"
const P2_ACTION := "respawner.p2_use"
const RESPAWN_SECONDS := 3
## Pieces back from the last one reached that a crashed car respawns.
const BACK_PIECES := 3
## Pieces kept per car.
const TRAIL := 16
## Pieces no respawn stands on, so it goes before them: loops and corkscrews.
const TWISTS := ["loop", "vcor", "lco0", "rco0"]
## Pieces that need speed: a respawn on or before one goes RUN_UP tiles back.
const STUNTS := ["loop", "vcor", "lco0", "rco0", "ramp", "sram", "brid"]
## Tiles of run-up; the slowest car (LM02) reaches 70 mph in 2.3 tiles.
const RUN_UP := 3
## Pieces whose line runs up the wall: a respawn stands on the bottom instead.
const PIPES := ["pipe", "spip", "hpip"]
## World units the other car must be away from a respawn point.
const CLEAR := 300
## Seconds a respawn press waits for its point to clear before it lapses.
const PRESS_WAIT := 1

var _bits := [-1, -1]


func _plugin_loaded() -> void:
	var added: bool = game.input.add_action(ACTION, {"label": "Respawn", "keys": ["Tab"], "pad": ["face_top"]})
	added = game.input.add_action(P2_ACTION, {"label": "Player 2: respawn", "keys": ["H"], "pad": ["face_top"], "mirrors": ACTION}) and added
	if not added:
		fail("a respawn action name is taken or the plugin bits are used up")
		return
	_bits = [game.input.plugin_bit(ACTION), game.input.plugin_bit(P2_ACTION)]


## Each start: the cars wait after a crash to respawn.
func _sim_reset(race: Race) -> void:
	for car in race.cars:
		car.respawns = true
		var own := car.data_of(info.id)
		var start := car.respawn_point()
		own["trail"] = [{"piece": maxi(_piece(race, car), 0), "start": start}]
		own["floor"] = 0
		own["held"] = false
		own["press"] = -1
		own["down"] = 0


## The respawn action (on its press) for a driven car, then the crash respawn.
func _sim_before_player(race: Race) -> void:
	for car in race.cars:
		var own := car.data_of(info.id)
		var bit: int = _bits[1 if car.is_opponent else 0] if car.human or not car.is_opponent else -1
		var held := bit >= 0 and (race.state.plugin_bits >> bit) & 1 != 0
		if own["press"] >= 0:
			own["press"] += 1  # ticks, so a buffer shift's game_frame jump is harmless
		if held and not own["held"] and car.crash_state != 3:
			own["press"] = 0
		own["held"] = held
		if own["press"] >= 0:
			if _respawn(race, car, 0, false):
				own["press"] = -1
				continue
			if own["press"] >= PRESS_WAIT * race.state.fps:
				own["press"] = -1
		own["down"] = own["down"] + 1 if race.waits_respawn(car) else 0
		var waited: int = own["down"]
		if race.waits_respawn(car) and waited >= RESPAWN_SECONDS * race.state.fps:
			_respawn(race, car, BACK_PIECES, true)


## Keeps, per path piece but TWISTS, where each car last drove on it: upright,
## every wheel on road, dirt or ice; the guide point it passed, its height.
func _sim_tick_end(race: Race) -> void:
	for car in race.cars:
		var piece := _piece(race, car)
		if piece < 0 or car.crash_state != 0 or not car.on_ground or not _upright(car) or not _on_road(car):
			continue
		if TrackObjects.TABLE[race.map.path[piece].element][0] in TWISTS:
			continue
		var tile := Vector2i(floori(car.position.x) >> 10, floori(car.position.z + CarSim.Z_OFFSET) >> 10)
		var passed := _passed(race, car, piece)
		if passed.is_empty() or not (race.map.path[piece]["tiles"] as Rect2i).has_point(tile):
			continue
		var own := car.data_of(info.id)
		var trail: Array = own["trail"]
		var last: Dictionary = trail[trail.size() - 1]
		if last.has("start") or last["piece"] != piece:
			trail.append({})
			if trail.size() > TRAIL:
				trail.pop_front()
				own["floor"] = maxi(int(own["floor"]) - 1, 0)
		var y := car.position.y
		if TrackObjects.TABLE[race.map.path[passed[0]].element][0] in PIPES and trail.size() >= 2:
			y = _height(trail[trail.size() - 2])  # a pipe's bottom is level with its way in
		trail[trail.size() - 1] = {"piece": piece, "line": passed[0], "index": passed[1],
			"y": y, "path": car.respawn_point()["path"]}


## The height a trail entry stands the car at.
static func _height(entry: Dictionary) -> float:
	return (entry["start"]["position"] as Vector3).y if entry.has("start") else float(entry["y"])


## The guide point the car has passed on its way to the one it steers for, as
## [line piece, index]; [] unless the car is strictly between the two.
static func _passed(race: Race, car: CarSim, piece: int) -> Array:
	var target := car.guide_target()
	if target.is_empty():
		return []
	var line: int = target["piece"]
	var index: int = target["step"] - 1
	if index < 0:
		if line == piece:
			return []
		line = piece
		index = race.map.guide_points(piece).size() - 1
	var from := race.map.guide_points(line)[index]
	var to: Vector3i = target["point"]
	var d := Vector2(to.x - from.x, to.z - from.z)
	var at := Vector2(car.position.x, car.position.z + CarSim.Z_OFFSET)
	if d.dot(at - Vector2(from.x, from.z)) <= 0.0 or d.dot(Vector2(to.x, to.z) - at) <= 0.0:
		return []
	return [line, index]


## Puts the car `back` pieces back from the end of its trail, a run-up more
## before a stunt, or at the first older one that no car stands on. A crash
## never goes behind the last respawn's piece. The trail then ends there, so
## respawns never add up.
func _respawn(race: Race, car: CarSim, back: int, crash: bool) -> bool:
	var own := car.data_of(info.id)
	var trail: Array = own["trail"]
	var start := maxi(trail.size() - 1 - back, int(own["floor"]) if crash else 0)
	start = _run_up(race, trail, mini(start, trail.size() - 1))
	for i in range(mini(start, trail.size() - 1), -1, -1):
		var point := point_of(race, trail[i])
		if _blocked(race, car, point["position"]):
			continue
		if not race.respawn(car, point):
			return false
		trail.resize(i + 1)
		own["floor"] = i
		return true
	return false


## Entry `at`, or when it is a stunt or leads into one, the entry RUN_UP tiles
## of trail before it (the oldest if the trail is shorter).
static func _run_up(race: Race, trail: Array, at: int) -> int:
	var piece: int = trail[at]["piece"]
	var path := race.map.path
	if not (_stunt(path[piece]) or (path[piece]["next"] >= 0 and _stunt(path[path[piece]["next"]]))):
		return at
	var run := 0
	while at > 0 and run < RUN_UP:
		var tiles: Rect2i = path[trail[at]["piece"]]["tiles"]
		run += maxi(tiles.size.x, tiles.size.y)
		at -= 1
	return at


static func _stunt(piece: Dictionary) -> bool:
	return TrackObjects.TABLE[piece.element][0] in STUNTS


## A trail entry's respawn point: the race's start for the first, else the
## guide point the car last passed, facing along the line.
static func point_of(race: Race, entry: Dictionary) -> Dictionary:
	if entry.has("start"):
		return entry["start"]
	var line := race.map.guide_points(entry["line"])
	var i: int = entry["index"]
	var from := line[mini(i, line.size() - 2)]
	var to := line[mini(i + 1, line.size() - 1)]
	var at := line[i]
	if TrackObjects.TABLE[race.map.path[entry["line"]].element][0] in PIPES:
		at = _pipe_bottom(at, to - from)
	return {"position": Vector3(at.x, entry["y"], at.z - CarSim.Z_OFFSET),
		"heading": -BtoVm.polar_angle(from.x - to.x, to.z - from.z) & 0x3FF, "path": entry["path"]}


## `at` moved sideways onto the middle of its tile, the bottom of a pipe that
## runs along `along`.
static func _pipe_bottom(at: Vector3i, along: Vector3i) -> Vector3i:
	if absi(along.x) >= absi(along.z):
		return Vector3i(at.x, at.y, (at.z & ~0x3FF) + 512)
	return Vector3i((at.x & ~0x3FF) + 512, at.y, at.z)


## Another car, crashed or not, stands within CLEAR of `at`.
static func _blocked(race: Race, car: CarSim, at: Vector3) -> bool:
	for other: CarSim in race.cars:
		if other != car and Vector2(other.position.x - at.x, other.position.z - at.z).length() < CLEAR:
			return true
	return false


## The car's path piece; for the computer driver, the one holding the car
## among its guide point's piece and the pieces leading to it.
static func _piece(race: Race, car: CarSim) -> int:
	var piece := car.path_piece()
	var target := car.guide_target()
	if piece >= 0 or target.is_empty():
		return piece
	var aim: int = target["piece"]
	var tile := Vector2i(floori(car.position.x) >> 10, floori(car.position.z + CarSim.Z_OFFSET) >> 10)
	var path := race.map.path
	if (path[aim]["tiles"] as Rect2i).has_point(tile):
		return aim
	for i in path.size():
		if (path[i]["next"] == aim or path[i]["fork"] == aim) and (path[i]["tiles"] as Rect2i).has_point(tile):
			return i
	return TrackGuide.NONE


## Every wheel on road, dirt or ice: a road tile's grass is not its road.
static func _on_road(car: CarSim) -> bool:
	for surface in car.surface_whl:
		if surface < TrackMap.ROAD or surface > TrackMap.ICE:
			return false
	return true


## The body's up points up: banked roads and a tunnel's walls are upright, a
## tunnel's ceiling and a loop's top are not.
static func _upright(car: CarSim) -> bool:
	return cos(car.pitch) * cos(car.roll) > 0.0
