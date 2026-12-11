extends "api_group.gd"
## The entry object's `race`: routine wraps, entity and attachment kinds, kept
## state, the opponent driver, and track pieces, refused during a race; rewinds.

var _rewound := false  # the undo is recorded
var _holding := false  # this plugin's rewind holds the drive


func _init(record: PluginRecord) -> void:
	super(record, "race")


## Routine `routine_name` wrapped by `fn`(sim, its arguments, original),
## where original takes its arguments only. False for an unknown routine.
func wrap_routine(routine_name: String, fn: Callable, order := 0) -> bool:
	if _off("wrap_routine") or _in_race("wrap_routine"):
		return false
	if SimRegistry.routine(routine_name).is_empty():
		return _refuse("wrap_routine", "no routine %s" % routine_name)
	return _sim().wrap(routine_name, fn, order, _id())


## Takes `fn` off `routine_name`. False when it was not on.
func unwrap_routine(routine_name: String, fn: Callable) -> bool:
	if _off("unwrap_routine") or _in_race("unwrap_routine"):
		return false
	if not _sim().unjoin(routine_name, fn):
		return _refuse("unwrap_routine", "this callable does not wrap %s" % routine_name)
	return true


## Entity kind `kind_id` (simulation.md): tick(sim, entity), hit(sim,
## entity, car, owner_car). False for an empty or taken id.
func add_entity_kind(kind_id: String, spec: Dictionary) -> bool:
	if _off("add_entity_kind") or _in_race("add_entity_kind") or _bad_kind("add_entity_kind", kind_id, _sim().entity_kinds):
		return false
	return _sim().add_entity_kind(kind_id, spec, _id())


## Attachment kind `kind_id`: tick(sim, attachment, car), hit(sim,
## attachment, car, owner_car). False as add_entity_kind.
func add_attachment_kind(kind_id: String, spec: Dictionary) -> bool:
	if _off("add_attachment_kind") or _in_race("add_attachment_kind") or _bad_kind("add_attachment_kind", kind_id, _sim().attachment_kinds):
		return false
	return _sim().add_attachment_kind(kind_id, spec, _id())


## `object`'s variables kept through rewinds and restarts. False when they
## are kept already.
func add_state(object: Object) -> bool:
	if _off("add_state") or _in_race("add_state"):
		return false
	if _sim().keeps_state(object):
		return _refuse("add_state", "this object's state is kept already")
	_sim().register_state(object, _id())
	return true


## The opponent driven by `fn`(sim: SimView) -> input byte, as the opponent
## menu entry `entry_spec`. Callable() lets go. False if another plugin has it.
func set_opponent_driver(fn: Callable, entry_spec := {}) -> bool:
	if _off("set_opponent_driver") or _in_race("set_opponent_driver"):
		return false
	if _held_by_other("set_opponent_driver", _sim().opponent_driver, "the opponent driver"):
		return false
	if not fn.is_valid():
		_sim().opponent_driver = {}
		return true
	return _sim().drive_opponent(fn, _id(), entry_spec)


## Track piece `piece_id` (spec keys in track-pieces.md). False for an empty
## or taken id, or a stand-in that the original's editor does not place.
func add_piece(piece_id: String, spec: Dictionary) -> bool:
	if _off("add_piece") or _in_race("add_piece"):
		return false
	var track := _record.host.track
	if piece_id.is_empty():
		return _refuse("add_piece", "a piece id is empty")
	if not track.piece(_id(), piece_id).is_empty():
		return _refuse("add_piece", "piece %s is taken" % piece_id)
	if not track.placeable(int(spec.get("stand_in", 0))):
		return _refuse("add_piece", "the original's editor does not place stand_in %s" % spec.get("stand_in", 0))
	return track.add_piece(piece_id, spec, _id())


## Holds the drive `ticks` before where the hold began, 0 holding it there.
## The tick shown; -1 when no drive is on or two players drive (no warning).
func rewind_by(ticks: int) -> int:
	if _off("rewind_by"):
		return -1
	var game := _record.host.game
	var shown := game.rewind_by(ticks) if game != null else -1
	if shown < 0:
		return -1
	_holding = true
	if not _rewound:
		_rewound = true
		_record.add(_drive_on_at_off)
	return shown


## Drives on from the tick that rewind_by shows; the later recording goes.
## False when no rewind holds the drive (no warning).
func drive_on() -> bool:
	if _off("drive_on"):
		return false
	_holding = false
	var game := _record.host.game
	return game != null and game.drive_on()


func _drive_on_at_off() -> void:
	var game := _record.host.game
	if _holding and game != null:
		game.drive_on()


func _sim() -> SimRegistry:
	return _record.host.sim


## True, with a warning, during a race.
func _in_race(call_name: String) -> bool:
	var game := _record.host.game
	if game == null or not game.in_race():
		return false
	_refuse(call_name, "race parts do not change during a race")
	return true


## True, with a warning, for an empty id or one in `kinds`.
func _bad_kind(call_name: String, kind_id: String, kinds: Dictionary) -> bool:
	if kind_id.is_empty():
		_refuse(call_name, "a kind id is empty")
		return true
	if kinds.has(kind_id):
		_refuse(call_name, "kind %s is taken" % kind_id)
		return true
	return false
