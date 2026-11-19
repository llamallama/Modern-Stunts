class_name MenuChanges
extends RefCounted
## What each plugin changed in the menus' plain tables (not in the original; PluginHost): Menus.screens,
## menu_buttons, options_buttons, extras, controls, display_options, main_picture and main_areas, which plugins change directly
## rather than through a call that names them. PluginHost takes a snapshot before a plugin's code
## that may change them runs (its _plugin_loaded once the menus are there, its menus_ready, each of its
## hooks' callables but those of each frame or tick, PluginHost._UNRECORDED and the sim ones) and
## records the difference afterwards as that plugin's (record); undo(owner) puts back what it changed,
## its own changes in reverse: an entry it added taken out, one it replaced or removed put back, a
## field it set on an entry of another's set back. When a
## later plugin changed the same thing again, that one's change is given what was there before this
## one's, so taking out any plugin in any order leaves what the others did. What a snapshot cannot
## see stays a plugin's own: a field a later plugin set to the value it already had goes back with the
## first, and a callable that captured another plugin's (a screen wrapping its screen) calls it
## still, so such a plugin `depends` on the one it wraps (it then goes off first). No flags or env vars.

## owner id -> [change, ...] in the order made. A change is an Array: [kind, ...]:
##   ["screen", key, before (null: none), after (null: removed)]
##   ["value", field, before, after]    menu_buttons, main_picture, main_areas as whole values
##   ["entry_add", table, entry]        an entry (by identity) of options_buttons, extras, controls or display_options
##   ["entry_del", table, entry, index]
##   ["entry_set", table, entry, key, before, after, had]   a field of an entry there before
var changes := {}

const _TABLES := ["options_buttons", "extras", "controls", "display_options"]
const _VALUES := ["menu_buttons", "main_picture", "main_areas"]


## The tables as they are now.
static func snapshot(menus: Menus) -> Dictionary:
	var out := {"screens": menus.screens.duplicate()}
	for field: String in _VALUES:
		var v: Variant = menus.get(field)
		out[field] = v.duplicate(true) if v is Array or v is Dictionary else v
	for table: String in _TABLES:
		var entries := []
		for e: Dictionary in menus.get(table):
			entries.append([e, e.duplicate()])
		out[table] = entries
	return out


## The difference between `before` (snapshot) and the tables now, kept as `owner`'s.
func record(menus: Menus, before: Dictionary, owner: String) -> void:
	if owner.is_empty():
		return
	var list: Array = changes.get(owner, [])
	var screens: Dictionary = before["screens"]
	for key: Variant in menus.screens:
		if not screens.has(key):
			list.append(["screen", key, null, menus.screens[key]])
		elif screens[key] != menus.screens[key]:
			list.append(["screen", key, screens[key], menus.screens[key]])
	for key: Variant in screens:
		if not menus.screens.has(key):
			list.append(["screen", key, screens[key], null])
	for field: String in _VALUES:
		var now: Variant = menus.get(field)
		if typeof(now) != typeof(before[field]) or now != before[field]:
			list.append(["value", field, before[field], now.duplicate(true) if now is Array or now is Dictionary else now])
	for table: String in _TABLES:
		var now: Array = menus.get(table)
		var old: Array = before[table]
		for i in old.size():
			var e: Dictionary = old[i][0]
			if not _has(now, e):
				list.append(["entry_del", table, e, i])
				continue
			var was: Dictionary = old[i][1]
			for key: Variant in e:
				if not was.has(key) or typeof(was[key]) != typeof(e[key]) or was[key] != e[key]:
					list.append(["entry_set", table, e, key, was.get(key), e[key], was.has(key)])
			for key: Variant in was:
				if not e.has(key):
					list.append(["entry_set", table, e, key, was[key], null, true])
		for e: Dictionary in now:
			if not old.any(func(p: Array) -> bool: return is_same(p[0], e)):
				list.append(["entry_add", table, e])
	if not list.is_empty():
		changes[owner] = list


## `owner`'s changes put back, the last first.
func undo(menus: Menus, owner: String) -> void:
	var list: Array = changes.get(owner, [])
	changes.erase(owner)
	for i in range(list.size() - 1, -1, -1):
		var c: Array = list[i]
		match c[0]:
			"screen":
				if _same(menus.screens.get(c[1]), c[3]) and menus.screens.has(c[1]) == (c[3] != null):
					if c[2] == null:
						menus.screens.erase(c[1])
					else:
						menus.screens[c[1]] = c[2]
				else:
					_splice(func(o: Array) -> bool: return o[0] == "screen" and o[1] == c[1] and _same(o[2], c[3]), {2: c[2]})
			"value":
				var now: Variant = menus.get(c[1])
				if typeof(now) == typeof(c[3]) and now == c[3]:
					menus.set(c[1], c[2].duplicate(true) if c[2] is Array or c[2] is Dictionary else c[2])
				else:
					_splice(func(o: Array) -> bool: return o[0] == "value" and o[1] == c[1] and typeof(o[2]) == typeof(c[3]) and o[2] == c[3], {2: c[2]})
			"entry_add":
				var table: Array = menus.get(c[1])
				for k in table.size():
					if is_same(table[k], c[2]):
						table.remove_at(k)
						break
			"entry_del":
				var table: Array = menus.get(c[1])
				if not _has(table, c[2]):
					table.insert(mini(int(c[3]), table.size()), c[2])
			"entry_set":
				var e: Dictionary = c[2]
				var key: Variant = c[3]
				if e.has(key) == (c[5] != null) and _same(e.get(key), c[5]):
					if c[6]:
						e[key] = c[4]
					else:
						e.erase(key)
				else:
					_splice(func(o: Array) -> bool: return o[0] == "entry_set" and is_same(o[2], e) and o[3] == key and _same(o[4], c[5]), {4: c[4], 6: c[6]})


## The plugin whose code put field `key` of `entry` (an entry of one of the tables, by identity)
## there: the last one that set it on another's entry, else the one that added the entry; "" for
## the core's.
func owner_of(entry: Dictionary, key: String) -> String:
	var adder := ""
	var setter := ""
	for owner: String in changes:
		for c: Array in changes[owner]:
			if c.size() < 3 or not (c[2] is Dictionary) or not is_same(c[2], entry):
				continue
			if c[0] == "entry_add":
				adder = owner
			elif c[0] == "entry_set" and c[3] == key:
				setter = owner
	return setter if setter != "" else adder


## Every plugin's changes forgotten (PluginHost.shutdown).
func clear() -> void:
	changes = {}


## The later change of another plugin that `match_fn` finds is given what this one replaced
## (`fields`: index -> value).
func _splice(match_fn: Callable, fields: Dictionary) -> void:
	for owner: String in changes:
		for o: Array in changes[owner]:
			if match_fn.call(o):
				for at: int in fields:
					o[at] = fields[at]
				return


static func _has(list: Array, e: Dictionary) -> bool:
	return list.any(func(x: Dictionary) -> bool: return is_same(x, e))


static func _same(a: Variant, b: Variant) -> bool:
	return typeof(a) == typeof(b) and a == b
