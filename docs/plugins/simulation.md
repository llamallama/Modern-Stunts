Covers: game/modding/api/race_api.gd, game/modding/api/sim_view.gd, game/modding/api/sim_api.gd, game/modding/api/sim_car.gd, game/modding/sim_registry.gd, game/sim/sim_plugins.gd, game/modding/plugin_host.gd (mark_sim, race hooks), game/sim/race.gd, game/sim/car_sim.gd (plugin fields, steer_pull, steer_clamp, path_piece, guide_target, lap, respawn_tick), game/sim/track_map.gd (path, guide_points)

# The simulation

The race is the original's simulation, ported routine by routine. It steps at a fixed rate, with no
scene tree. A race plugin changes what happens in the race. It sets up its race parts with the entry
object's `race` group, outside a race. In the race, its race code gets a `sim` object and changes
the race only through it. This page says how to do that and keep replays working.

`docs/plugin_examples/race/` is a small race plugin: hold N for more engine power, five seconds a
race.

## Race plugins

A plugin becomes a race plugin when it does any of these things. The host records the first reason
in `PluginInfo.sim_reason`.

- It calls `race.wrap_routine`.
- It calls `race.add_entity_kind`, `race.add_attachment_kind` or `race.add_state`.
- It calls `race.set_opponent_driver`.
- It joins a race hook: `sim_reset`, `sim_before_player`, `sim_after_opponent`, `sim_after_camera`,
  `sim_tick_end` or `track_point`.
- Its `car_data` filter changes a car's values.
- Its game files change race data that the game folder has: a car's `simd`, GAME.PRE's `wall` or
  `plan`, or a driver's OPP files. A new car or a new driver does not count.

The layer `sim` in `plugin.cfg` makes a plugin a race plugin from the start. A `race_input` filter
that changes a tick's input byte keeps the launch's races out of the high scores, but it does not
make a race plugin. A plugin that only joins `sim_event` is not a race plugin, because that hook
only listens. `race.add_piece` makes a track plugin, not a race plugin
([track-pieces.md](track-pieces.md)).

A race plugin has these rules:

- Its races never enter the high score tables.
- A replay made with it gets a `.RPX` sidecar. The sidecar names the plugin and its version, and
  records its plugin action bits and its race options. The game refuses the replay without the
  plugin, with another version, or with changed settings ([options.md](options.md)).
- Its options are race options unless an option has `"race": false`.
- It switches off only outside a race. No plugin switches on during a race.

## Vanilla stays vanilla

A race without race plugins calls every routine directly and makes no plugin objects. The only one
it can make is the `SimView` that a `race_input` filter gets. So it runs the original's code bit for
bit.

## The rules

The simulation runs at the race's fixed tick rate, `sim.fps()`. That is 20 ticks a second, or 10 in
some of the original's replays. The view draws between ticks by interpolation, at the frame rate
that the machine gives.

A replay is the input of each tick plus the plugin bits. Playing it runs the same ticks again, and
they must give the same race. So everything that runs in a tick must follow these rules. That
includes race code (the race hooks, routine wraps, and a kind's `tick` and `hit`), the opponent
driver, and a track piece's `point`, `path` and `solids`.

- Use integers as the original does. Some of its values are 16-bit words. Never use floats whose
  rounding could differ.
- Read no clock and no frame rate, and use no unseeded random numbers.
- Read no keys or devices. Read the race through `sim`: `sim.held` and `sim.tick_value` give the
  recorded plugin bits, and `settings.value` gives a race option's recorded value.
- Change the race only through `sim`. A routine wrap may also change its routine's own arguments.
- Do not touch the scene tree: no nodes, no timers and no `get_tree()`. The view does the drawing.
- Keep the values that you need between ticks in race state ([below](#race-state)), not in plain
  variables. Then rewinds, replay jumps and Restart put them back.

`sim` gives no clock, no controller and no node, so the simplest code follows these rules. Where
your numbers are per tick, check `sim.fps()`. For example, `game/plugins/boost/` adds 2 units a tick
at 10 fps, where it adds 1 at 20 fps.

## The tick

`Race.step` runs one racing tick in this order. The start sequence and the wait at the start line run
none of it.

| Stage or routine | Car | When |
|---|---|---|
| `sim_before_player` hook | | Each racing tick, after the frame is counted |
| `update_car_speed`, `upd_statef20_from_steer_input`, `update_grip` | Player | `player_op` |
| `wheel_pass` for each wheel, with `plane_move`, `cross_plane`, `push_out`, `land` and `wall` inside it. Then `suspension` | Player | `update_player_state` |
| `hit_objects` (`touches`, `car_car_speed_adjust`, `collides`, `crash`) | Player | After the wheels |
| `finish_check` | Player | After `update_player_state` |
| `update_car_speed`, `update_grip`, the wheels, `hit_objects`, `finish_check` | Opponent | `opponent_op` |
| `sim_after_opponent` hook | | After `opponent_op`, or after `player_op` without an opponent |
| `sim_after_camera` hook | | After the camera's follow step |
| Grip countdowns, entities, attachments, `sim_tick_end` hook | | After the debris |
| `sim_event` hook, then the race's sound | | The tick's events |

Some details inside these stages:

- For a crashed player at rest, `player_op` returns before it does anything.
- `update_grip` runs every tick. Off the ground it only clears `front_wheel_angle` and `sliding`.
- When a wheel returns true, the wheel pass starts again from wheel 0.
- `hit_objects` does not run in the intro's drive.
- `crash` runs wherever a check fires, and also when the player leaves a race.

`sim_reset` runs at `init_game_state`, after each car's own reset. That happens for a new race, for
Restart and for a replay from tick 0. Put attachments on, spawn entities and reset your state there.

Each race hook gets the plugin's `SimApi` first, as in `func _sim_before_player(sim: SimApi)`. Cars
are numbers: 0 is the player and 1 the opponent. `sim.car_state(1)` is null when the player races
alone.

The game takes the hooks and the routine wraps when it makes a race. During a race, every `race`
call is refused, and so are `add_hook` and `remove_hook` for a race hook. A race plugin that fails
during a race keeps its race code until the race ends.

## Skid and sliding

These are fields of the `CarSim` that a routine wrap gets. The sound reads a car's `skid` (the
original's field_CF) and `sliding` after each tick:

| `skid` bit | Set by | Sound |
|---|---|---|
| 1 | `player_op` or `opponent_op`, each tick while the engine runs. 0 for a crashed car that stopped | The engine on or off when the bit changes |
| 2 | `update_grip` while sliding, not crashed, with some wheel on ROAD | The road skid |
| 4 | The same, with no wheel on ROAD | The off-road skid. With neither 2 nor 4, the skid sound stops |
| 0x10 | `wall` | The wall hit |
| 0x20 | `land`, for a fall above 0xFA | The landing bump |

At the end of `update_player_state`, bits 0x10 and 0x20 go out as a `RaceState.SOUND_HIT` event.

`landed_tick` holds the `game_frame` of the car's last hard landing, -1 before the first.
`landed_fall` holds that landing's largest `wheel_fall`. `land` sets both when it sets bit 0x20,
and nothing clears them. The original has no such fields. The game controllers' rumble reads them,
so it feels a landing even when two ticks run between two pictures.

`update_grip` sets `sliding` when the grip that the car demands is more than the grip that the tyres
give. `sliding` causes the slide's speed loss and skid bits 2 and 4. While it is set, the opponent
never moves its guide point on at a sharp angle. The opponent's `sliding` stays false unless
`sim.set_grip` changed its grip scale. That is not the original's behaviour.

Three more fields describe a slide:

- `slip` is the slide's cut of the wheel angle. `update_grip` uses it up in the same call.
- `wheel_angle36` is the direction of travel relative to the body. Each grounded tick eases it back
  by 15/16.
- `angle_z` is the body's turn in a large slide.

## Wrapping routines

[sim-routines.md](sim-routines.md) lists the routines that a plugin can wrap, with their arguments
and what each one reads and writes.

```gdscript
# docs/plugin_examples/race/main.gd
race.wrap_routine("update_car_speed", _speed)

func _speed(sim: SimApi, car: CarSim, keys: int, original: Callable) -> void:
	if car.number == 0 and _tank.ticks_left > 0 and sim.held(ACTION):
		_tank.ticks_left -= 1
		sim.set_power(0, POWER, 1)
	original.call(car, keys)
```

- `race.wrap_routine(routine_name, fn, order)`: `fn` gets `sim`, the routine's arguments, and then
  `original`. `original` takes the routine's arguments only: it is the layer below, which is the
  original or an earlier wrap. `fn` returns the result.
- A wrap that never calls `original` replaces the routine. It must write everything in the
  routine's "writes" list, so that the rest of the tick reads what it expects.
- The layers are sorted by `order`, then by the order in which they joined. The first is closest to
  the original, and each later one wraps it. Several plugins can wrap the same routine.
- A routine runs for both cars. `car.number` tells them apart, and `car.human` is true for a second
  player's car. A wheels routine gets the `CarWheels`; its `sim` field is the `CarSim`.
- `race.unwrap_routine(routine_name, fn)` takes a wrap off again, outside a race
  ([options.md](options.md)).

## Race state

A race keeps copies of its state. Replay jumps, rewinds and Restart put them back. Your variables
that the race depends on must go into those copies too:

```gdscript
# docs/plugin_examples/race/main.gd
class Tank:
	extends RefCounted
	var ticks_left := 0

var _tank := Tank.new()

func _plugin_loaded() -> void:
	race.add_state(_tank)
```

`race.add_state(object)` keeps the object's script variables beside the race's own. They must be
plain values: numbers, vectors, and arrays and dictionaries of them. Add the object in
`_plugin_loaded`, and reset its values in `sim_reset`.

For values per car, `sim.data_of(car)` returns a Dictionary of your plugin's own for that car. The
state copies keep it, and a reset clears it.

## Entities and attachments

An entity is a race-wide thing, such as an oil slick or a projectile. An attachment rides on a car,
such as a spike on the bumper. Both are plain Dictionaries that the state copies keep. So find them
again by `id` each tick. Never keep a Dictionary from an earlier tick.

```gdscript
func _plugin_loaded() -> void:
	race.add_entity_kind("spikes.oil", {"radius": 24, "ttl": 20 * 30, "hit": _oil_hit, "node": _oil_node})
	race.add_attachment_kind("spikes.spike", {"mount": Vector3i(0, 8, 70), "radius": 12, "damage": 1, "node": _spike_node})

func _sim_reset(sim: SimApi) -> void:
	sim.attach(0, "spikes.spike")

func _sim_before_player(sim: SimApi) -> void:
	if sim.held(OIL):
		sim.spawn("spikes.oil", sim.mount_point(0, Vector3i(0, 0, -80)), Vector3i.ZERO, {}, 0)
```

A kind's id is taken for every plugin, so start it with your plugin's id. An entity kind's spec has
these keys:

| Key | Value |
|---|---|
| `radius` | World units. 0 never touches |
| `damage` | Damage per contact |
| `ttl` | Ticks until it goes. 0 is forever |
| `once` | It goes after its first contact |
| `ignore_owner` | Ticks for which the car that spawned it passes through it. -1 always, 0 never |
| `tick(sim, entity)` | Each racing tick, before the entity moves by its `vel` |
| `hit(sim, entity, car, owner_car)` | On each tick of a contact |
| `node(entity) -> Node3D` | Makes its node for the view |
| `update(entity, node, frame)` | Each picture |

An attachment kind's spec has these keys:

| Key | Value |
|---|---|
| `mount` | Vector3i, car-local: x right, y up, z forward |
| `radius`, `damage`, `once` | As for an entity, against the other cars |
| `tick(sim, attachment, car)` | Each racing tick |
| `hit(sim, attachment, car, owner_car)` | On each tick of a contact |
| `node`, `update` | As for an entity. The node is drawn at the mount on its car |

In a `hit`, `car` is the car hit and `owner_car` the car that the thing belongs to, -1 for none.
Unknown keys and wrong types log a warning.

These `sim` calls make and find them:

- `sim.spawn(kind_id, pos, vel := Vector3i.ZERO, extra := {}, owner_car := -1)` returns the new
  entity. Its keys are `id`, `kind`, `pos`, `vel`, `radius`, `damage`, `ttl`, `once`, `owner` (a
  car number, -1 for none), `ignore_owner` and `data`. `extra` overrides the kind's defaults or adds
  keys.
- `sim.entities()` returns read-only copies of the entities on the track. `sim.despawn(entity_id)`
  takes one off.
- `sim.attach(car, kind_id, extra := {})` returns the new attachment, which stays until the race
  resets. `sim.detach(attachment_id)` takes it off.
- `sim.mount_point(car, offset)` returns `offset` from the car's middle in world units, turned as
  the car stands. With `Vector3i.ZERO` it gives the car's place.

Positions are in world units, in the original's left-handed axes. The view draws them at
`(x, y, -z)`.

An entity touches a car when it is within its radius plus the car's bounding radius of the car's
body. An attachment touches another car when its mount is within that distance of that car. For each
contact, the kind's `hit` runs, then a `contact` event goes out. Then, if the kind does damage, the
damage is added to the car and a `damage` event with the total goes out. Last, a `once` thing goes.

A kind's `node` and `update` are view callables, so they may use floats and the scene tree. The game
makes the node under the race's plugin root the first time the thing is seen. It places the node
each picture, an attachment's node on its car. Then it calls `update` with a read-only copy of the
thing. It frees the node when the thing is gone.

## Reading the race

These `sim` calls read the race and change nothing:

- `sim.tick()`, `sim.fps()`, `sim.replaying()`, and `sim.evaluation_replay()`, which is true while
  the results screen's View Replay plays. The race's statistics stay as they were then.
- `sim.car_state(car)` returns a read-only `SimCar` ([below](#simcar)), or null when the car does
  not exist.
- `sim.surface_at(pos)` returns the road under a point: `surface` (`TrackMap.ROAD`, `DIRT`, `ICE`,
  `GRASS` or `WATER`), `height`, `above`, `plane` and `wall`. To put a thing on the road, add your
  lift to `height`. In race code it also runs the pieces' `point` callables and `track_point`, as
  the wheels' probes do. A `SimView` runs neither.
- `sim.body_height(car)` returns the height of the car's body above its wheels' contacts.
- `sim.path()` returns the track's path pieces. Each has `kind`, its element's name in the
  original, such as `"loop"`.
- `sim.guide_points(piece)` returns the computer driver's line through a path piece: its points in
  order, in the units `surface_at` takes. A point's `y` is -1 where the line gives no height.
- `sim.element_at(pos)` returns the track element under a point: `kind`, as in `path()`, and
  `centre`, the x and z of its middle.

## Per-car scales

`sim.set_grip(car, scale, ticks := 0)` scales the grip that the tyres give. 256 is the original's
grip and 0 is none. With `ticks` above 0, the scale lasts that many racing ticks and then goes back.
With `ticks` 0, it lasts from now on. The state copies keep it, and a reset puts it back to 256.

`sim.set_power(car, scale, ticks := 0)` scales the engine's power, also while the rear wheels are
off the ground. `sim.set_brakes(car, scale, ticks := 0)` scales the brakes. Their scales and timings
work as the grip's do. A routine wrap's car holds the current scales in `power_scale` and
`brake_scale`. To scale them for one tick on top of another plugin's scale, wrap `update_car_speed`
and multiply:

```gdscript
# game/plugins/analog_controls/main.gd
sim.set_power(car.number, (car.power_scale * throttle) >> 8, 1)
```

To make a car skid, lower its grip, so that it slides when it turns. Do not fake the steering. The
race example sets every car's grip from its Grip option.

`sim.set_automatic(car, on)`, called in `sim_reset`, makes the car's gearbox automatic or manual
until the race resets. Outside `sim_reset` it refuses, because a rewind would not undo it.

## SimCar

`sim.car_state(car)` gives a new read-only view of the car each call. Its members have the names of
the `CarSim` members that they read, such as `speed`, `currpm`, `current_gear`, `on_ground`,
`crash_state` and `penalty` ([stunts-plugin.md](stunts-plugin.md) lists them all). A write warns and
changes nothing. `position` is the drawn place, with z less `CarSim.Z_OFFSET`, and `body` is in
1/64 units. `path_piece()` gives the last path piece reached, and `lap()` the start line crossings
so far, 0 on the first lap. `guide_target()` gives the guide point that the car steers for:
`piece`, `step` (its place in `guide_points(piece)`) and `point`. `waits_respawn()` is true while
the car waits after a crash for a respawn, which `sim.set_respawns` turns on.

## The steering step

`car.steer_pull(steer_input)` gives the step that the wheel takes in one tick towards the pressed
side (`steer_input` 1 right, 2 left). It is four times as big while the wheel is on the other side
of the centre. `car.steer_clamp(step)` limits a step to the most that the wheel moves in one tick at
the race's frame rate. `upd_statef20_from_steer_input` takes its step with these two. A plugin that
steers by other means, such as a stick, wraps that routine and takes the same steps
(`game/plugins/analog_controls/`).

## Events

After each tick, the `sim_event` hook gets each of the tick's events as a read-only Dictionary. It
gets no `sim`. Each event has `kind`, `car` (0 the player, 1 the opponent, -1 none) and `tick`,
plus the keys of its kind. The kinds are `crash`, `finish`, `wall`, `landing`, `opponent_near`,
`penalty`, `piece`, `contact` and `damage` ([hooks.md](hooks.md#sim-events)).

Events only notify. The race is the same with or without listeners, so a plugin that only joins
`sim_event` is not a race plugin.

## Plugin actions in the race

A plugin action that changes the race must reach it through the recorded bits, never through the
keys. Then a replay plays it back. Each tick, the race records the plugin actions held at that time.
`sim.held(action_id)` tells whether one of your actions was held in this tick. While a replay plays,
it gives the replay's recorded bits.

```gdscript
# docs/plugin_examples/race/main.gd
input.add_action(ACTION, {"label": "Nitro", "keys": ["N"], "pad": ["face_right"]})  # in _plugin_loaded
if car.number == 0 and _tank.ticks_left > 0 and sim.held(ACTION):
```

For an analog value, such as a stick's position, use a tick value ([input.md](input.md#tick-values)):

1. In `_plugin_loaded`, add it with `input.add_tick_value(value_id, width)`.
2. Each frame, set it with `input.set_tick_value(value_id, value)`.
3. In race code, read it with `sim.tick_value(value_id)`.

## The opponent driver

A plugin can let a second player drive the opponent's car:

```gdscript
# game/plugins/split_screen/main.gd
race.set_opponent_driver(_opponent_input, {"stand_in": 1, "text": "Race a friend!]",
	"starts_race": true, "heard_as_player": true, "starts_swapped": true, "picture": _picture})

func _opponent_input(sim: SimView) -> int:
	var keys := 0
	for action: String in DRIVE:
		if sim.held(action):
			keys |= int(DRIVE[action]["bit"])
	return keys
```

The opponent menu then has an entry after the six drivers ([menus.md](menus.md)). When the player
picks it, the race's opponent car is `human`. In place of `opponent_op`, that car runs `player_op`
with the player's rules: its own guide, penalties, finish check, grip and brakes.

Its input is the byte that `fn(sim)` returns each racing tick: 1 accelerate, 2 brake, 4 right,
8 left, 0x10 shift up and 0x20 shift down. `fn` gets a `SimView`, which reads the race and changes
nothing. Build the byte from `sim.held`, as the game builds the player's input from keys.

The entry has these keys:

| Key | Value |
|---|---|
| `text` | Its description, with `]` between lines |
| `stand_in` | The driver 1 to 6 that a `.RPL` names in its place. Default 1 |
| `starts_race` | Its input starts a waiting race, as the player's does. Default false |
| `heard_as_player` | Its car is heard from the player's position. Default false |
| `starts_swapped` | Its car and the player's car swap start places. The start truck moves to the player's side. Default false |
| `picture` | Draws the entry's picture in place of the stand-in's ([menus.md](menus.md)) |

One plugin drives the opponent at a time. The call returns false while another plugin has it, and
`Callable()` lets go. A driver picked from the six races as the computer, as in the original. The
race is over when both cars have ended. The sound keeps playing after the player's car ends while
the second player's car still drives.

## Respawning a car

`sim.respawn_point(car)` returns where the car is now: its position, heading and path progress. Keep
these points while the car drives. `sim.respawn(car, point)` later puts the car back at one of
them, standing still. The call undoes the car's crash and the race end that the crash started. The
penalty, damage, plugin data and scales stay. The call returns false when the race is over or the
car has finished.

A player's crash ends the race after 4 seconds. To keep the race going, call
`sim.set_respawns(car, true)` in `sim_reset`; it refuses anywhere else. The car then waits after a crash for a respawn,
holding the race's end, until the race resets. The race waits for the player's car and a second
player's car while they are crashed or in water. It never waits for the computer driver's car. A
car waits while its `respawns` is set and its `crash_state` is 1 or 2, as `waits_respawn()` tells.
Then call `sim.respawn` from
a race hook:

```gdscript
func _sim_before_player(sim: SimApi) -> void:
	for number in 2:
		var car := sim.car_state(number)
		if car == null:  # the player races alone
			continue
		var own := sim.data_of(number)
		var waits := car.respawns and car.crash_state in [1, 2]
		own["down"] = int(own.get("down", 0)) + 1 if waits else 0
		if own.has("point") and own["down"] >= 3 * sim.fps():
			sim.respawn(number, own["point"])
```

Keep the points in `sim.data_of(car)`, so that the state copies keep them. Take a point only while
the car is on the ground and not crashed. `game/plugins/respawner/` builds its own points from the
guide point that the car last passed on each path piece, read with `car.guide_target()` and
`sim.guide_points`. It respawns a crashed car 3 pieces back. The computer driver's car respawns the
same way. Put back every car that waits. Declare the `respawn` feature in `requires`.

## car_data and track_point

`car_data` (filter, `func _car_data(data: CarData, car_id: String, role: String) -> CarData`) gets a
race's car values as loaded, before any tick and with no `sim`. `role` is "player" or "opponent". A
filter that changes the values makes its plugin a race plugin. Joining the hook alone does not, so
it is not marked **sim** in [hooks.md](hooks.md). A filter that only reads the values keeps the
race's high scores.

`track_point` (call, race hook) gets each `build_track_object` result for a probed point. The result
is a `TrackMap.Hit` with the surface, the plane and the walls, and the hook can change it in place:

```gdscript
func _track_point(_sim: SimApi, hit: TrackMap.Hit, _pos: Vector3i, _prev: Vector3i) -> void:
	if hit.surface == TrackMap.ICE:
		hit.surface = TrackMap.DIRT
```

To change the track only on some tiles, add a track piece instead ([track-pieces.md](track-pieces.md)).

## Sound from the race

Race code makes no sound. Send a plugin's sound events with `sound.emit` from a view hook or from a
`sim_event` listener ([sound.md](sound.md)). The original's sound events of each tick reach plugin
listeners after the tick.
