Covers: game/input/input_router.gd, game/input/controllers.gd, game/modding/binding_source.gd, game/menu/controls_menu.gd (binding sources)

# Input and controllers

All input in the game goes through named actions (`InputRouter`, `game.input`). Keys, mouse buttons,
game controllers and plugins all hold or press actions. The menus get the original's key codes from
the actions, and the race gets the original's input byte. With the default bindings and no plugin,
every key gives what the original's keyboard gives.

[input-actions.md](input-actions.md) lists the core's actions, their groups and their default keys.

## Adding an action

Add actions in `_plugin_loaded`, before the menus and the controllers read them:

```gdscript
# docs/plugin_examples/horn/main.gd
if not game.input.add_action("horn.honk", {"label": "Horn", "keys": ["H"]}):
	fail("the action horn.honk is taken")
	return
_bit = game.input.plugin_bit("horn.honk")
```

Name the action `"<plugin id>.<name>"`. The spec has these keys:

| Key | Value |
|---|---|
| `label` | The name on the Controls pages |
| `keys` | The default keys, as Godot names them: `"H"`, `"Shift+F1"`, `"Kp Enter"` or `"mouse:left"`. May be empty |
| `group` | Default `"plugin"`, the Controls pages' Plugins group |
| `code` | Makes the action work in the menus. A BIOS key code, or a code from `InputRouter.BIOS_END` up. A key bound to the action gives the menus this code. The menus look up group `"plugin"` after their own groups |
| `cosmetic` | True for an action that changes nothing in the race, such as a horn. It gets no per-tick bit and is never recorded |
| `pad` | Default controller buttons by place, such as `"face_top"`, `"dpad_up"` or `"left_stick_left"` ([input-actions.md](input-actions.md#controller-buttons)) |
| `mirrors` | The action that this one is another player's copy of, such as `"race_accelerate"`. It shows on that player's page, and the game reads it where it reads that action |
| `owner` | The plugin that it belongs to. Default: the plugin whose code runs |

`add_action` returns false and logs a warning in these cases: the name is empty or taken, or the
action needs a plugin bit and none is free.

The player rebinds the action on **Options** > **Controls**. The bindings are saved in `settings.cfg`
and come back with the plugin.

## Reading actions

- `game.input.held(action)` is true while a key, a mouse button or a device holds the action.
- `just_pressed(action)` and `just_released(action)` are true in the frame where the action changed.
- The `action_pressed` and `action_released` call hooks run once a frame for each action that
  changed. That includes the core's actions and the plugins' actions.
- While a text box takes typing (`text_entry`, a dialog's name box), no action is pressed or
  released. The keys reach only the box, and `held` stays true for a key held down.

These calls are for the view and the menus. The race must never read them
([below](#actions-in-the-race)).

## Actions in the race

Each action that `add_action` adds gets a per-tick bit, unless it is cosmetic.
`game.input.plugin_bit(action)` gives the bit's number. All plugins' actions and tick values share 63
bits (`InputRouter.PLUGIN_BITS`).

Each tick, the race takes the plugin actions held at that time as `race.state.plugin_bits`.
`game.input.tick_plugin_bits` holds the same bits as the input router last gave them to the race.
It is for the view side. Sim code reads `race.state.plugin_bits`. The
`.RPX` sidecar records them beside the `.RPL`, and a replay plays them back. Sim code reads the bit,
never the key:

```gdscript
# game/plugins/boost/main.gd
func _held(car: CarSim, action: String) -> bool:
	if game == null or game.input == null:
		return false
	var bit: int = game.input.plugin_bit(action)
	return bit >= 0 and (car.state.plugin_bits >> bit) & 1 != 0
```

An action keeps its bit while its plugin is on. When the plugin is switched off, its bits are free
for the next `add_action`, and the other actions keep their bits. A replay maps its recorded bits to
this launch's bits by the actions' names.

## Tick values

A tick value is a number per tick, such as a stick's position. It takes several plugin bits:

```gdscript
# game/plugins/analog_controls/main.gd
game.input.add_tick_value(STEER[player], STEER_BITS, info.id)        # in _plugin_loaded: 8 bits

func _input_frame(input: InputRouter, _delta: float) -> void:
	...
	input.set_tick_value(STEER[player], steer)

# in the routine layer, from the tick's recorded bits
var raw := game.input.tick_value(STEER[0], STEER_BITS, car.state.plugin_bits)
```

- `add_tick_value(name, width, owner)` takes `width` bits, from 1 to 32. The sidecar names them
  `"<name>#<bit>"`. It returns false, with a warning, for an empty or taken name, a bad width or too
  few free bits.
- `set_tick_value(name, value)` sets an unsigned number for the ticks from now on, masked to the
  width.
- `tick_value(name, width, bits)` reads the number back from a tick's bits.

## The race's input byte

`race_input` (filter, `func _race_input(input: int, tick: int) -> int`) gets the player's input byte
for each tick and returns it. The bits are 1 accelerate, 2 brake, 4 right, 8 left, 0x10 shift up and
0x20 shift down. A filter that returns the byte unchanged changes nothing. The horn example counts
ticks there. A filter that returns another byte makes the whole launch count as one with a sim
plugin, so no high scores are entered.

## Devices

A plugin can act as a device. In the `input_frame` call hook, it holds and presses actions. The hook
runs each frame, before the menus and the race read input.

- `set_held(action, source, on)` makes `source` hold the action, or let it go. A source is a name
  such as `"joy0"` or the plugin's id. `release_source(source)` lets go of everything that the source
  holds.
- `press(action)` and `press_first(actions, source)` are a button's press. In the menus, the first
  action with a `code`, in the menus' group order, puts its code into the key queue. In a race,
  the `device_pressed` signal fires for each action.
- `move_pointer(by)` moves the menus' mouse pointer by `by` original pixels.

## Routing a device

`route_source(source, map, info.id)` sends what a source holds and presses to other actions. `map` is
`{action: other action}`, with `""` for none. A new route replaces the source's old one and lets go of
what the source held. `unroute_source(source)` takes the route off. `routed_action(source, action)`
returns where an action from a source goes.

`game/plugins/split_screen/` routes this way. The second player's controller gives the copies
(`mirrors`) but not the actions that they copy. The first player's controllers give no copies.

## Players and binding pages

`set_player_label(player, label, info.id)` names a player. The core reads only player 1's label.
With it, the first player's Controls page is "<label> controls" in place of "Keys and buttons", and
clash messages use the name. An action with `mirrors` is not on the first player's page. Another player's page edits it.

A plugin can show its own bindings pages. Add a Controls page entry ([menus.md](menus.md)) whose `run`
awaits `menu.edit(source)`. The source extends `BindingSource` and must have each of these methods:

| Method | What it does |
|---|---|
| `bound(action) -> Array` | Returns the action's bindings, in the order shown |
| `name(binding) -> String` | Returns a binding as the pages show it |
| `add(action, binding)`, `remove(action, binding)` | Changes a binding |
| `reset_all()` | Puts every action back to its defaults |
| `capture(menu, action) -> String` | Awaited. Returns the binding pressed, or "" for Esc or no press in time |

Set `title`, and set `player` to 1, 2 or 0 for none. The pages show that player's settings entries
after the groups.

`BindingSource` declares these methods with defaults. Override the ones you need:

| Method | What it does | Default |
|---|---|---|
| `actions_in(group) -> PackedStringArray` | Returns the group's actions on these pages | Every action of the group in `input` |
| `real(action) -> String` | Returns the action whose bindings the entry edits, for pages whose entries stand for other actions | `action` |
| `clashes_on(a, b, binding) -> bool` | Says whether two actions read at the same time clash on a binding | `clashes(a, b)` |
| `clashes(a, b) -> bool` | Says whether two actions clash on any binding | true |
| `reset_actions(actions)` | Puts some actions back to their defaults | Nothing |

Two variables go with them. `input` is the `InputRouter` that `actions_in` lists, and `edit` sets
it when it is null. `inner` is the source that keeps the bindings `real` names, and the clash
checks look there. Null means the source itself.

`game/plugins/split_screen/p2_bindings.gd` is a complete binding source.

## Game controllers

`game.controllers` (`Controllers`) feeds the actions from connected game controllers. It is null in a
scripted launch, so check it before use. Bindings are by button place, so one table serves every
controller. A plugin action's `pad` names are its defaults until the player changes them.

- `stick(action, dead_zone) -> [found, value]` reads the sticks and triggers bound to `action`:
  `"<axis>+"` and `"<axis>-"` bindings, `"lefttrigger"` and `"righttrigger"`. It takes the one that
  moved furthest, and gives -1 to 1 past the dead zone. A trigger gives 0 to 1. It leaves out
  controllers whose `action` is routed away to another player.
- `rumble(weak, strong, seconds, device := -1)` and `stop_rumble(device := -1)` drive the motors.
  `weak` is the high-frequency motor and `strong` the low one, each 0 to 1. Give the values that
  feel right on a PS4 controller. The game changes the values for a controller that has a `rumble`
  entry in `game/input/controllers.json`, so that it feels close to the PS4. Device -1 is the
  controller used last, and `player_devices()` lists player 1's controllers. Nothing happens while
  the Controls page's Rumble is off. The game rumbles
  the player's controllers when the player's car scrapes a wall, lands hard, skids, or drives fast
  on dirt or grass. A skid rumbles differently on road, dirt, ice, and grass. These rumbles are
  pulses of 0.1 seconds that the game starts again each tick. A pulse replaces any rumble that a
  plugin started on the same controller. The game also rumbles the controllers when the player
  crashes, lands in water, or finishes. Nothing rumbles in a replay. The game skips a controller
  routed away to another player. A plugin that adds a second player rumbles that
  player's controller itself, with `Controllers.car_rumble(car, off, state)`, the same rule for any
  car. `off` lists the `RUMBLE_KINDS` that it leaves out. `state` is a
  `Controllers.new_car_rumble_state()` that the plugin keeps for that car between ticks. A pulse
  lasts `Controllers.CAR_PULSE` seconds. At a crash, a splash or the finish, `END_RUMBLE[kind]`
  (`[weak, strong, seconds]`) plays, with `kind` from `END_KINDS`. `ControlsMenu.rumble_sample(kind)`
  gives the sample that a Controls page plays for a kind, and `ControlsMenu.DEFAULT_SAMPLE` one for
  a kind without its own. The same object is the service `"controller.rumble"`, so a plugin
  without the `controllers` feature can use it when it is there:

  ```gdscript
  var rumble: Variant = service("controller.rumble")
  if rumble != null:
  	rumble.rumble(0.8, 0.2, 0.15)
  ```

- `set_light(device, colour, info.id)` sets a controller's light colour for races and the car menus.
  A null colour gives the light back. Without a plugin's colour, a light shows its player's car
  colour in a race, which `car_light(car_id, paint)` returns. While `picking` holds
  `[car_id, paint]`, the lights show that car. The car menu sets `picking` for the player's car and
  `picking_opponent` for the opponent's, and clears each with `[]`. A car menu of your own sets them
  the same way. In the other menus and when the game closes, each light shows SDL's standard colour
  for the controller's player slot (Godot cannot read the colour from the pad).
- `set_device_rumble(device, on, info.id)` switches one controller's rumble on or off over the
  Controls page's **Rumble**. A null `on` gives the controller back to **Rumble**. Switching it off
  stops the rumble that plays. `rumble_on_for(device)` tells whether a controller rumbles. A plugin
  that adds a second player switches that player's controller with its own setting, and
  **Rumble** is then the first player's. With a label for player 1, the Controls page shows
  **Rumble** under that player's name. **Rumble** opens a page that switches all rumble, and each
  of the game's own kinds in `RUMBLE_KINDS`, on or off. `rumble_off` holds the kinds switched off,
  and `set_rumble_kind(kind, on)` sets one. A plugin's own rumbles follow only the switch for all.
- `seat_devices(seat)` lists the connected controllers of seat 0 (player 1) or seat 1. Seat 1's are
  those whose `race_accelerate` is routed to another action (`route_source`). `player_devices()` is
  built on it. `game/plugins/boost/` rumbles each seat's controllers with it.
- `devices()` lists the connected controllers, and `last_device` is the one used last. `capturing` is
  true while the Controls pages wait for a button. Leave the input alone then.

Stop a rumble that your plugin started in `_plugin_unloading`. Lights and rumble switches set with
an owner go back without your help.
