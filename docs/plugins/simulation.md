Covers: game/modding/sim_registry.gd, game/sim/sim_plugins.gd, game/modding/stunts_plugin.gd (sim calls), game/modding/plugin_host.gd (mark_sim, sim hooks), game/sim/race.gd, game/sim/race_state.gd, game/sim/car_sim.gd (plugin fields)

# The simulation

The race is the original's simulation, ported routine by routine: a `Race` with its `RaceState`, two
`CarSim`s (the player's first) and a `TrackMap`, stepped at a fixed rate with no scene tree. A sim
plugin changes what happens in the race. This page is about doing that without breaking replays.

## Sim plugins

A plugin becomes a sim plugin when it does any of these (the host records why, `PluginInfo.sim_reason`):

- `replace_routine` or `wrap_routine` on a routine;
- `add_entity_kind`, `add_attachment_kind` or `register_sim_state`;
- `drive_opponent`;
- joins a sim hook: `sim_reset`, `sim_before_player`, `sim_after_opponent`, `sim_after_camera`,
  `sim_tick_end`, `track_point`;
- a `car_data` filter that changes a car's values;
- game files that change race data the game folder has (a car's `simd`, GAME.PRE's `wall` or `plan`,
  a driver's OPP files; a new car or driver does not).

Layers `sim` in `plugin.cfg` says the same up front. A `race_input` filter that changes a tick's input
byte makes the whole launch count as one with a sim plugin. `sim_event` alone does not: it only
listens.

For a sim plugin:

- its races never enter the high score tables;
- replays made with it get a `.RPX` sidecar naming it and its version, its plugin action bits and its
  race options, and are refused without it (or with another version, or with its settings changed:
  [options.md](options.md#race-options));
- its options are race options unless marked `"race": false`;
- it switches on or off only outside a race.

## Vanilla stays vanilla

With nothing registered and no sim hook or `sim_event` joined, `SimRegistry.for_race` gives null:
`race.plugins` (a `SimPlugins`) is null, the cars, the state and the track map hold null too, and every
routine is called directly. Each place the simulation could call a plugin checks for null first, so a
race without sim plugins runs the original's code bit for bit and allocates nothing for plugins.

Inside a sim plugin's own code, `race.plugins` is never null (it is what called you).

## The rules

The simulation runs at the race's fixed tick (`race.state.fps`: 20 ticks a second, or 10 in some of
the original's replays). The view draws between ticks by interpolation, at whatever frame rate the
machine gives. A replay is the input of each tick plus the plugin bits; playing it runs the same ticks
again and must give the same race. So everything that runs in a tick (a routine layer, a sim hook, a
kind's `tick` or `hit`, a track piece's `point`, `path` or `solids`) must:

- use integers as the original does (its values are 16-bit words in places: see `_s16` in the
  examples), never floats whose rounding could differ;
- read no clock, no frame rate, no unseeded randomness;
- read no keys or devices: only the race (`race.state.plugin_bits`, tick values) and race options;
- not touch the scene tree: no nodes, no timers, no `get_tree()`; drawing is the view's job;
- keep what it needs between ticks in plugin race state (below), not in plain variables, so rewinds,
  replay jumps and Restart put it back.

Look at `race.state.fps` where your numbers are per tick (`game/plugins/boost/` adds 2 units a tick
at 10 fps where it adds 1 at 20).

## The tick

One racing tick (`Race.step`; the start sequence and the wait at the start line run none of it):

| Stage or routine | Cars | When |
|---|---|---|
| `sim_before_player` hook | | each racing tick, after the frame is counted |
| `update_car_speed`, `upd_statef20_from_steer_input`, `update_grip` | player | `player_op` |
| `wheel_pass` (per wheel; `plane_move`, `cross_plane`, `push_out`, `land`, `wall` inside), `suspension` | player | `update_player_state` |
| `hit_objects` (`touches`, `car_car_speed_adjust`, `collides`, `crash`) | player | after the wheels |
| `finish_check` | player | after `update_player_state` |
| `update_car_speed`, `update_grip`, wheels, `hit_objects`, `finish_check` | opponent | `opponent_op` |
| `sim_after_opponent` hook | | after `opponent_op` (after `player_op` without an opponent) |
| `sim_after_camera` hook | | after the camera's follow step |
| grip countdowns, entities, attachments, `sim_tick_end` hook | | after the debris |
| `sim_event` hook, then the race's sound | | the tick's events |

Within these: `player_op` returns before anything for a crashed player at rest; `update_grip` runs
every tick but off the ground only clears `front_wheel_angle` and `sliding`; the wheel pass starts
again from wheel 0 when a wheel returns true; `hit_objects` does not run in the intro's drive.
`crash` runs wherever a check fires. `sim_reset` runs at `init_game_state`: a new race, Restart, a
replay from tick 0, after every car's own reset; put attachments on, spawn, and reset your state there.

The sim hooks get the `Race`: `race.cars`, `race.player`, `race.opponent` (null racing alone),
`race.state`, `race.map`, `race.plugins`.

The hooks' callables and the routine layers are taken when a race is made: a plugin that joins, leaves
or fails during a race changes the next race, never this one.

## Skid and sliding

The sound reads a car's `skid` (the original's field_CF) and `sliding` after each tick:

| `skid` bit | Set by | Sound |
|---|---|---|
| 1 | `player_op` / `opponent_op` each tick while the engine runs (0 for a crashed car that stopped) | the engine on or off when it changes |
| 2 | `update_grip` while sliding, not crashed, some wheel on ROAD | the road skid |
| 4 | the same with no wheel on ROAD | the off-road skid (neither 2 nor 4 stops the skid sound) |
| 0x10 | `wall` | the wall hit |
| 0x20 | `land` (a fall above 0xFA) | the landing bump |

0x10 and 0x20 go out as a `RaceState.SOUND_HIT` event at the end of `update_player_state`.
`sliding` is set by `update_grip` when the demanded grip exceeds the given grip; it makes the slip's
speed loss and bits 2 / 4, and while it is set the opponent never advances its guide point on a sharp
angle. The opponent's stays false unless `set_grip` changed its grip scale (not the original's).
`slip` is the slide's cut of the wheel angle, used up within `update_grip`; `wheel_angle36` is the
direction of travel off the body's (eased back by 15/16 each grounded tick); `angle_z` is the body's
turn in a large slide.

## Replacing and wrapping routines

The routines a plugin can change are listed with their arguments and their read/write contract on
[sim-routines.md](sim-routines.md).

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

- `wrap_routine(name, fn, order)`: `fn` gets the routine's arguments and then `original`, a Callable of
  the same arguments (the layer below: the original or an earlier wrap). It returns the result,
  calling `original` or not.
- `replace_routine(name, fn, order)`: `fn` gets the arguments and returns the result; the original
  does not run. A replace drops every layer below it (with a warning when there are any).
- Layers are ordered by `order`, then the order joined: the first is closest to the original, each
  later one wraps it. Several plugins can wrap the same routine.
- A routine runs for both cars; check `car.is_opponent` (and `car.human`, a second player's car).
- A replacement must write what the routine's "writes" list says, so the rest of the tick reads what
  it expects.
- `unjoin_routine(name, fn)` takes a layer off again, outside a race ([options.md](options.md#an-option-that-switches-the-races-changes-off)).

## Plugin race state

A race keeps copies of its state (`StateCopy`), which replay jumps, rewinds and Restart put back.
A plugin's variables that the race depends on must go into those copies too:

```gdscript
class RaceVars:
	extends RefCounted
	var boost_left := 0
	var oil_was_down := false

var vars := RaceVars.new()

func _plugin_loaded() -> void:
	register_sim_state(vars)
```

`register_sim_state(object)` keeps the object's script variables beside the race's own: plain values
(numbers, vectors, arrays and dictionaries of them). Register in `_plugin_loaded`, reset the values in
`sim_reset`.

Per car, `car.data_of(info.id)` is a Dictionary of the plugin's own values for that car, kept by the
state copies and cleared at reset. `car.damage` adds up contact damage (below).

## Entities and attachments

Entities are race-wide things (an oil slick, a projectile); attachments ride on a car (a spike on the
bumper). Both are plain Dictionaries kept by the state copies, so the plugin finds them again by `id`,
never by holding a Dictionary from an earlier tick.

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

An entity kind's spec: `radius` (world units, 0 never touches), `damage` (per contact), `ttl` (ticks,
0 forever), `once` (gone after its first contact), `ignore_owner` (ticks the car that spawned it
passes through it, -1 always, 0 never), `tick(entity, race)` each racing tick before it moves by its
`vel`, `hit(entity, car, race[, owner])` on each tick of a contact, `node(entity) -> Node3D` for the
view, `update(entity, node, frame)` each picture. An attachment kind's: `mount` (Vector3i, car-local:
x right, y up, z forward), `radius`, `damage`, `once`, `tick(attachment, car, race)`,
`hit(attachment, owner_car, other_car, race)`, `node`, `update`. Unknown keys or wrong types warn.

On `race.plugins` (a `SimPlugins`):

- `spawn(race, kind, pos, vel := Vector3i.ZERO, extra := {}, owner: CarSim = null)` returns the new
  entity (`id`, `kind`, `pos`, `vel`, `radius`, `damage`, `ttl`, `once`, `owner`, `ignore_owner`,
  `data`); `extra` overrides the kind's defaults or adds keys. `entity(race, id)`,
  `remove_entity(race, id)`, `SimPlugins.owner_of(race, entity)`.
- `attach(car, kind, extra := {})` returns the attachment; `detach(car, id)`;
  `SimPlugins.mount_point(car, attachment)` is its mount in world units as the car stands.

Positions are world units in the original's axes (left-handed; the view draws `(x, y, -z)`). A contact
is an entity within its radius plus the car's bounding radius of a car's body, or an attachment's mount
within that of another car: the kind's `hit`, then the damage added to `car.damage`, then `contact`
and `damage` events, then a `once` one goes.

A kind's `node` and `update` are view callables: `PluginViews` makes the node under the race's plugin
root when the thing is first seen, places it each picture (an attachment on its car), calls `update`
with a read-only copy, and frees it when the thing is gone. They may use floats and the scene tree.

## Queries and per-car grip

For placing things, without changing any later probe:

- `SimPlugins.surface_at(race, pos)`: the road under a point: `surface` (`TrackMap.ROAD`, `DIRT`,
  `ICE`, `GRASS`, `WATER`), `height`, `above`, `plane`, `wall`.
- `SimPlugins.on_road(race, pos, lift := 0)`: the point put on the road.
- `SimPlugins.body_height(car)`: the car's body above its wheels' contacts.

From the sim they run the `track_point` hook and plugin pieces' `point` callables as the wheels'
probes do; from the view pass `hooks` false so no plugin code runs at the picture rate.

`car.set_grip(scale, ticks := 0)` scales the grip the tyres give (256 = the original's, 0 none): for
`ticks` racing ticks then back, or with ticks 0 from now on. It is kept by the state copies and back to
256 at reset. To make a car skid, lower its grip (it then slides when it turns) rather than faking the
steering. `docs/plugin_examples/wet_road/` uses all of these.

## Events

After each tick the `sim_event` hook gets each of the tick's events as a read-only Dictionary:
`kind`, `car` (0 the player, 1 the opponent, -1 none), `tick`, and the kind's keys (`crash`,
`finish`, `wall`, `landing`, `opponent_near`, `penalty`, `piece`, `contact`, `damage`; see
[hooks.md](hooks.md#sim-events)). Events only notify; the race is the same with or without listeners,
so a plugin that only joins `sim_event` is not a sim plugin.

## Plugin actions in the race

A plugin action that changes the race must reach it through the recorded bits, never the keys, so a
replay plays it back. Each tick the race takes the plugin actions held (`race.state.plugin_bits`; a
replay's recorded bits while it plays). Find an action's bit with `game.input.plugin_bit(action)`:

```gdscript
_oil_bit = game.input.plugin_bit(OIL)                    # in _plugin_loaded, after add_action
var oil := _oil_bit >= 0 and race.state.plugin_bits & (1 << _oil_bit) != 0
```

For an analog value (a stick's position) use a tick value: `game.input.add_tick_value(name, bits)`,
set it each frame with `set_tick_value`, read it in the tick with
`game.input.tick_value(name, bits, car.state.plugin_bits)` ([input.md](input.md#tick-values)).

## The opponent driver

A plugin can let a second player drive the opponent's car:

```gdscript
# game/plugins/split_screen/main.gd
drive_opponent(_opponent_input, {"label": "Player 2", "stand_in": 1, "text": "Race a friend!]",
	"starts_race": true, "heard_as_player": true, "picture": _picture})
```

The opponent menu then has an entry after the six drivers ([menus.md](menus.md#the-opponent-menus-own-entry)).
When it is picked, the race's opponent car is `human`: it runs `player_op` with the player's rules
(its own guide, penalties, finish check, grip and brakes) in `opponent_op`'s place, on the input byte
`fn(race)` returns each racing tick (1 accelerate, 2 brake, 4 right, 8 left, 0x10 / 0x20 shifts).
Build that byte from `race.state.plugin_bits`, as the player's input is built from keys. Entry keys:
`label`, `text`, `stand_in` (the driver 1-6 the `.RPL` names in its place, default 1), `starts_race`
(its input starts a waiting race as the player's does), `heard_as_player` (its car is heard from the
player's position) and `picture`. One plugin drives the opponent at a time. A driver picked there races
as the computer, as in the original. The race is over once both cars have ended.

## car_data and track_point

`car_data` (FILTER, `func _car_data(data: CarData, car_id: String, role: String) -> CarData`) gets a
race's car values as loaded, `role` "player" or "opponent"; one that changes them makes its plugin a
sim plugin.

`track_point` (CALL, sim) gets each `build_track_object` result (a `TrackMap.Hit`: surface, plane,
walls) for a probed point, which it may change in place:

```gdscript
func _track_point(hit: TrackMap.Hit, _pos: Vector3i, _prev: Vector3i) -> void:
	if hit.surface == TrackMap.ICE:
		hit.surface = TrackMap.DIRT
```

To change the track only on certain tiles, add a track piece instead ([track-pieces.md](track-pieces.md)).

## Sound from the race

No plugin code may make sound inside a tick. A plugin's sound event kinds go out with
`game.sounds.emit` from the view side or a listener ([sound.md](sound.md)); the original's sound events
of each tick reach plugin listeners after the tick.
