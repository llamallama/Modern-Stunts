Covers: game/input/input_router.gd, game/input/controllers.gd, game/modding/binding_source.gd, game/menu/controls_menu.gd (binding sources)

# Input and controllers

All input in the game goes through named actions (`InputRouter`, `game.input`): keys, mouse buttons,
game controllers and plugins all hold or press actions. The menus get the original's key codes from
them, and the race gets the original's input byte. With the default bindings and no plugin, every key
gives exactly what the original's keyboard gives.

The core's actions, their groups and default keys are on [input-actions.md](input-actions.md).

## Adding an action

Add actions in `_plugin_loaded`, before the menus and the controllers read them:

```gdscript
# docs/plugin_examples/horn/main.gd
if not game.input.add_action("horn.honk", {"label": "Horn", "keys": ["H"]}):
	fail("the action horn.honk is taken")
	return
_bit = game.input.plugin_bit("horn.honk")
```

Name it `"<plugin id>.<name>"`. The spec:

| Key | Meaning |
|---|---|
| `label` | Shown on the Controls pages |
| `keys` | Default keys, as Godot names them (`"H"`, `"Shift+F1"`, `"Kp Enter"`, `"mouse:left"`); may be empty |
| `group` | Default `"plugin"` (the Controls pages' Plugins group) |
| `code` | Makes it pressable in the menus: a BIOS key code, or one from `InputRouter.BIOS_END` up. A key bound to it gives the menus this code; group `"plugin"` is looked up after the menu's own groups |
| `cosmetic` | true: it changes nothing in the race (a horn). It gets no per-tick bit and is never recorded |
| `pad` | Default controller buttons by place (`"face_top"`, `"dpad_up"`, `"left_stick_left"` ...; [input-actions.md](input-actions.md#controller-buttons)) |
| `mirrors` | The action this one is another player's copy of (`"race_accelerate"`): shown on that player's page, read where that action is |
| `owner` | The plugin it belongs to (default the plugin whose code runs) |

It returns false, with a warning, when the name is taken or empty, or when no plugin bit is free. The
player rebinds it on Options → Controls; the bindings are saved in `settings.cfg` and come back with
the plugin.

## Reading actions

- `game.input.held(action)`: held now, by a key, a mouse button or a device.
- `just_pressed(action)`, `just_released(action)`: changed this frame.
- The `action_pressed` and `action_released` hooks (CALL) run once a frame for every action that
  changed, the core's and the plugins'.

These are for the view and the menus. The race must never read them ([below](#actions-in-the-race)).

## Actions in the race

Every action `add_action` adds that is not cosmetic gets a per-tick bit: `game.input.plugin_bit(action)`
gives its number. There are 63 bits (`InputRouter.PLUGIN_BITS`) for all plugins' actions and tick
values together. Each tick, the race takes the plugin actions held then as `race.state.plugin_bits`,
the `.RPX` sidecar records them beside the `.RPL`, and a replay plays them back. Sim code reads the
bit, never the key:

```gdscript
# game/plugins/boost/main.gd
func _held(car: CarSim, action: String) -> bool:
	var bit: int = game.input.plugin_bit(action)
	return bit >= 0 and (car.state.plugin_bits >> bit) & 1 != 0
```

A bit stays the action's while the plugin is on; switched off, its bits are free for the next
`add_action`, and the other actions keep theirs. A replay maps its recorded bits to this launch's by
the actions' names.

## Tick values

A number per tick, such as a stick's position, takes several bits:

```gdscript
# game/plugins/analog_steering/main.gd
game.input.add_tick_value(STEER_VALUE, STEER_BITS, info.id)          # in _plugin_loaded: 8 bits

func _input_frame(input: InputRouter, _delta: float) -> void:
	input.set_tick_value(STEER_VALUE, _stick_value(pads, "race_right", DEAD_ZONE))

# in the routine layer, from the tick's recorded bits
var raw := game.input.tick_value(value, STEER_BITS, car.state.plugin_bits)
```

`add_tick_value(name, width)` takes `width` (1-32) bits, named `"<name>#<bit>"` in the sidecar.
`set_tick_value` sets an unsigned number, masked to the width, for the ticks from now on.
`tick_value(name, width, bits)` reads it back.

## The race's input byte

`race_input` (FILTER, `func _race_input(input: int, tick: int) -> int`) gets the player's input byte
for each tick (1 accelerate, 2 brake, 4 right, 8 left, 0x10 shift up, 0x20 shift down) and returns it.
Returning it unchanged changes nothing (the horn example counts ticks there). Returning another byte
makes the whole launch count as one with a sim plugin: no high scores.

## Devices

A plugin can be a device: in the `input_frame` hook (CALL, each frame before the menus and the race
read input) it holds and presses actions.

- `set_held(action, source, on)`: `source` (such as `"joy0"` or the plugin's id) holds the action, or
  lets it go. `release_source(source)` lets go of everything.
- `press(action)` and `press_first(actions, source)`: a button's press. In the menus the first
  pressable action's code goes into the key queue; in a race the `device_pressed` signal fires for
  each.
- `move_pointer(by)`: moves the menus' mouse pointer by original pixels.

## Routing a device

`route_source(source, map, info.id)` sends what a source holds and presses to other actions:
`map` is `{action: other action}`, with `""` for none. `unroute_source(source)` takes the route off.
`routed_action(source, action)` says where an action from a source goes. `game/plugins/split_screen/`
gives the second player's controller only the copies of the race actions this way, and the first
player's controllers none of them.

## Players and binding pages

`set_player_label(player, label, info.id)` names a player on the Controls pages ("Player 1 controls").
Actions with `mirrors` make the Controls pages call the player's own page Player 1 controls and leave
the copies to the other player's page.

A plugin can show its own bindings pages: a Controls page entry ([menus.md](menus.md#controls-page-entries))
whose `run` awaits `menu.edit(source)`. The source extends `BindingSource` and has every method below:

| Method | What |
|---|---|
| `bound(action) -> Array` | The action's bindings, in the order shown |
| `name(binding) -> String` | A binding as the pages show it |
| `add(action, binding)`, `remove(action, binding)` | Change a binding |
| `reset_all()` | Every action back to its defaults |
| `capture(menu, action) -> String` | Awaited: the binding pressed, "" for Esc or none in time |

Set `title` and `player` (1, 2, or 0 for none: the player whose settings entries show after the
groups). Optional methods: `actions_in(group)`, `clashes_on(a, b, binding)` or `clashes(a, b)`,
`reset_actions(actions)`, and `real(action)` with an `inner` source, for pages whose entries stand for
other actions. `game/plugins/split_screen/p2_bindings.gd` is a complete one.

## Game controllers

`game.controllers` (`Controllers`) feeds the actions from connected game controllers. It is null in a
scripted launch: check before use. Bindings are by button place, so one table serves every controller;
a plugin action's `pad` names are its defaults until the player changes them.

- `stick(action, dead_zone) -> [found, value]`: the stick bound to `action` (its `"<axis>+"` binding)
  of the controller moved furthest, -1 to 1 past the dead zone. Controllers whose `action` is routed
  away (another player's) are left out.
- `rumble(weak, strong, seconds, device := -1)` and `stop_rumble(device := -1)`: device -1 is the
  controller used last. Nothing happens while the Controls page's Rumble is off. The same object is
  published as the service `"controller.rumble"`, so a plugin without the `controllers` feature can
  use it when it is there:

  ```gdscript
  var rumble: Variant = service("controller.rumble")
  if rumble != null:
  	rumble.rumble(0.8, 0.2, 0.15)
  ```

- `set_light(device, colour, info.id)`: a controller's light colour (null gives it back). By default
  each light shows its player's car colour; `car_light(car_id, paint)` gives that colour.
- `devices()`, `last_device`, `capturing` (true while the Controls pages wait for a button: leave the
  input alone then).

A rumble or light a plugin started is its own to stop in `_plugin_unloading`; lights set with an owner
go back on their own.
