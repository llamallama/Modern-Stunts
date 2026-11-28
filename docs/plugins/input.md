Covers: game/modding/api/input_api.gd, game/modding/api/input_feed_api.gd, game/modding/api/sim_view.gd (held, tick_value), game/input/input_router.gd, game/input/controllers.gd, game/modding/binding_source.gd, game/menu/controls_menu.gd (edit)

# Input and controllers

All input in the game goes through named actions. Keys, mouse buttons, game controllers and plugins
all hold or press actions. The menus get the original's key codes from the actions, and the race
gets the original's input byte. With the default bindings and no plugin, every key gives what the
original's keyboard gives.

Your plugin reaches input through its `input` group. Switching the plugin off removes its actions,
tick values, routes and Controls label. It also stops the rumble it started, and gives back the
controllers' lights, rumble switches and car rumbles.

[input-actions.md](input-actions.md) lists the core's actions, their groups and their default keys.
`docs/plugin_examples/input/` adds a horn on its own action.

## Adding an action

Add actions in `_plugin_loaded`, before the menus and the controllers read them:

```gdscript
# docs/plugin_examples/input/main.gd
if not input.add_action("horn.honk", {"label": "Horn", "keys": ["H"], "pad": ["face_left"], "cosmetic": true}):
	fail("the action horn.honk is taken")
	return
```

Name the action `"<plugin id>.<name>"`. The spec has these keys:

| Key | Value |
|---|---|
| `label` | The name on the Controls pages |
| `keys` | The default keys, as Godot names them: `"H"`, `"Shift+F1"`, `"Kp Enter"` or `"mouse:left"`. May be empty |
| `group` | Default `"plugin"`, the Controls pages' Plugins group |
| `code` | Makes the action work in the menus. A BIOS key code, or a code from 0x10000 up. A key bound to the action gives the menus this code. The menus look up group `"plugin"` after their own groups |
| `cosmetic` | True for an action that changes nothing in the race, such as a horn. It gets no per-tick bit and is never recorded |
| `pad` | Default controller buttons by place, such as `"face_top"`, `"dpad_up"` or `"left_stick_left"` ([input-actions.md](input-actions.md#controller-buttons)) |
| `mirrors` | The action that this one is another player's copy of, such as `"race_accelerate"`. It shows on that player's page, and the game reads it where it reads that action |

`add_action` refuses an empty or taken id, and an action that needs a plugin bit when none is free.
`input.spec_of(action_id)` gives an action's spec back, the core's actions too.
`input.actions_in(group)` lists a group's actions in order, and `actions_in("")` every action.
`input.revision()` grows whenever an action is added or removed, so a plugin that keeps a list built
from them knows when to build it again.

The player rebinds the action on **Options** > **Controls**. The bindings are saved in `settings.cfg`
and come back with the plugin.

## Reading actions

- `input.held(action_id)` is true while a key, a mouse button or a device holds the action.
- The `action_pressed` and `action_released` hooks run once a frame for each action that changed,
  the core's and the plugins'. They get the action's id.
- While a text box takes typing (`text_entry`, a dialog's name box), no action is pressed or
  released. The keys reach only the box, and `held` stays true for a key held down.

These are for the view and the menus. Race code never reads them
([below](#actions-in-the-race)).

## Actions in the race

Each action that `add_action` adds gets a per-tick bit, unless it is cosmetic. All plugins' actions
and tick values share 63 bits. Each tick, the race records the plugin actions held at that time. The
`.RPX` sidecar keeps them beside the `.RPL`, and a replay plays them back.

Race code reads the recorded bit, never the key, through `sim.held`:

```gdscript
# game/plugins/boost/main.gd, shortened
if not sim.held(P2_ACTION if seat == 1 else ACTION):
	return
```

`sim.held(action_id)` is true when the plugin's own action was held in this tick. It is false for an
action that the plugin did not add, or one that records no bit.

An action keeps its bit while its plugin is on. When the plugin is switched off, its bits are free
for the next `add_action`, and the other actions keep their bits. A replay maps its recorded bits to
this launch's bits by the actions' names.

## Tick values

A tick value is a number recorded each tick, such as a stick's position. It takes several plugin
bits:

```gdscript
# game/plugins/analog_controls/main.gd, shortened
func _plugin_loaded() -> void:
	input.add_tick_value("analog_controls.steer", 8)

func _input_frame(_feed: InputFeedApi, _delta: float) -> void:
	input.set_tick_value("analog_controls.steer", steer)

# in race code, from the tick's recorded bits
var raw := sim.tick_value("analog_controls.steer")
```

- `add_tick_value(value_id, width)` takes `width` bits, from 1 to 32. The sidecar names them
  `"<value_id>#<bit>"`. It refuses an empty or taken id, a bad width, and too few free bits.
- `set_tick_value(value_id, value)` sets an unsigned number for the ticks from now on, masked to the
  width. It refuses a value that the plugin did not add.
- `sim.tick_value(value_id)` reads the plugin's number in this tick, 0 when it has none.

## The race's input byte

The `race_input` filter, `func _race_input(keys: int, sim: SimView) -> int`, gets the player's input
byte for each tick and returns it. The bits are 1 accelerate, 2 brake, 4 right, 8 left, 0x10 shift up
and 0x20 shift down. `sim` gives this tick's recorded values: `sim.held`, `sim.tick_value` and
`sim.tick()`.

A filter that returns the byte unchanged changes nothing. A filter that returns another byte keeps
the launch's races out of the high scores. It does not make a race plugin.

## Devices

A plugin can act as a device. The `input_frame` hook, `func _input_frame(feed: InputFeedApi, delta:
float) -> void`, runs each frame, before the menus and the race read input. Its `feed` holds and
presses actions, and does nothing once the call returns.

```gdscript
## Holds action `action_id` for source `source` until let go; false for an
## unknown action.
func set_held(source: String, action_id: String, on: bool) -> bool

## Presses action `action_id` once; false for an unknown action.
func press(action_id: String) -> bool

## Moves the mouse pointer by `by` original pixels.
func move_pointer(by: Vector2) -> void
```

A source is a name such as `"joy0"` or the plugin's id. In the menus, a press of an action with a
`code` puts that code into the key queue.

## Routing a device

`input.set_route(source, map)` sends what a source holds and presses to other actions. `map` is
`{action_id: other action_id}`, with `""` for none. A new route replaces your old one for that
source and lets go of what the source held. `set_route(source, {})` takes the route off. A
controller's source is `"joy"` and its device number, such as `"joy1"`. The keyboard cannot be
routed, and a source that another plugin routes is refused.

`game/plugins/split_screen/` routes this way. The second player's controller gives the copies
(`mirrors`) but not the actions that they copy. The first player's controllers give no copies.

## Seats and binding pages

`input.set_controls_label(label)` names seat 0 on the Controls pages, and `""` gives back the
default. With a label, seat 0's Controls page is "<label> controls" in place of "Keys and buttons",
and clash messages use the name. Only one plugin holds the label at a time. An action with `mirrors`
is not on seat 0's page. Another seat's page edits it.

### A Controls page of your own

Add a Controls entry ([menus.md](menus.md#controls)) whose `run` awaits `menu.edit(source)`. The
source extends `BindingSource`. `input.bindings()` gives the bindings of every action, a source that
your own can keep as its `inner`. A source must have each of these methods:

| Method | What it does |
|---|---|
| `bound(action) -> Array` | Returns the action's bindings, in the order shown |
| `name(binding) -> String` | Returns a binding as the pages show it |
| `add(action, binding)`, `remove(action, binding)` | Changes a binding |
| `reset_all()` | Puts every action back to its defaults |
| `capture(menu, action) -> String` | Awaited. Returns the binding pressed, or "" for Esc or no press in time |

Set `title`, and set `seat` to 0, 1, or -1 for none. The pages show that seat's Controls entries
after the groups.

`BindingSource` declares these methods with defaults. Override the ones you need:

| Method | What it does | Default |
|---|---|---|
| `actions_in(group) -> PackedStringArray` | Returns the group's actions on these pages | Every action of the group |
| `real(action) -> String` | Returns the action whose bindings the entry edits, for pages whose entries stand for other actions | `action` |
| `clashes_on(a, b, binding) -> bool` | Says whether two actions read at the same time clash on a binding | `clashes(a, b)` |
| `clashes(a, b) -> bool` | Says whether two actions clash on any binding | true |
| `reset_actions(actions)` | Puts some actions back to their defaults | Nothing |

`inner` is the source that keeps the bindings that `real` names, and the clash checks look there.
Null means the source itself. `edit` sets the `input` variable, which the default `actions_in`
reads; a source that overrides `actions_in` can list with `input.actions_in` of its plugin instead.

`game/plugins/split_screen/p2_bindings.gd` is a complete binding source.

## Game controllers

The game feeds actions from connected game controllers. Bindings are by button place, so one table
serves every controller. A plugin action's `pad` names are its defaults until the player changes
them. In a scripted launch there are no controllers, and the calls below give their empty answers.

- `input.controllers(seat)` lists the connected controllers of seat 0 or 1, or of every seat for -1.
  Seat 1's are those whose `race_accelerate` is routed to another action.
- `input.has_stick(action_id)` tells whether a stick or trigger bound to the action gives a reading:
  `"<axis>+"` and `"<axis>-"` bindings, `"lefttrigger"` and `"righttrigger"`.
  `input.stick(action_id, dead_zone)` gives that reading past the dead zone, -1 to 1. It takes the
  one that moved furthest, and a trigger gives 0 to 1. It leaves out controllers whose action is
  routed away to another seat.
- `input.capturing()` is true while a Controls page waits for a button. Leave the input alone then.

### Rumble

`input.rumble(device, weak, strong, seconds)` and `input.stop_rumble(device)` drive the motors.
`weak` is the high-frequency motor and `strong` the low one, each 0 to 1. Device -1 is the
controller used last. Give the values that feel right on a PS4 controller. The game changes the
values for a controller that has a `rumble` entry in `game/input/controllers.json`, so that it feels
close to the PS4. Nothing happens while the Controls page's **Rumble** is off.

The game rumbles seat 0's controllers when the player's car scrapes a wall, lands hard, skids, or
drives fast on dirt or grass. A skid rumbles differently on road, dirt, ice, and grass. These rumbles
are pulses of 0.1 seconds that the game starts again each tick, and a pulse replaces any rumble that
a plugin started on the same controller. The game also rumbles at a crash, a landing in water, and
the finish. Nothing rumbles in a replay, and the game skips a controller routed away to another
seat.

A plugin that adds a second player gives that player's controller the same rumbles with
`input.set_car_rumble(device, car, off)`. `car` is the car the controller rumbles for, and -1 lets
go. `off` lists the `Controllers.RUMBLE_KINDS` that it leaves out. Only one plugin holds a device's
car rumble at a time. `ControlsMenu.rumble_sample(kind)` gives the sample that a Controls page plays
for a kind, and `ControlsMenu.DEFAULT_SAMPLE` one for a kind without its own.

`input.set_device_rumble(device, on)` switches one controller's rumble on or off over the Controls
page's **Rumble**, and null gives the controller back to **Rumble**. Switching it off stops the
rumble that plays. A plugin that adds a second player switches that player's controller with its own
setting, and **Rumble** is then seat 0's. **Rumble** opens a page that switches all rumble, and
each of the game's own kinds, on or off. A plugin's own rumbles follow only the switch for all.

### Lights

`input.set_light(device, color)` sets a controller's light for races and the car menus, and null
gives the light back. Without a plugin's color, a light shows its player's car color in a race,
which `input.car_light(car_id, paint)` returns. In the other menus and when the game closes, each
light shows SDL's standard color for the controller's player slot (Godot cannot read the color from
the pad).

`set_light` and `set_device_rumble` keep their value for a controller that connects later.
