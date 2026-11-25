@abstract
class_name BindingSource
extends RefCounted
## Bindings that ControlsMenu.edit pages ("controls_menu"), such as a player's.
## A source must implement each @abstract method; the others have defaults.

## The pages' title.
var title := ""
## The pages' player (1 or 2; 0 none): Menus.controls' entries with that
## "player" are shown after the groups.
var player := 0
## The router whose groups actions_in lists; ControlsMenu.edit sets it if null.
var input: InputRouter
## The source keeping real()'s bindings, for the clash checks; null for self.
var inner: BindingSource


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


## The group's actions these pages list (by default all of them).
func actions_in(group: String) -> PackedStringArray:
	return input.actions_in(group)


## The action whose bindings `action`'s entry edits, in `inner` (by default
## `action` itself): for pages whose entries stand for other actions.
func real(action: String) -> String:
	return action


## Whether `a` and `b`, read at once, clash on `binding` (by default clashes).
func clashes_on(a: String, b: String, _binding: String) -> bool:
	return clashes(a, b)


## Whether `a` and `b`, read at once, clash on any binding (by default true).
func clashes(_a: String, _b: String) -> bool:
	return true


## The actions in `actions` back to the source's defaults (by default none).
func reset_actions(_actions: PackedStringArray) -> void:
	pass
