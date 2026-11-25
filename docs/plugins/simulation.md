Covers: game/modding/sim_registry.gd, game/sim/sim_plugins.gd, game/modding/stunts_plugin.gd (sim calls), game/modding/plugin_host.gd (mark_sim, sim hooks), game/sim/race.gd, game/sim/race_state.gd (eval_replay), game/sim/car_sim.gd (plugin fields, steer_pull, steer_clamp, path_piece, next_path_piece, arrow, going_back, guide_target, lap, respawn_tick), game/sim/track_map.gd (path, guide_points)

# The simulation

The race is the original's simulation, ported routine by routine. A `Race` has its `RaceState`, two
`CarSim`s (the player's first) and a `TrackMap`. It steps at a fixed rate, with no scene tree. A sim
plugin changes what happens in the race. This page says how to do that and keep replays working.

## Sim plugins

A plugin becomes a sim plugin when it does any of these things. The host records the first reason in
`PluginInfo.sim_reason`.

- It calls `replace_routine` or `wrap_routine` on a routine.
- It calls `add_entity_kind`, `add_attachment_kind` or `register_sim_state`.
- It calls `drive_opponent`.
- It joins a sim hook: `sim_reset`, `sim_before_player`, `sim_after_opponent`, `sim_after_camera`,
  `sim_tick_end` or `track_point`.
- Its `car_data` filter changes a car's values.
- Its game files change race data that the game folder has: a car's `simd`, GAME.PRE's `wall` or
  `plan`, or a driver's OPP files. A new car or a new driver does not count.

The layer `sim` in `plugin.cfg` makes a plugin a sim plugin from the start. A `race_input` filter
that changes a tick's input byte makes the whole launch count as one with a sim plugin. A plugin that
only joins `sim_event` is not a sim plugin, because that hook only listens.

A sim plugin has these rules:

- Its races never enter the high score tables.
- A replay made with it gets a `.RPX` sidecar. The sidecar names the plugin and its version, and
  records its plugin action bits and its race options. The game refuses the replay without the
  plugin, with another version, or with changed settings ([options.md](options.md)).
- Its options are race options unless an option has `"race": false`.
- You can switch it on or off only outside a race.

## Vanilla stays vanilla

With nothing registered and no sim hook or `sim_event` joined, `SimRegistry.for_race` returns null.
Then `race.plugins` (a `SimPlugins`) is null, and so is the `plugins` field of the cars, the state
and the track map. Every routine is called directly. Each place where the simulation could call a
plugin checks for null first. So a race without sim plugins runs the original's code bit for bit and
makes no plugin objects.

In a sim plugin's own sim code, `race.plugins` is never null, because it is what called you.

## The rules

The simulation runs at the race's fixed tick rate, `race.state.fps`. That is 20 ticks a second, or
10 in some of the original's replays. The view draws between ticks by interpolation, at the frame
rate that the machine gives.

A replay is the input of each tick plus the plugin bits. Playing it runs the same ticks again, and
they must give the same race. So everything that runs in a tick must follow these rules. That
includes a routine layer, a sim hook, a kind's `tick` or `hit`, and a track piece's `point`, `path`
or `solids`.

- Use integers as the original does. Some of its values are 16-bit words, as `_s16` in the examples
  shows. Never use floats whose rounding could differ.
- Read no clock and no frame rate, and use no unseeded random numbers.
- Read no keys or devices. Read only the race (`race.state.plugin_bits` and tick values) and race
  options.
- Do not touch the scene tree: no nodes, no timers and no `get_tree()`. The view does the drawing.
- Keep the values that you need between ticks in plugin race state ([below](#plugin-race-state)), not
  in plain variables. Then rewinds, replay jumps and Restart put them back.

Where your numbers are per tick, check `race.state.fps`. For example, `game/plugins/boost/` adds 2
units a tick at 10 fps, where it adds 1 at 20 fps.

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
- `crash` runs wherever a check fires.

`sim_reset` runs at `init_game_state`, after each car's own reset. That happens for a new race, for
Restart and for a replay from tick 0. Put attachments on, spawn entities and reset your state there.

The sim hooks get the `Race`. Its fields are `race.cars`, `race.player`, `race.opponent` (null when
the player races alone), `race.state`, `race.map` and `race.plugins`.

The game takes the hooks' callables and the routine layers when it makes a race. A plugin that joins,
leaves or fails during a race changes the next race, never the current one.

## Skid and sliding

The sound reads a car's `skid` (the original's field_CF) and `sliding` after each tick:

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
`set_grip` changed its grip scale. That is not the original's behaviour.

Three more fields describe a slide:

- `slip` is the slide's cut of the wheel angle. `update_grip` uses it up in the same call.
- `wheel_angle36` is the direction of travel relative to the body. Each grounded tick eases it back
  by 15/16.
- `angle_z` is the body's turn in a large slide.

## Replacing and wrapping routines

[sim-routines.md](sim-routines.md) lists the routines that a plugin can change, with their arguments
and what each one reads and writes.

```gdscript
# docs/plugin_examples/sim/main.gd
wrap_routine("update_car_speed", _boosted_speed)

func _boosted_speed(car: CarSim, input: int, original: Callable) -> void:
	original.call(car, input)
	if car.is_opponent or _boost_bit < 0 or car.state.plugin_bits & (1 << _boost_bit) == 0 or vars.boost_left <= 0:
		return
	vars.boost_left -= 1
	if car.speed2 < 0xF000:
		car.speed2 += 0x40
		car.speed = car.speed2
```

- `wrap_routine(name, fn, order)`: `fn` gets the routine's arguments and then `original`. `original`
  is a Callable with the same arguments: the layer below, which is the original or an earlier wrap.
  `fn` returns the result, and it can call `original` or not.
- `replace_routine(name, fn, order)`: `fn` gets the arguments and returns the result. The original
  does not run. A replace drops every layer below it, with a warning when there are any.
- The layers are sorted by `order`, then by the order in which they joined. The first is closest to
  the original, and each later one wraps it. Several plugins can wrap the same routine.
- A routine runs for both cars. Check `car.is_opponent`, and `car.human` for a second player's car.
- A replacement must write everything in the routine's "writes" list, so that the rest of the tick
  reads what it expects.
- `unjoin_routine(name, fn)` takes a layer off again, outside a race ([options.md](options.md)).

## Plugin race state

A race keeps copies of its state (`StateCopy`). Replay jumps, rewinds and Restart put them back. Your
variables that the race depends on must go into those copies too:

```gdscript
class RaceVars:
	extends RefCounted
	var boost_left := 0
	var oil_was_down := false

var vars := RaceVars.new()

func _plugin_loaded() -> void:
	register_sim_state(vars)
```

`register_sim_state(object)` keeps the object's script variables beside the race's own. They must be
plain values: numbers, vectors, and arrays and dictionaries of them. Register in `_plugin_loaded`,
and reset the values in `sim_reset`.

For values per car, `car.data_of(info.id)` returns a Dictionary of your own for that car. The state
copies keep it, and a reset clears it. `car.damage` adds up contact damage, described below.

## Entities and attachments

An entity is a race-wide thing, such as an oil slick or a projectile. An attachment rides on a car,
such as a spike on the bumper. Both are plain Dictionaries that the state copies keep. So find them
again by `id` each tick. Never keep a Dictionary from an earlier tick.

```gdscript
# docs/plugin_examples/sim/main.gd
add_entity_kind("sim_example.oil", {"radius": 24, "ttl": 20 * 30, "tick": Callable(), "hit": _oil_hit, "node": _oil_node})
add_attachment_kind("sim_example.spike", {"mount": Vector3i(0, 8, 70), "radius": 12, "damage": 1, "node": _spike_node})

func _sim_reset(race: Race) -> void:
	race.plugins.attach(race.player, "sim_example.spike")

func _sim_before_player(race: Race) -> void:
	...
	var behind := SimPlugins.mount_point(car, {"mount": Vector3i(0, 0, -80)})
	race.plugins.spawn(race, "sim_example.oil", behind)
```

An entity kind's spec has these keys:

| Key | Value |
|---|---|
| `radius` | World units. 0 never touches |
| `damage` | Damage per contact |
| `ttl` | Ticks until it goes. 0 is forever |
| `once` | It goes after its first contact |
| `ignore_owner` | Ticks for which the car that spawned it passes through it. -1 always, 0 never |
| `tick(entity, race)` | Each racing tick, before the entity moves by its `vel` |
| `hit(entity, car, race[, owner])` | On each tick of a contact |
| `node(entity) -> Node3D` | Makes its node for the view |
| `update(entity, node, frame)` | Each picture |

An attachment kind's spec has these keys:

| Key | Value |
|---|---|
| `mount` | Vector3i, car-local: x right, y up, z forward |
| `radius`, `damage`, `once` | As for an entity, against the other cars |
| `tick(attachment, car, race)` | Each racing tick |
| `hit(attachment, owner_car, other_car, race)` | On each tick of a contact |
| `node`, `update` | As for an entity. The node is drawn at the mount on its car |

Unknown keys and wrong types log a warning.

`race.plugins` (a `SimPlugins`) has these calls:

- `spawn(race, kind, pos, vel := Vector3i.ZERO, extra := {}, owner: CarSim = null)` returns the new
  entity. Its keys are `id`, `kind`, `pos`, `vel`, `radius`, `damage`, `ttl`, `once`, `owner`,
  `ignore_owner` and `data`. `extra` overrides the kind's defaults or adds keys.
- `entity(race, id)` returns the entity, or {} when it is gone. `remove_entity(race, id)` removes it.
  `SimPlugins.owner_of(race, entity)` returns the car that spawned it.
- `attach(car, kind, extra := {})` returns the new attachment. `detach(car, id)` removes it.
- `SimPlugins.mount_point(car, attachment)` returns the attachment's mount in world units, as the car
  stands.

Positions are in world units, in the original's left-handed axes. The view draws them at
`(x, y, -z)`.

An entity touches a car when it is within its radius plus the car's bounding radius of the car's
body. An attachment touches another car when its mount is within that distance of that car. For each
contact, the kind's `hit` runs, then a `contact` event goes out. Then, if the kind does damage, the
damage is added to `car.damage` and a `damage` event goes out. Last, a `once` thing goes.

A kind's `node` and `update` are view callables, so they may use floats and the scene tree.
`PluginViews` makes the node under the race's plugin root the first time the thing is seen. It places
the node each picture, an attachment's node on its car. Then it calls `update` with a read-only copy
of the thing. It frees the node when the thing is gone.

## Queries and per-car scales

These calls help you place things. They change no later probe.

- `SimPlugins.surface_at(race, pos)` returns the road under a point: `surface` (`TrackMap.ROAD`,
  `DIRT`, `ICE`, `GRASS` or `WATER`), `height`, `above`, `plane` and `wall`.
- `SimPlugins.on_road(race, pos, lift := 0)` returns the point moved onto the road, `lift` units
  above it.
- `SimPlugins.body_height(car)` returns the height of the car's body above its wheels' contacts.
- `race.map.path`, `car.path_piece()`, `car.next_path_piece()`, `car.arrow()` and `car.going_back()` read
  the track's path and each car's progress along it. They change nothing.
- `race.map.guide_points(piece)` returns the computer driver's line through a path piece: its points
  in order, in the units `surface_at` takes. A point's `y` is -1 where the line gives no height.
- `car.guide_target()` returns the guide point the game steers the car for: `piece` and `step` (its
  place in `guide_points(piece)`) and `point`. For the computer driver, the point comes from its
  route. The result is empty until the car has a guide point.
- `car.lap()` returns how often the car has crossed the start line: 0 on the first lap.
- `car.respawn_tick` is the tick of the car's last respawn (`CarSim.respawn`), -1 for none.

Called from the sim, the first two run the `track_point` hook and plugin pieces' `point` callables,
as the wheels' probes do. From the view, pass `hooks` false, so that no plugin code runs at the
picture rate.

`car.set_grip(scale, ticks := 0)` scales the grip that the tyres give. 256 is the original's grip and
0 is none. With `ticks` above 0, the scale lasts that many racing ticks and then goes back. With
`ticks` 0, it lasts from now on. The state copies keep it, and a reset puts it back to 256.

`car.set_power(scale, ticks := 0)` scales the engine's power, also while the rear wheels are off
the ground. `car.set_brakes(scale, ticks := 0)` scales the brakes. Their scales and timings work as
the grip's do. `car.power_scale` and `car.brake_scale` hold the current scales. To scale them for
one tick on top of another plugin's scale, wrap `update_car_speed` and multiply:

```gdscript
# game/plugins/analog_controls/main.gd
car.set_power((car.power_scale * throttle) >> 8, 1)
```

To make a car skid, lower its grip, so that it slides when it turns. Do not fake the steering.
`docs/plugin_examples/wet_road/` uses the queries and `set_grip`.

## The steering step

`car.steer_pull(steer_input)` gives the step that the wheel takes in one tick towards the pressed
side (`steer_input` 1 right, 2 left). It is four times as big while the wheel is on the other side
of the centre. `car.steer_clamp(step)` limits a step to the most that the wheel moves in one tick at
the race's frame rate. `update_car_speed`'s steering routine takes its step with these two. A plugin
that steers by other means, such as a stick, takes the same steps (`game/plugins/analog_controls/`).

`race.state.eval_replay` is true while the replay that the evaluation screen offers plays. The
race's statistics stay as they were then.

## Events

After each tick, the `sim_event` hook gets each of the tick's events as a read-only Dictionary. Each
has `kind`, `car` (0 the player, 1 the opponent, -1 none) and `tick`, plus the keys of its kind. The
kinds are `crash`, `finish`, `wall`, `landing`, `opponent_near`, `penalty`, `piece`, `contact` and
`damage` ([hooks.md](hooks.md#sim-events)).

Events only notify. The race is the same with or without listeners, so a plugin that only joins
`sim_event` is not a sim plugin.

## Plugin actions in the race

A plugin action that changes the race must reach it through the recorded bits, never through the
keys. Then a replay plays it back. Each tick, the race takes the plugin actions held at that time as
`race.state.plugin_bits`. While a replay plays, these are the replay's recorded bits. Find an
action's bit with `game.input.plugin_bit(action)`:

```gdscript
_oil_bit = game.input.plugin_bit(OIL)                    # in _plugin_loaded, after add_action
var oil := _oil_bit >= 0 and race.state.plugin_bits & (1 << _oil_bit) != 0
```

For an analog value, such as a stick's position, use a tick value ([input.md](input.md#tick-values)):

1. In `_plugin_loaded`, add it with `game.input.add_tick_value(name, bits)`.
2. Each frame, set it with `set_tick_value`.
3. In the tick, read it with `game.input.tick_value(name, bits, car.state.plugin_bits)`.

## The opponent driver

A plugin can let a second player drive the opponent's car:

```gdscript
# game/plugins/split_screen/main.gd
drive_opponent(_opponent_input, {"stand_in": 1, "text": "Race a friend!]",
	"starts_race": true, "heard_as_player": true, "starts_swapped": true, "picture": _picture})
```

The opponent menu then has an entry after the six drivers ([menus.md](menus.md)). When the player
picks it, the race's opponent car is `human`. In place of `opponent_op`, that car runs `player_op`
with the player's rules: its own guide, penalties, finish check, grip and brakes.

Its input is the byte that `fn(race)` returns each racing tick: 1 accelerate, 2 brake, 4 right,
8 left, 0x10 shift up and 0x20 shift down. Build that byte from `race.state.plugin_bits`, as the game
builds the player's input from keys.

The entry has these keys:

| Key | Value |
|---|---|
| `text` | Its description, with `]` between lines |
| `stand_in` | The driver 1 to 6 that a `.RPL` names in its place. Default 1 |
| `starts_race` | Its input starts a waiting race, as the player's does. Default false |
| `heard_as_player` | Its car is heard from the player's position. Default false |
| `starts_swapped` | Its car and the player's car swap start places. The start truck moves to the player's side. Default false |
| `picture` | Draws the entry's picture in place of the stand-in's ([menus.md](menus.md)) |

One plugin drives the opponent at a time. A driver picked from the six races as the computer, as in
the original. The race is over when both cars have ended. The sound keeps playing after the player's
car ends while the second player's car still drives.

## Respawning a car

`car.respawn_point()` returns where the car is now: its position, heading and path progress. Keep
these points while the car drives. `race.respawn(car, point)` later puts the car back at one of
them, standing still. The call undoes the car's crash and the race end that the crash started. The
penalty, damage, plugin data and scales stay. The call returns false when the race is over or the
car has finished.

A player's crash ends the race after 4 seconds. To keep the race going while a crashed car waits,
set `car.respawns` to true in `sim_reset`. The race then waits for the player's car and a second
player's car while they are crashed or in water. It never waits for the computer driver's car. `race.waits_respawn(car)` tells you that the car is waiting. Then call `race.respawn`
from a sim hook:

```gdscript
func _sim_before_player(race: Race) -> void:
	for car: CarSim in [race.player, race.opponent]:
		if car == null:  # the player races alone
			continue
		var waited := race.state.game_frame - car.crash_frame
		var point = car.data_of(info.id).get("point")
		if point != null and race.waits_respawn(car) and waited >= 3 * race.state.fps:
			race.respawn(car, point)
```

Keep the points in `car.data_of(info.id)`, so that the state copies keep them. Take a point only
while the car is on the ground and not sliding. `game/plugins/respawner/` builds its own points from
the guide point the car last passed on each path piece, read with `car.guide_target()` and
`race.map.guide_points`. It respawns a crashed car 3 pieces back. The computer driver's car
respawns the same way. Put back every car that has `respawns` set. Declare the `respawn` feature in `requires`.

## car_data and track_point

`car_data` (filter, `func _car_data(data: CarData, car_id: String, role: String) -> CarData`) gets a
race's car values as loaded. `role` is "player" or "opponent". A filter that changes the values makes
its plugin a sim plugin. Joining the hook alone does not, so it is not marked **sim** in
[hooks.md](hooks.md). A filter that only reads the values keeps the race's high scores.

`track_point` (call, sim) gets each `build_track_object` result for a probed point. The result is a
`TrackMap.Hit` with the surface, the plane and the walls, and the hook can change it in place:

```gdscript
func _track_point(hit: TrackMap.Hit, _pos: Vector3i, _prev: Vector3i) -> void:
	if hit.surface == TrackMap.ICE:
		hit.surface = TrackMap.DIRT
```

To change the track only on some tiles, add a track piece instead ([track-pieces.md](track-pieces.md)).

## Sound from the race

No plugin code may make a sound inside a tick. Send a plugin's sound events with `game.sounds.emit`
from the view side or from a listener ([sound.md](sound.md)). The original's sound events of each
tick reach plugin listeners after the tick.
