extends StuntsPlugin
## Respawn plugin (sim): each driven car keeps a trail of the path pieces it
## reaches. A respawn puts it on the centre of the road where it entered one,
## facing along the path: the button the last one, a crash BACK_PIECES back
## after RESPAWN_SECONDS (option crashes). Another car on a point skips it.

const ACTION := "respawner.use"
const P2_ACTION := "respawner.p2_use"
const RESPAWN_SECONDS := 3
## Pieces back from the last one reached that a crashed car respawns.
const BACK_PIECES := 3
## Pieces kept per car.
const TRAIL := 16
## World units the other car must be away from a respawn point.
const CLEAR := 300
## Seconds a respawn press waits for its point to clear before it lapses.
const PRESS_WAIT := 1
## Tiles past the entry edge the car stands, and units above the road.
const INSET := 0.3
const LIFT := 2
## Tiles to the side tried in turn when the edge's middle is not road (a
## highway's median, a big corner's two-tile edge); positive is to the right.
const SIDES := [0.0, 0.2, -0.2, 0.3, -0.3, 0.1, -0.1, 0.4, -0.4, 0.5, -0.5]

var _bits := [-1, -1]


func _plugin_loaded() -> void:
	game.input.add_action(ACTION, {"label": "Respawn", "keys": ["Tab"], "pad": ["face_top"]})
	game.input.add_action(P2_ACTION, {"label": "Player 2: respawn", "keys": ["H"], "pad": ["face_top"], "mirrors": ACTION})
	_bits = [game.input.plugin_bit(ACTION), game.input.plugin_bit(P2_ACTION)]


## Each start: the driven cars wait after a crash as option crashes says (two
## players by default, so a one-player race and its replays stay the original's).
func _sim_reset(race: Race) -> void:
	var mode := str(get_option("crashes"))
	var two := race.opponent != null and race.opponent.human
	for car in _cars(race):
		car.respawns = mode == "Always" or (mode == "Two players" and two)
		var own := car.data_of(info.id)
		var start := car.respawn_point()
		own["trail"] = [{"piece": car.path_piece(), "path": start["path"], "y": car.position.y, "start": start}]
		own["floor"] = 0
		own["piece"] = car.path_piece()
		own["held"] = false
		own["press"] = -1


## The respawn action (on its press), then the crash respawn.
func _sim_before_player(race: Race) -> void:
	for car in _cars(race):
		var own := car.data_of(info.id)
		var bit: int = _bits[1 if car.is_opponent else 0]
		var held := bit >= 0 and (race.state.plugin_bits >> bit) & 1 != 0
		var now := race.state.game_frame
		if held and not own["held"] and car.crash_state != 3:
			own["press"] = now
		own["held"] = held
		if own["press"] >= 0:
			if _respawn(race, car, 0, false):
				own["press"] = -1
				continue
			if now - int(own["press"]) >= PRESS_WAIT * race.state.fps:
				own["press"] = -1
		var waited := now - car.crash_frame
		if race.waits_respawn(car) and waited >= RESPAWN_SECONDS * race.state.fps:
			_respawn(race, car, BACK_PIECES, true)


## Adds each new path piece a car reaches to its trail, with the guide's place
## and the car's height there (to pick the right deck at a bridge).
func _sim_tick_end(race: Race) -> void:
	for car in _cars(race):
		var own := car.data_of(info.id)
		var piece := car.path_piece()
		if piece < 0 or piece == own["piece"] or car.crash_state != 0:
			continue
		var trail: Array = own["trail"]
		trail.append({"piece": piece, "path": car.respawn_point()["path"], "y": car.position.y})
		if trail.size() > TRAIL:
			trail.pop_front()
			own["floor"] = maxi(int(own["floor"]) - 1, 0)
		own["piece"] = piece


## Puts the car `back` pieces back from the end of its trail, or at the first
## older one that no car stands on. A crash never goes behind the last
## respawn's piece. The trail then ends there, so respawns never add up.
func _respawn(race: Race, car: CarSim, back: int, crash: bool) -> bool:
	var own := car.data_of(info.id)
	var trail: Array = own["trail"]
	var start := maxi(trail.size() - 1 - back, int(own["floor"]) if crash else 0)
	for i in range(mini(start, trail.size() - 1), -1, -1):
		var point := point_of(race, trail[i])
		if _blocked(race, car, point["position"]):
			continue
		if not race.respawn(car, point):
			return false
		trail.resize(i + 1)
		own["floor"] = i
		own["piece"] = car.path_piece()
		return true
	return false


## A trail entry's respawn point: the race's start for the first, else on
## the road nearest the middle of the edge where the path enters the piece.
static func point_of(race: Race, entry: Dictionary) -> Dictionary:
	if entry.has("start"):
		return entry["start"]
	var path := race.map.path
	var piece: int = entry["piece"]
	var to: Rect2i = path[piece]["tiles"]
	var from := _before(path, piece)
	var gate := _gate(path[from]["tiles"], to) if from >= 0 else []
	if gate.is_empty():
		var next: int = path[piece]["next"]
		gate = [Rect2(to).get_center(), _axis(Rect2(path[maxi(next, 0)]["tiles"]).get_center() - Rect2(to).get_center())]
	var heading: int = gate[1]
	var inside: Vector2 = gate[0] + _step(heading) * INSET
	var right := _step((heading + 256) & 0x3FF)
	var x := int(inside.x * 1024.0)
	var z := int(inside.y * 1024.0)
	var ground := -1
	# The deck at the car's height first, then one higher (a ramp's top).
	for lift: int in [64, 600]:
		for side: float in SIDES:
			var at := inside + right * side
			var probe := Vector3i(int(at.x * 1024.0), int(entry["y"]) + lift, int(at.y * 1024.0))
			var under := SimPlugins.surface_at(race, probe)
			if ground < 0:
				ground = under["height"]
			if under["surface"] >= TrackMap.ROAD and under["surface"] <= TrackMap.ICE:
				return {"position": Vector3(probe.x, int(under["height"]) + LIFT, probe.z - CarSim.Z_OFFSET),
					"heading": heading, "path": entry["path"]}
	return {"position": Vector3(x, ground + LIFT, z - CarSim.Z_OFFSET), "heading": heading, "path": entry["path"]}


## The piece the path comes from into `piece`; -1 for none.
static func _before(path: Array, piece: int) -> int:
	if piece > 0 and (path[piece - 1]["next"] == piece or path[piece - 1]["fork"] == piece):
		return piece - 1
	for i in path.size():
		if path[i]["next"] == piece or path[i]["fork"] == piece:
			return i
	return -1


## Where `to` touches `from`, in tiles (rows from the south): the middle of
## their shared edge and the heading across it into `to`; [] if apart.
static func _gate(from: Rect2i, to: Rect2i) -> Array:
	var mid_x := (maxi(from.position.x, to.position.x) + mini(from.end.x, to.end.x)) / 2.0
	var mid_y := (maxi(from.position.y, to.position.y) + mini(from.end.y, to.end.y)) / 2.0
	if to.position.x == from.end.x:
		return [Vector2(to.position.x, mid_y), 256]
	if to.end.x == from.position.x:
		return [Vector2(to.end.x, mid_y), 768]
	if to.position.y == from.end.y:
		return [Vector2(mid_x, to.position.y), 0]
	if to.end.y == from.position.y:
		return [Vector2(mid_x, to.end.y), 512]
	return []


## A heading's step in tiles: 0 north (rows up), 256 east.
static func _step(heading: int) -> Vector2:
	return {0: Vector2(0, 1), 256: Vector2(1, 0), 512: Vector2(0, -1), 768: Vector2(-1, 0)}[heading]


## `d` turned to the nearest of the four headings.
static func _axis(d: Vector2) -> int:
	if absf(d.x) >= absf(d.y):
		return 256 if d.x > 0 else 768
	return 0 if d.y > 0 else 512


## Another car, crashed or not, stands within CLEAR of `at`.
static func _blocked(race: Race, car: CarSim, at: Vector3) -> bool:
	for other: CarSim in race.cars:
		if other != car and Vector2(other.position.x - at.x, other.position.z - at.z).length() < CLEAR:
			return true
	return false


## The cars a player drives: the player's, and the opponent's when a person
## drives it.
static func _cars(race: Race) -> Array[CarSim]:
	var cars: Array[CarSim] = [race.player]
	if race.opponent != null and race.opponent.human:
		cars.append(race.opponent)
	return cars
