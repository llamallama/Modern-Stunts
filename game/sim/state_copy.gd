class_name StateCopy
extends RefCounted
## The GAMESTATE copy update_gamestate keeps in cvxptr: the race objects' script
## variables minus EXCLUDED, the VM's state bytes and the plugins' state.

## Per class: the original's globals (or the port's own) that are not GAMESTATE.
const EXCLUDED := {
	"RaceState": ["fps", "intro_active", "intro_mirrored", "replaying", "follow_opponent", "sound_events", "stats", "race_over", "elapsed_time1", "eval_replay", "continued", "residue_grip", "residue_plane", "residue_opp", "plugins", "plugin_bits"],
	"CarSim": ["tick_hook", "tick_input", "automatic", "respawns", "is_opponent", "human", "opponent_sped0", "yaw", "plugins"],
	"TrackGuide": ["penalty_time", "show_penalty", "own_tile"],  # penalty_time, show_penalty_counter
	"CameraRig": ["mode", "dashboard_on", "path_height", "distance", "azimuth", "elevation", "vec1", "path_index"],
}
## The interpreter's state bytes (state.game_vec1 to state.field_45E).
const VM_FROM := "state.game_vec1"
const VM_TO := "state.field_45E"

var _objects: Array = []  # [object, {name: value}] in a fixed order
var _vm_bytes := PackedByteArray()


static func take(race: Race) -> StateCopy:
	var c := StateCopy.new()
	for o in _objects_of(race):
		c._objects.append([o, _vars(o)])
	if race.map != null:
		var at: int = BtoData.SYMBOLS[VM_FROM]
		race.map.vm.sync()
		c._vm_bytes = race.map.vm.mem.slice(at, BtoData.SYMBOLS[VM_TO] + 1)
	return c


## Puts the copy back into the same race's objects.
func restore(race: Race) -> void:
	for entry in _objects:
		var o: Object = entry[0]
		var values: Dictionary = entry[1]
		for name in values:
			o.set(name, _dup(values[name]))
	if race.map != null and not _vm_bytes.is_empty():
		var at: int = BtoData.SYMBOLS[VM_FROM]
		var vm := race.map.vm
		vm.write_bytes(at, _vm_bytes)
		vm.set_byte("state.game_inputmode", race.state.input_mode)
	if race.plugins != null:
		race.plugins.resync(race)


## The game frame the copy was taken at.
func game_frame() -> int:
	for entry in _objects:
		if entry[0] is RaceState:
			return entry[1]["game_frame"]
	return 0


## replay_unk2 moving the buffer on: cvxptr[i].game_frame -= 30 s.
func shift_frame(ticks: int) -> void:
	for entry in _objects:
		if entry[0] is RaceState:
			entry[1]["game_frame"] -= ticks


static func _objects_of(race: Race) -> Array:
	var out: Array = [race.state, race.state.debris, race.camera]
	for car in race.cars:
		out.append_array([car, car.wheels, car.guide])
	if race.plugins != null:
		out.append_array(race.plugins.state_objects)
	return out


static func _class(o: Object) -> String:
	var s: Script = o.get_script()
	return s.get_global_name() if s != null else ""


static func _vars(o: Object) -> Dictionary:
	var skip: Array = EXCLUDED.get(_class(o), [])
	var out := {}
	for p in o.get_property_list():
		if (p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE) == 0 or skip.has(p.name):
			continue
		if p.type == TYPE_OBJECT or p.type == TYPE_CALLABLE or p.type == TYPE_SIGNAL:
			continue  # declared so: never a plain value, even when null now
		if p.type == TYPE_ARRAY and p.hint == PROPERTY_HINT_ARRAY_TYPE and _is_object_type(p.hint_string):
			continue  # a typed array of objects, empty or not
		var v: Variant = o.get(p.name)
		if v is Object or v is Callable or v is Signal:
			continue  # shared, owned (copied on its own) or a hook
		if v is Array and not v.is_empty() and v[0] is Object:
			continue
		out[p.name] = _dup(v)
	return out


## A typed array's element type (hint_string) names a class, not a built-in.
static func _is_object_type(element: String) -> bool:
	element = element.get_slice(":", element.get_slice_count(":") - 1)
	if element.is_empty():
		return false
	for t in TYPE_MAX:
		if type_string(t) == element:
			return t == TYPE_OBJECT
	return true


static func _dup(v: Variant) -> Variant:
	if v is Array or v is Dictionary or v is PackedByteArray or v is PackedInt32Array or v is PackedFloat64Array or v is PackedVector3Array or v is PackedVector2Array:
		return v.duplicate(true) if (v is Array or v is Dictionary) else v.duplicate()
	return v
