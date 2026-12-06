Covers: game/modding/api/input_api.gd, game/modding/api/input_feed_api.gd, game/modding/api/sim_view.gd (held, tick_value), game/input/input_router.gd, game/input/controllers.gd, game/modding/binding_source.gd, game/menu/controls_menu.gd (edit)

# Input and controllers

All input in the game goes through named actions. Keys, mouse buttons, game controllers, and
plugins all hold or press actions. The menus get the original's key codes from the actions. The race
gets the original's input byte from them. With the default bindings and no plugin, every key gives
what the original's keyboard gives.

Your plugin reaches input through its `input` group.
[stunts-plugin.md](stunts-plugin.md#input-inputapi) lists every call.

Switching the plugin off undoes what it set:

- Its actions, tick values, routes, and Controls label go.
- The rumble it started stops.
- The controllers get back their lights, rumble switches, and car rumbles.

[input-actions.md](input-actions.md) lists the core's actions, their groups, and their default keys.
`docs/plugin_examples/input/` adds a horn on its own action.

## Adding an action

Add actions in `_plugin_loaded`, before the menus and the controllers read them:

```gdscript
# docs/plugin_examples/input/main.gd
if not input.add_action("horn.honk", {"label": "Horn", "keys": ["G"], "pad": ["face_left"], "cosmetic": true}):
	fail("the action horn.honk is taken")
	return
```

Name the action `"<plugin id>.<name>"`.

### Spec keys

The spec takes these keys:

| Key | Value |
|---|---|
| `label` | The name on the Controls pages. |
| `keys` | The default keys, as Godot names them: `"H"`, `"Shift+F1"`, `"Kp Enter"`, or `"mouse:left"`. The list may be empty. |
| `group` | The Controls pages' group. Default `"plugin"`, the Plugins group. |
| `code` | The code that the menus get from the action. Without it, the action does nothing in the menus. See [Menu codes](#menu-codes). |
| `cosmetic` | True for an action that changes nothing in the race, such as a horn. It gets no per-tick bit, and replays never record it. |
| `pad` | The default controller buttons, by place, such as `"face_top"`, `"dpad_up"`, or `"left_stick_left"` ([input-actions.md](input-actions.md#controller-buttons)). |
| `mirrors` | The action that this one is another player's copy of, such as `"race_accelerate"`. See [Seats and binding pages](#seats-and-binding-pages). |
| `read_in` | The contexts in which the plugin reads the action: `"race"`, `"replay panel"`, `"menus"`, or `"track editor"`. The default is all four. The game leaves out an unknown name, and uses the default when no valid name is left. A mirror is read where its action is. The Controls pages warn about a shared key only when both actions are read in the same context. |

### Menu codes

A `code` is a BIOS key code, or one of the game's own codes from 0x10000 up. The track editor's
scroll bar uses 0x10000 to 0x10003, so start a new code at 0x10004.

A key bound to the action gives the menus this code. The menus look the key up in their own groups
first, then in group `"plugin"`.

### Other calls

| Call | What it does |
|---|---|
| `input.spec_of(action_id)` | Returns an action's spec. It also works for the core's actions. |
| `input.actions_in(group)` | Lists a group's actions in order. `actions_in("")` lists every action. |
| `input.revision()` | Returns a number that grows whenever an action is added or removed. A plugin that keeps a list built from the actions rebuilds it when the number changes. |

`add_action` refuses an empty or taken id. It also refuses an action that needs a plugin bit when
none is free.

The player rebinds the action on **Options** > **Controls**. The game saves the bindings in
`settings.cfg`. They come back with the plugin.

## Reading actions

| Way to read | What it gives |
|---|---|
| `input.held(action_id)` | True while a key, a mouse button, or a device holds the action. |
| The `action_pressed` and `action_released` hooks | The id of each action that changed this frame, the core's and the plugins'. Each hook runs once a frame for each such action. |

While a text box takes typing, no action is pressed or released. A dialog's name box is such a box
(`InputRouter.text_entry`). The keys reach only the box. `held` stays true for a key held down.

These ways to read are for the view and the menus. Race code never reads them
([Actions in the race](#actions-in-the-race)).

## Actions in the race

Each action that `add_action` adds gets a per-tick bit, unless it is cosmetic. All plugins' actions
and tick values share 63 bits.

Each tick, the race records the plugin actions held at that time. A replay saved with race plugins
keeps them in its `.RPX` sidecar beside the `.RPL`. The replay plays them back.

Race code reads the recorded bit, never the key, through `sim.held`:

```gdscript
# game/plugins/boost/main.gd, shortened
if not sim.held(P2_ACTION if seat == 1 else ACTION):
	return
```

`sim.held(action_id)` is true when the plugin's own action was held in this tick. It is false for an
action that the plugin did not add. It is also false for an action that records no bit.

An action keeps its bit while its plugin is on. When the plugin is switched off, its bits are free
for the next `add_action`. The other actions keep their bits. A replay maps its recorded bits to this
launch's bits by the actions' names.

## Tick values

A tick value is a number that the race records each tick, such as a stick's position. It takes
several plugin bits:

```gdscript
# game/plugins/analog_controls/main.gd, shortened
func _plugin_loaded() -> void:
	input.add_tick_value("analog_controls.steer", 8)

func _input_frame(_feed: InputFeedApi, _delta: float) -> void:
	input.set_tick_value("analog_controls.steer", steer)

# in race code, from the tick's recorded bits
var raw := sim.tick_value("analog_controls.steer")
```

| Call | What it does |
|---|---|
| `input.add_tick_value(value_id, width)` | Takes `width` bits, from 1 to 32. The sidecar names them `"<value_id>#<bit>"`. It refuses an empty or taken id, a bad width, and a width larger than the free bits. |
| `input.set_tick_value(value_id, value)` | Sets an unsigned number for the ticks from now on, masked to the width. It refuses a value that the plugin did not add. |
| `sim.tick_value(value_id)` | Reads the plugin's number in this tick. It is 0 when there is none. |

## The race's input byte

The `race_input` filter, `func _race_input(keys: int, sim: SimView) -> int`, gets the player's input
byte for each tick and returns it. `sim` gives this tick's recorded values through `sim.held`,
`sim.tick_value`, and `sim.tick()`.

| Bit | Input |
|---|---|
| 0x01 | Accelerate |
| 0x02 | Brake |
| 0x04 | Steer right |
| 0x08 | Steer left |
| 0x10 | Shift up |
| 0x20 | Shift down |

A filter that returns the byte unchanged changes nothing. A filter that returns another byte sends
race times to the `.HIX` until every plugin that joined `race_input` is switched off. The
filter does not make a race plugin.

## Devices

A plugin can act as a device. The `input_frame` hook, `func _input_frame(feed: InputFeedApi, delta:
float) -> void`, runs each frame, before the menus and the race read input. Its `feed` holds and
presses actions. The feed does nothing once the hook's call returns.

```gdscript
## Holds (`on`) or lets go of action `action_id` for source `source`. False
## for an unknown action.
func set_held(source: String, action_id: String, on: bool) -> bool

## Presses action `action_id` once. False for an unknown action.
func press(action_id: String) -> bool

## Moves the mouse pointer by `by` original pixels.
func move_pointer(by: Vector2) -> void
```

A source is a name, such as `"joy0"` or the plugin's id. In the menus, a press of an action with a
`code` puts that code into the key queue. Only two kinds of action count: the plugins' own
actions, and the actions in the groups that the screen reads. Those groups are `menu`, plus
`editor` in the track editor, and `camera` and `replay` on the replay panel. Other actions, such
as `race_escape`, give the menus nothing.

## Routing a device

`input.set_route(source, map)` sends what a source holds and presses to other actions. These rules
apply:

- `map` is `{action_id: other action_id}`, with `""` for none.
- A new route replaces your old route for that source. The new route lets go of what the source held.
- `set_route(source, {})` takes the route off.
- A controller's source is `"joy"` and its device number, such as `"joy1"`.
- The keyboard cannot be routed.
- A source that another plugin routes is refused.

`game/plugins/split_screen/` routes the controllers. The second player's controller gives the copies
(`mirrors`) but not the actions that they copy. The first player's controllers give no copies.

## Seats and binding pages

`input.set_controls_label(label)` names seat 0 on the Controls pages. `""` gives back the default.
With a label, seat 0's page is "<label> controls" in place of "Keys and buttons". The clash messages
use the label too. Only one plugin holds the label at a time.

An action with `mirrors` is another player's copy. The game treats it this way:

- Seat 0's page leaves the copy out. The other seat's page, which the plugin makes, edits the copy.
- The clash checks count the copy as read wherever the action that it copies is read.
- The game does not read the copy in the race. The plugin reads the copy.

### A Controls page of your own

Add a Controls entry ([menus.md](menus.md#controls)) whose `run` awaits `menu.edit(source)`. The
source extends `BindingSource`. `input.bindings()` returns the bindings of every action as a source.
Your own source can keep that source as its `inner`.

A source must have each of these methods:

| Method | What it does |
|---|---|
| `bound(action) -> Array` | Returns the action's bindings, in the order shown. |
| `name(binding) -> String` | Returns a binding as the pages show it. |
| `add(action, binding)`, `remove(action, binding)` | Changes a binding. |
| `reset_all()` | Puts every action back to its defaults. |
| `capture(menu, action) -> String` | Awaited. Returns the binding pressed, or "" for Esc or no press in time. |

`BindingSource` gives these methods defaults. Override the ones you need:

| Method | What it does | Default |
|---|---|---|
| `actions_in(group) -> PackedStringArray` | Returns the group's actions on these pages. | Every action of the group |
| `real(action) -> String` | Returns the action whose bindings the entry edits, for pages whose entries stand for other actions. | `action` |
| `clashes_on(a, b, binding) -> bool` | Says whether two actions read at the same time clash on a binding. | `clashes(a, b)` |
| `clashes(a, b) -> bool` | Says whether two actions clash on any binding. | true |
| `reset_actions(actions)` | Puts some actions back to their defaults. | Nothing |

Set these variables:

| Variable | Value |
|---|---|
| `title` | The pages' title |
| `seat` | 0 or 1, or -1 for none. The pages show that seat's Controls entries after the groups. |
| `inner` | The source that keeps the bindings that `real` names. The clash checks look there. Null means the source itself. |

`edit` sets the source's `input` variable when the variable is null. The default `actions_in`
reads `input`. A source that
overrides `actions_in` can list with its plugin's `input.actions_in` instead.

`game/plugins/split_screen/p2_bindings.gd` is a complete binding source.

## Game controllers

The game feeds actions from connected game controllers. Bindings are by button place, so one table
serves every controller. A plugin action's `pad` names are its defaults until the player changes
them. A scripted launch has no controllers. Then the calls in this section give their empty answers.

| Call | What it does |
|---|---|
| `input.controllers(seat)` | Lists the connected controllers of seat 0 or 1, or of every seat for -1. Seat 1's controllers are those whose `race_accelerate` is routed away. |
| `input.has_stick(action_id)` | Tells whether a stick or trigger bound to the action gives a reading. These are the `"<axis>+"` and `"<axis>-"` bindings, `"lefttrigger"`, and `"righttrigger"`. |
| `input.stick(action_id, dead_zone)` | Returns that reading past the dead zone, -1 to 1. A trigger gives 0 to 1. It takes the stick or trigger that moved furthest. It leaves out a controller whose action is routed away to another seat. |
| `input.capturing()` | True while a Controls page waits for a button. Leave the input alone then. |

### Rumble

`input.rumble(device, weak, strong, seconds)` and `input.stop_rumble(device)` drive the motors.
These rules apply:

- `weak` is the high-frequency motor and `strong` the low one, each 0 to 1.
- Device -1 is the controller used last.
- Give the values for a PS4 controller. A controller with a `rumble` entry in
  `game/input/controllers.json` gets them changed for its motors.
- Nothing happens while the Controls page's **Rumble** is off.
- On a handheld with `--rumble-fd`, a rumble for player 1's controller also pulses the built-in motor.

The game rumbles seat 0's controllers for these kinds (`Controllers.RUMBLE_KINDS`):

| Kind | When |
|---|---|
| `wall` | The player's car scrapes a wall. |
| `landing` | The car lands hard. |
| `skid` | The car skids. It rumbles differently on road, dirt, ice, and grass. |
| `ground` | The car drives fast on dirt or grass. |
| `crash` | The car crashes. |
| `water` | The car lands in water. |
| `finish` | The car finishes. |

The kinds `wall`, `landing`, `skid`, and `ground` are pulses of 0.1 seconds. The game starts them
again each tick. A pulse replaces any
rumble that a plugin started on the same controller. Nothing rumbles in a replay. The game skips a
controller that is routed away to another seat.

A plugin that adds a second player gives that player's controller the same rumbles with
`input.set_car_rumble(device, car, off)`. Its arguments and rules are these:

- `car` is the car that the controller rumbles for. -1 lets go.
- `off` lists the kinds that the controller leaves out.
- Only one plugin holds a device's car rumble at a time.

`ControlsMenu.rumble_sample(kind)` returns the sample that a Controls page plays for a kind.
`ControlsMenu.DEFAULT_SAMPLE` is the sample for a kind without its own.

`input.set_device_rumble(device, on)` switches one controller's rumble on or off. It overrides the
Controls page's **Rumble**. Null gives the controller back to **Rumble**. Switching the rumble off
stops the rumble that plays. A plugin that adds a second player switches that player's controller with its own
setting. **Rumble** then applies to seat 0.

**Rumble** opens a page with a switch for all rumble and a switch for each kind. A plugin's own
rumbles follow only the switch for all.

### Lights

`input.set_light(device, color)` sets a controller's light for races and the car menus. Null gives
the light back to the game.

Without a plugin's color, the lights show these colors:

| Where | Color |
|---|---|
| A race | The player's car color, which `input.car_light(car_id, paint)` returns |
| The car menu, while it shows the player's car | That car's color |
| The other menus, and the moment the game closes | SDL's standard color for the controller's player slot. Godot cannot read the color from the controller. |

`set_light` and `set_device_rumble` keep their value for a controller that connects later.
