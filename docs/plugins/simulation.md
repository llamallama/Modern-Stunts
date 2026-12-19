Covers: game/modding/api/race_api.gd, game/modding/api/sim_view.gd, game/modding/api/sim_api.gd, game/modding/api/sim_car.gd, game/modding/sim_registry.gd, game/sim/sim_plugins.gd, game/modding/plugin_host.gd (mark_sim, race hooks), game/sim/race.gd, game/sim/car_sim.gd (plugin fields, steer_pull, steer_clamp, path_piece, guide_target, lap, respawn_tick), game/sim/track_map.gd (path, guide_points)

# The simulation

The race is the original's simulation, ported routine by routine. It steps at a fixed rate and uses
no scene tree. A race plugin changes what happens in the race.

A race plugin sets up its race parts outside a race, with the entry object's `race` group. During a
race, its race code gets a `sim` object and changes the race only through it. This page says how to
do that and keep replays working.

The shipped `boost` plugin in `game/plugins/boost/` is a race plugin. Stunts fill a meter, and
holding Boost spends it to push the car past top speed.

## Race plugins

### What makes a race plugin

The host records the first reason in `PluginInfo.sim_reason`.

| What the plugin does | Race plugin |
|---|---|
| Lists `sim` in `plugin.cfg`'s `layers` | Yes, from the start |
| Calls `race.wrap_routine` | Yes |
| Calls `race.add_entity_kind`, `race.add_attachment_kind`, or `race.add_state` | Yes |
| Calls `race.set_opponent_driver` | Yes |
| Joins `sim_reset`, `sim_before_player`, `sim_after_opponent`, `sim_after_camera`, `sim_tick_end`, or `track_point` | Yes |
| Has a `car_data` filter that changes a car's values | Yes |
| Has a `car_data` filter that only reads | No |
| Has game files that change race data from the game folder: a car's `simd`, GAME.PRE's `wall` or `plan`, or a driver's OPP files | Yes |
| Has game files that add a new car or a new driver | No |
| Has a `race_input` filter that changes a tick's input byte | No. Race times still go in the `.HIX` until every plugin that joined `race_input` is switched off |
| Joins only `sim_event` | No. That hook only listens |
| Calls `race.add_piece` | No. It makes a track plugin ([track-pieces.md](track-pieces.md)) |

### What changes for a race plugin

| Rule | Detail |
|---|---|
| High scores | Its races' times go in the `.HIX`, never the `.HIG`. |
| Replays | A replay made with it gets a `.RPX` sidecar. The sidecar names the plugin and its version, and records its plugin action bits and race options. The game refuses the replay when the plugin is missing, runs another version, or cannot take a recorded option value ([options.md](options.md)). |
| Options | Its options are race options, except an option with `"race": false`. |
| Switching | It switches off only outside a race. No plugin switches on during a race. |

### Features to require

List the features that your plugin uses in `requires` ([plugin-cfg.md](plugin-cfg.md)).
[features.md](features.md) describes each one.

| Feature | What it gives |
|---|---|
| `sim` | The `race` group, the `sim` object, the race hooks, `car_data`, `track_point`, and `sim_event` |
| `sim_queries` | `sim.set_grip`, `set_power`, `set_brakes`, `surface_at`, `body_height`, and `mount_point`. Entity owners, `ignore_owner`, and a kind's `update` |
| `backwards` | `sim.set_backwards` |
| `track_path` | `sim.path`, `guide_points`, and `element_at`. `SimCar`'s `path_piece`, `lap`, and `guide_target` |
| `respawn` | `sim.respawn` and `sim.set_respawns` |
| `opponent_driver` | `race.set_opponent_driver` |
| `evaluation` | `sim.evaluation_replay` |
| `race_options` | Race options recorded in replays and played back |
| `input` | Plugin actions and tick values, which race code reads with `sim.held` and `sim.tick_value` |

## Vanilla stays vanilla

With no race plugin and no `sim_event` listener, a race makes no plugin objects. It calls every
routine directly and runs the original's code bit for bit. The only plugin object it can make is
the `SimView` that a `race_input` filter gets.

A `sim_event` listener alone makes the race create its plugin objects. The routines then run
through those objects without wraps, with the same results.

## The rules

The simulation runs at the race's fixed tick rate, `sim.fps()`. That is 20 ticks a second, or 10 in
some of the original's replays. The view draws between ticks by interpolation, at the frame rate of
the machine.

A replay is the input of each tick plus the plugin bits. Playing it runs the same ticks again, and
they must give the same race. This code runs in a tick:

- Race code: the race hooks, routine wraps, and a kind's `tick` and `hit`.
- The opponent driver.
- A track piece's `point`, `path`, and `solids`.

All of it must follow these rules.

| Rule | Detail |
|---|---|
| Integers only | Use integers as the original does. Some of its values are 16-bit words. Never use floats whose rounding could differ. |
| No clock | Read no clock and no frame rate. Use no unseeded random numbers. |
| No devices | Read no keys or devices. `sim.held` and `sim.tick_value` give the recorded plugin bits. `settings.value` gives a race option's recorded value. |
| Changes through `sim` | Change the race only through `sim`. A routine wrap may also change its routine's own arguments. |
| No scene tree | Use no nodes, no timers, and no `get_tree()`. The view does the drawing. |
| Race state | Keep the values that you need between ticks in race state ([below](#race-state)), not in plain variables. Then rewinds, replay jumps, and Restart put them back. |
| Probe results | The game fills a car's `TrackMap.Hit` again at its next probe. Copy the values that you keep. |

`sim` gives no clock, no controller, and no node, so the simplest code follows these rules. Where
your numbers are per tick, check `sim.fps()`. For example, `game/plugins/boost/` adds 2 meter units
a tick at 10 fps and 1 at 20 fps.

## The tick

### Stages

`Race.step` runs one racing tick in this order.

| Stage or routine | Car | When |
|---|---|---|
| `sim_before_player` hook | | Each racing tick, after the frame is counted |
| `update_car_speed`, `upd_statef20_from_steer_input`, and `update_grip` | Player | `player_op` |
| `wheel_pass` for each wheel, with `plane_move`, `cross_plane`, `push_out`, `land`, and `wall` inside it. Then `suspension` | Player | `update_player_state` |
| `hit_objects`, with `touches`, `car_car_speed_adjust`, `collides`, and `crash` | Player | After the wheels |
| `finish_check` | Player | After `update_player_state` |
| `update_car_speed`, `update_grip`, the wheels, `hit_objects`, and `finish_check` | Opponent | `opponent_op`, which steers without `upd_statef20_from_steer_input` |
| `sim_after_opponent` hook | | After `opponent_op`, or after `player_op` without an opponent |
| `sim_after_camera` hook | | After the camera's follow step |
| Scale countdowns, entities, attachments, and the `sim_tick_end` hook | | After the debris |
| `sim_event` hook, then the race's sound | | The tick's events |

The start sequence runs only the player's `player_op`, as the car drives off the truck. So the
player's routine wraps and the `track_point` hook run there, but no other race hook does. The
wait at the start line runs nothing.

### Details inside the stages

| Stage | Detail |
|---|---|
| `player_op` | For a crashed car at rest, it returns before its routines. |
| `update_grip` | It runs every tick. Off the ground, it clears only `front_wheel_angle` and `sliding`. |
| `wheel_pass` | When a wheel returns true, the pass starts again from wheel 0. |
| `crash` | It runs wherever a check fires, and also when the player leaves a race. |

### Race hooks

`sim_reset` runs at `init_game_state`, after each car's own reset. That happens for a new race, for
Restart, and for a replay from tick 0. Put attachments on, spawn entities, and reset your state there.

Each race hook gets the plugin's `SimApi` first, as in `func _sim_before_player(sim: SimApi)`. Cars
are numbers: 0 is the player and 1 the opponent. `sim.car_state(1)` is null when the player races
alone.

The game collects the hooks and the routine wraps when it makes a race. During a race, it refuses every
`race` call. It also refuses `add_hook` and `remove_hook` for a race hook or `sim_event`. A race
plugin that fails during a race keeps its race code until the race ends.

## Car fields for sounds and slides

These are fields of the `CarSim` that a routine wrap gets.

### skid

The sound reads a car's `skid` (the original's field_CF) after each tick.

| Bit | Set by | Sound |
|---|---|---|
| 1 | `player_op` or `opponent_op`, each tick while the engine runs. 0 for a crashed car that stopped | The engine starts or stops when the bit changes |
| 2 | `update_grip` while sliding and not crashed, with some wheel on ROAD | The road skid |
| 4 | The same, with no wheel on ROAD | The off-road skid. With neither 2 nor 4, the skid sound stops |
| 0x10 | `wall` | The wall hit |
| 0x20 | `land`, for a fall above 0xFA | The landing bump |

At the end of `update_player_state`, bits 0x10 and 0x20 go out as a `RaceState.SOUND_HIT` event.

### landed_tick and landed_fall

The original has no such fields. `land` sets both when it sets skid bit 0x20, and nothing clears
them.

| Field | Value |
|---|---|
| `landed_tick` | The `game_frame` of the car's last hard landing, -1 before the first |
| `landed_fall` | That landing's largest `wheel_fall` |

The game controllers' rumble reads them, so a controller rumbles for a landing even when two ticks
run between two pictures.

### Slide fields

`update_grip` sets `sliding` when the car demands more grip than the tyres give.

| Field | Value |
|---|---|
| `sliding` | Causes the slide's speed loss and skid bits 2 and 4. While it is set, the opponent never moves its guide point on at a sharp angle. |
| `slip` | The slide's cut of the wheel angle. `update_grip` uses it up in the same call. |
| `wheel_angle36` | The direction of travel relative to the body. While `angle_z` is 0, each grounded tick eases it back by 15/16. |
| `angle_z` | The body's turn in a large slide. |

The opponent's `sliding` stays false unless `sim.set_grip` changed its grip scale. That is not the
original's behaviour.

## Wrapping routines

[sim-routines.md](sim-routines.md) lists the routines that a plugin can wrap. It gives their
arguments and what each one reads and writes.

```gdscript
# game/plugins/boost/main.gd, shortened
race.wrap_routine("update_car_speed", _speed)

func _speed(sim: SimApi, car: CarSim, keys: int, original: Callable) -> void:
	original.call(car, keys)
	var s := states[car.number]
	if s.meter <= 0 or not sim.held(ACTION):
		return
	var unit := _unit(sim.fps())
	car.speed = mini(car.speed + _car_push(car.car) * unit, 0xF500)
```

| Call or rule | Detail |
|---|---|
| `race.wrap_routine(routine_name, fn, order := 0)` | `fn` gets `sim`, the routine's arguments, and then `original`. `fn` returns the routine's result. The call returns false for an unknown routine. |
| `original` | The layer below: the original or an earlier wrap. It takes only the routine's arguments. |
| Replacing | A wrap that never calls `original` replaces the routine. It must write everything in the routine's "writes" list, so that the rest of the tick reads what it expects. |
| Order | The layers are sorted by `order`, then by the order in which they joined. The first is closest to the original, and each later one wraps it. Several plugins can wrap the same routine. |
| Both cars | A routine runs for both cars. `car.number` tells them apart, and `car.human` is true for a second player's car. |
| Wheel routines | They get the `CarWheels`. Its `sim` field is the `CarSim`. |
| `race.unwrap_routine(routine_name, fn)` | Takes a wrap off again, outside a race ([options.md](options.md)). |

## Race state

A race keeps copies of its state. Replay jumps, rewinds, and Restart put them back. The variables
that the race depends on must go into those copies too:

```gdscript
# game/plugins/boost/main.gd, shortened
class BoostState:
	extends RefCounted
	var meter := 0

var states: Array[BoostState] = [BoostState.new(), BoostState.new()]

func _plugin_loaded() -> void:
	for s in states:
		race.add_state(s)
```

`race.add_state(object)` keeps the object's script variables beside the race's own. They must be
plain values: numbers, vectors, and arrays or dictionaries of them. Add the object in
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

All plugins share one set of kind ids, so start each id with your plugin's id. The kind calls return
false for an empty or taken id. Unknown spec keys and wrong types log a warning.

### Entity kinds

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

### Attachment kinds

| Key | Value |
|---|---|
| `mount` | Vector3i, car-local: x right, y up, z forward |
| `radius`, `damage`, `once` | As for an entity, against the other cars |
| `tick(sim, attachment, car)` | Each racing tick |
| `hit(sim, attachment, car, owner_car)` | On each tick of a contact |
| `node`, `update` | As for an entity. The node is drawn at the mount on its car |

In a `hit`, `car` is the car hit. `owner_car` is the car that the thing belongs to, -1 for none.

### Making and finding them

| Call | Does |
|---|---|
| `sim.spawn(kind_id, pos, vel := Vector3i.ZERO, extra := {}, owner_car := -1)` | Returns the new entity. `extra` overrides the kind's defaults or adds keys. |
| `sim.entities()` | Returns read-only copies of the entities on the track. |
| `sim.despawn(entity_id)` | Takes an entity off. |
| `sim.attach(car, kind_id, extra := {})` | Returns the new attachment. It stays until the race resets. |
| `sim.detach(attachment_id)` | Takes an attachment off. |
| `sim.mount_point(car, offset)` | Returns `offset` from the car's middle in world units, turned as the car stands. With `Vector3i.ZERO`, it gives the car's place. |

An entity has these keys: `id`, `kind`, `pos`, `vel`, `radius`, `damage`, `ttl`, `once`, `owner`
(a car number, -1 for none), `ignore_owner`, and `data`. An attachment has `id`, `kind`, `mount`,
`radius`, `damage`, `once`, and `data`.

Positions are in world units, in the original's left-handed axes. The view draws them at
`(x, y, -z)`.

### Contacts

An entity touches a car when the car's body is within the entity's radius plus the car's own
radius. An attachment touches another car when its mount is within that distance of that car.

For each contact, these steps run in order:

1. The kind's `hit` runs.
2. A `contact` event goes out.
3. If the thing does damage, the damage is added to the car, and a `damage` event with the total
   goes out.
4. A `once` thing goes.

### Their nodes

A kind's `node` and `update` are view callables, so they may use floats and the scene tree. The game
makes the node under the race's plugin root the first time the thing is seen. It places the node
each picture, an attachment's node on its car. Then it calls `update` with a read-only copy of the
thing. It frees the node when the thing is gone.

## Reading the race

These `sim` calls read the race and change nothing.

| Call | Returns |
|---|---|
| `sim.tick()` | The race tick now |
| `sim.fps()` | The race's ticks per second |
| `sim.replaying()` | True while a replay plays |
| `sim.evaluation_replay()` | True while the results screen's View Replay plays. The race's statistics then stay as they were |
| `sim.car_state(car)` | A read-only `SimCar` ([below](#simcar)), or null when the car does not exist |
| `sim.surface_at(pos)` | The road under a point ([below](#the-road-under-a-point)) |
| `sim.body_height(car)` | The height of the car's body above its wheels' contacts |
| `sim.path()` | The track's path pieces ([below](#path-pieces)) |
| `sim.guide_points(piece)` | The computer driver's line through a path piece: its points in order, in the units that `surface_at` takes. A point's `y` is -1 where the line gives no height |
| `sim.element_at(pos)` | The track element under a point: `kind`, as in `path()`, and `centre`, the x and z of its middle. Empty on open ground |

### The road under a point

`sim.surface_at(pos)` returns these keys. To put a thing on the road, add your lift to `height`.

| Key | Value |
|---|---|
| `surface` | `TrackMap.ROAD`, `DIRT`, `ICE`, `GRASS`, or `WATER` |
| `height` | The height of the ground or road under the point |
| `above` | The point's height above the road's plane |
| `plane` | The plane's index |
| `wall` | The wall's index, `TrackMap.NO_WALL` for none |

In race code, `surface_at` also runs the pieces' `point` callables and `track_point`, as the
wheels' probes do. A `SimView` runs neither.

### Path pieces

`sim.path()` returns read-only Dictionaries in path order, with these keys.

| Key | Value |
|---|---|
| `kind` | Its element's name in the original, such as `"loop"` |
| `col`, `row` | Its anchor tile, rows counted from the south |
| `element` | Its element id |
| `next` | The next path piece, -1 for none |
| `fork` | The other next path piece at a fork, -1 for none |
| `tiles` | The tiles it covers, as a `Rect2i` |
| `centre` | The x and z of its middle |

## Per-car scales

These calls scale a car's grip, engine power, or brakes. 256 is the original's value and 0 is none.

| Call | Scales |
|---|---|
| `sim.set_grip(car, scale, ticks := 0)` | The grip that the tyres give |
| `sim.set_power(car, scale, ticks := 0)` | The engine's power, also while the rear wheels are off the ground |
| `sim.set_brakes(car, scale, ticks := 0)` | The brakes |

| `ticks` | The scale lasts |
|---|---|
| Above 0 | That many racing ticks. Then the lasting scale comes back |
| 0 | From now on. While a timed scale runs, the new lasting scale waits until the timed one ends |

The state copies keep the scales, and a reset puts them back to 256. A routine wrap's car holds the
current scales in `grip_scale`, `power_scale`, and `brake_scale`. To scale one for one tick on top of
another plugin's scale, wrap `update_car_speed` and multiply:

```gdscript
# game/plugins/analog_controls/main.gd
sim.set_power(car.number, (car.power_scale * throttle) >> 8, 1)
```

To make a car skid, lower its grip, so that it slides when it turns. Do not fake the steering. The
race example sets every car's grip from its Grip option.

`sim.set_automatic(car, on)`, called in `sim_reset`, makes the car's gearbox automatic or manual
until the race resets. Outside `sim_reset`, the call refuses, because a rewind would not undo the change.

## Travelling backwards

`sim.set_backwards(car, on)` makes a car travel against its heading. Its speed stays a positive
number, and the race turns these round:

| Part | Backwards |
|---|---|
| `plane_move` | Each wheel's move goes the other way |
| `wheel_pass` | In the air the rear wheels fall faster than the front, as the front do going forward |
| `update_car_speed` | The slope (`pseudo_gravity`) pulls the other way along the car |
| `wall` | The car slides along the wall the way it travels |
| `car_car_speed_adjust` | The impact uses the direction that each car travels |
| `update_grip` | The slide angle mirrors, since a steer turns the car the other way |
| `hit_objects` | A sign flies off the way the car travels |
| The track guide | Its next point, turn arrows and wrong-way check go by the way the car travels |
| Top speed | The car's speed does not count |

It lasts until a plugin sets it off, or until a reset or respawn stands the car still. The state
copies keep it. The call returns false for no car, and refuses the computer driver with a warning,
since that driver steers by its nose. `game/plugins/reverse/` sets it as it shifts
into reverse.

## Shifting

`sim.shift_gear(car, gear)` shifts the car into `gear` as the gearbox does. The knob moves first,
and the gear takes hold when it arrives. Gear 0 is the neutral place, which the original never
shifts into. A gear past the car's top is refused with a warning. Require `gear_shift`.

## SimCar

`sim.car_state(car)` gives a new read-only view of the car each call. Its members include `speed`,
`currpm`, `current_gear`, `on_ground`, `crash_state`, and `penalty`.
[stunts-plugin.md](stunts-plugin.md) lists them all. A write warns and changes nothing.

| Member | Value |
|---|---|
| `position` | The drawn place, with z less `CarSim.Z_OFFSET` |
| `body` | The body's place in 1/64 units |
| `path_piece()` | The last path piece reached. `TrackGuide.NONE` for the computer driver |
| `lap()` | The start line crossings so far, 0 on the first lap |
| `guide_target()` | The guide point that the car steers for: `piece`, `step` (its place in `guide_points(piece)`), and `point`. Empty before the first |
| `waits_respawn()` | True while the car waits after a crash for a respawn, which `sim.set_respawns` turns on |

## The steering step

| Call | Returns |
|---|---|
| `car.steer_pull(steer_input)` | The step that the wheel takes in one tick towards the pressed side. `steer_input` is 1 for right and 2 for left. The step is four times as big while the wheel is on the other side of the centre |
| `car.steer_clamp(step)` | The step, limited to the most that the wheel moves in one tick at the race's tick rate |

`upd_statef20_from_steer_input` takes its step with these two. A plugin that steers by other means,
such as a stick, wraps that routine and takes the same steps (`game/plugins/analog_controls/`).
A car whose `crash_state` is not 0 has crashed or finished, and the race gives it only the brake.
A wrap that reads its own input calls the original unchanged for that car.

## Events

After each tick, the `sim_event` hook gets each of the tick's events as a read-only Dictionary. It
gets no `sim`. Each event has `kind`, `car` (0 the player, 1 the opponent, -1 none), and `tick`, plus
the keys of its kind. The kinds are `crash`, `finish`, `wall`, `landing`, `opponent_near`,
`penalty`, `piece`, `contact`, and `damage` ([hooks.md](hooks.md#sim-events)).

Events only notify. The race is the same with or without listeners, so a plugin that only joins
`sim_event` is not a race plugin.

## Plugin actions in the race

A plugin action that changes the race must reach it through the recorded bits, never through the
keys. Then a replay plays it back. Each tick, the race records the plugin actions held at that time.
`sim.held(action_id)` tells whether one of your actions was held in this tick. While a replay plays,
`sim.held` reads the replay's recorded bits.

```gdscript
# game/plugins/boost/main.gd, shortened
input.add_action(ACTION, {"label": "Boost", "keys": ["Shift"], "pad": ["face_bottom"], "read_in": ["race"]})
if s.meter <= 0 or not sim.held(ACTION):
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
picks it, the race's opponent car is `human`. That car runs `player_op` in place of `opponent_op`,
with the player's rules: its own guide, penalties, finish check, grip, and brakes.

One plugin drives the opponent at a time. The call returns false while another plugin has it.
`Callable()` lets go. A driver that the player picks from the six is the computer, as in the original.

The race is over when both cars have ended. While the second player's car still drives, the
sound keeps playing after the player's car ends.

### Its input byte

Each racing tick, `fn(sim)` returns the car's input byte. `fn` gets a `SimView`, which reads the
race and changes nothing. Build the byte from `sim.held`, as the game builds the player's input from
keys.

| Bit | Input |
|---|---|
| 1 | Accelerate |
| 2 | Brake |
| 4 | Right |
| 8 | Left |
| 0x10 | Shift up |
| 0x20 | Shift down |

### Its menu entry

| Key | Value |
|---|---|
| `text` | Its description, with `]` at the end of each line |
| `stand_in` | The driver 1 to 6 that a `.RPL` names in its place. Default 1 |
| `starts_race` | Its input starts a waiting race, as the player's does. Default false |
| `heard_as_player` | Its car is heard from the player's position. Default false |
| `starts_swapped` | Its car and the player's car swap start places. The start truck moves to the player's side. Default false |
| `picture` | Draws the entry's picture in place of the stand-in's ([menus.md](menus.md)) |

## Respawning a car

| Call | Does |
|---|---|
| `sim.respawn_point(car)` | Returns where the car is now: its position, heading, and path progress |
| `sim.respawn(car, point)` | Puts the car back at a point, standing still. It undoes the car's crash and the race end that the crash started. The call returns false when the race is over or the car has finished |
| `sim.set_respawns(car, true)` | Makes the car wait after a crash for a respawn, until the race resets. The call refuses outside `sim_reset` |

Keep respawn points while the car drives. Keep them in `sim.data_of(car)`, so that the state copies
keep them. Take a point only while the car is on the ground and not crashed. A respawn keeps the
car's penalty, damage, plugin data, and scales.

A player's crash ends the race after 4 seconds. A car with `set_respawns` instead holds the race's
end while it waits. It waits while its `crash_state` is 1 (crashed) or 2 (in water), as
`waits_respawn()` tells. The race waits for the player's car and for a second player's car. It never
waits for the computer driver's car. Put back every car that waits, or the race does not end.

Call `sim.respawn` from a race hook:

```gdscript
func _sim_before_player(sim: SimApi) -> void:
	for number in 2:
		var car := sim.car_state(number)
		if car == null:  # the player races alone
			continue
		var own := sim.data_of(number)
		own["down"] = int(own.get("down", 0)) + 1 if car.waits_respawn() else 0
		if own.has("point") and own["down"] >= 3 * sim.fps():
			sim.respawn(number, own["point"])
```

`game/plugins/respawner/` builds its points from the guide point that the car last passed on each
path piece. It reads them with `car.guide_target()` and `sim.guide_points`. After 3 seconds, it
respawns a crashed car 3 pieces back. That includes the computer driver's car.

## Rewinding a drive

Two calls of the `race` group work during a drive, outside race code. They need feature `rewind`.
They do not make a race plugin.

List `rewind` in the `requires` key of `plugin.cfg`. The game then copies the race's state once a
second, and a rewind runs each tick at most once. Without it, each move runs up to 30 seconds of
ticks again.

| Call | Does |
|---|---|
| `race.rewind_by(ticks)` | Holds the drive `ticks` before the tick where the hold began, as a stopped replay with no replay panel. 0 holds it where it is. Call it again to move. It returns the tick shown, or -1 when no drive is on or a second player drives the opponent's car |
| `race.drive_on()` | Drives on from the tick shown. The recording after that tick is dropped. Unlike Continue Driving, the run can still set a high score |

Each move fires `replay_jump`. The camera does not change. When the plugin is switched off during a
hold, the drive goes on from the tick shown.

`game/plugins/rewinder/` calls `rewind_by` each frame while its action is held, and `drive_on` when
the action is let go.

## The car_data filter

`car_data` is a filter: `func _car_data(data: CarData, car_id: String, role: String) -> CarData`. It
gets a race's car values as loaded, before any tick and with no `sim`. `role` is "player" or
"opponent".

A filter that changes the values makes its plugin a race plugin. Joining the hook alone does not, so
[hooks.md](hooks.md) does not mark it **sim**. A filter that only reads the values keeps the race's
times in the `.HIG`.

## The track_point hook

`track_point` is a race hook. It gets each `build_track_object` result for a probed point. The
result is a `TrackMap.Hit` with the surface, the plane, and the walls. The hook can change it in
place:

```gdscript
func _track_point(_sim: SimApi, hit: TrackMap.Hit, _pos: Vector3i, _prev: Vector3i) -> void:
	if hit.surface == TrackMap.ICE:
		hit.surface = TrackMap.DIRT
```

To change the track only on some tiles, add a track piece instead ([track-pieces.md](track-pieces.md)).

## Sound from the race

Race code makes no sound. Send a plugin's sound events with `sound.emit` from view code or from a
`sim_event` listener ([sound.md](sound.md)). The original's sound events of each tick reach plugin
listeners after the tick.
