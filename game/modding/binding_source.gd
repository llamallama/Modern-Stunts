@abstract
class_name BindingSource
extends RefCounted
## One device kind's bindings, paged by ControlsMenu.edit ("controls_menu").
## A plugin's source must implement every method below, or it does not load.

## The pages' title.
var title := ""
## The pages' player (1 or 2; 0 none): Menus.controls' entries with that
## "player" are shown after the groups.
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


## The binding pressed for `action` (awaited; "" for Esc or none in time).
@abstract func capture(menu: ControlsMenu, action: String) -> String
