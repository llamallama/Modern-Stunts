@abstract
class_name BindingSource
extends RefCounted
## What ControlsMenu.edit pages through (feature "controls_menu"): one device kind's bindings of the
## game's actions, kept by what gives it (the keyboard's KeyBindings, the controllers' PadBindings, a plugin's own). A plugin's
## source extends this and has every method below, or it does not load. No flags or env vars.

## The pages' title.
var title := ""
## The player whose pages these are (1 or 2; 0 none): that player's settings (Menus.controls' entries
## with their "player") are shown after the groups.
var player := 0


## The bindings of `action`, in the order shown.
@abstract func bound(action: String) -> Array


## `binding` as the pages show it.
@abstract func name(binding: String) -> String


## `binding` added to `action` (nothing when it has it).
@abstract func add(action: String, binding: String) -> void


## `binding` taken off `action` (nothing when it does not have it).
@abstract func remove(action: String, binding: String) -> void


## Every action's bindings back to the source's defaults.
@abstract func reset_all() -> void


## The binding pressed for `action` on `menu` (awaited; "" for Esc or none in time).
@abstract func capture(menu: ControlsMenu, action: String) -> String
