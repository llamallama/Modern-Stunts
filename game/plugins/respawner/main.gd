extends StuntsPlugin
## Respawn plugin (sim): each driven car keeps a trail of points, one per path
## piece reached, each facing along the path. The respawn action puts the car
## at the last one, standing still. With option crashes, a crashed car waits
## RESPAWN_SECONDS, then goes BACK_PIECES back.

const ACTION := "respawner.use"
const P2_ACTION := "respawner.p2_use"
const RESPAWN_SECONDS := 3
## Pieces back from the last one reached that a crashed car respawns.
const BACK_PIECES := 3
## Respawn points kept per car.
const TRAIL := 16
## World units the other car must be away from a respawn point.
const CLEAR := 300
## Seconds a respawn press waits for its point to clear before it lapses.
const PRESS_WAIT := 1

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
		own["trail"] = [car.respawn_point()]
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


## Adds a point to each car's trail when it reaches a new path piece, standing
## on that piece's tiles with every wheel on its road, and not sliding.
func _sim_tick_end(race: Race) -> void:
	for car in _cars(race):
		var own := car.data_of(info.id)
		var piece := car.path_piece()
		if piece < 0 or piece == own["piece"] or car.crash_state != 0 or not car.on_ground or car.sliding:
			continue
		if not _on_road(car):
			continue
		var tiles: Rect2i = race.map.path[piece]["tiles"]
		if not tiles.has_point(_tile(car.position)):
			continue
		var point := car.respawn_point()
		point["heading"] = _forward(race.map.path, int(own["piece"]), piece, car.heading_units)
		var trail: Array = own["trail"]
		trail.append(point)
		if trail.size() > TRAIL:
			trail.pop_front()
			own["floor"] = maxi(int(own["floor"]) - 1, 0)
		own["piece"] = piece


## Puts the car `back` points back from the end of its trail, or at the first
## older point that no car stands on. A crash never goes behind the last
## respawn's point, and its trail then ends there, so respawns never add up.
func _respawn(race: Race, car: CarSim, back: int, crash: bool) -> bool:
	var own := car.data_of(info.id)
	var trail: Array = own["trail"]
	var start := maxi(trail.size() - 1 - back, int(own["floor"]) if crash else 0)
	for i in range(mini(start, trail.size() - 1), -1, -1):
		if _blocked(race, car, trail[i]["position"]):
			continue
		if not race.respawn(car, trail[i]):
			return false
		if crash:
			trail.resize(i + 1)
		own["floor"] = i
		own["piece"] = car.path_piece()
		return true
	return false


## Another car, crashed or not, stands within CLEAR of `at`.
static func _blocked(race: Race, car: CarSim, at: Vector3) -> bool:
	for other: CarSim in race.cars:
		if other != car and Vector2(other.position.x - at.x, other.position.z - at.z).length() < CLEAR:
			return true
	return false


## The heading along the path from piece `from` into piece `to` (from `to` to
## its next one without a `from`), turned to the nearest of the four axes.
static func _forward(path: Array, from: int, to: int, fallback: int) -> int:
	var a := from
	var b := to
	if a < 0 or a == b:
		a = to
		b = path[to]["next"]
		if b < 0:
			return fallback
	var d := Rect2(path[b]["tiles"]).get_center() - Rect2(path[a]["tiles"]).get_center()
	if absf(d.x) >= absf(d.y):
		return 256 if d.x > 0 else 768
	return 0 if d.y > 0 else 512


## The cars a player drives: the player's, and the opponent's when a person
## drives it.
static func _cars(race: Race) -> Array[CarSim]:
	var cars: Array[CarSim] = [race.player]
	if race.opponent != null and race.opponent.human:
		cars.append(race.opponent)
	return cars


## Every wheel on road, dirt or ice: a road tile's grass is not its road.
static func _on_road(car: CarSim) -> bool:
	for surface in car.surface_whl:
		if surface < TrackMap.ROAD or surface > TrackMap.ICE:
			return false
	return true


static func _tile(at: Vector3) -> Vector2i:
	return Vector2i(floori(at.x) >> 10, floori(at.z + CarSim.Z_OFFSET) >> 10)
