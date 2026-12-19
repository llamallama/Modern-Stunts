class_name RewindCopies
extends RefCounted
## State copies for quick rewinds (the port's own): one each second of the
## drive, and one each tick of the second that a rewind is in.

var _seconds := {}  # tick -> StateCopy, at each whole second
var _ticks := {}  # tick -> StateCopy, inside the rewound second
var _rewinding := false
var _second := 0  # first tick of the rewound second
var _names := {}  # StateCopy.take's


func begin_rewind() -> void:
	_rewinding = true


## The ticks after this one are driven again, so their copies go.
func end_rewind() -> void:
	_rewinding = false
	_ticks.clear()


func clear() -> void:
	_seconds.clear()
	_ticks.clear()


## Race.step, where the original takes its own copies.
func before_tick(race: Race) -> void:
	var tick := race.state.game_frame
	if tick % race.state.fps == 0:
		_seconds[tick] = StateCopy.take(race, _names, true)
	elif _rewinding and tick > _second:
		_ticks[tick] = StateCopy.take(race, _names, true)


## Puts back `tick`, or the start of its second for the caller to step on from.
## False outside a rewind or with no copy.
func restore(race: Race, tick: int) -> bool:
	if not _rewinding:
		return false
	var second := tick - tick % race.state.fps
	if second != _second:
		_second = second
		_ticks.clear()
	var copy: StateCopy = _ticks.get(tick, _seconds.get(second))
	if copy == null:
		return false
	copy.restore(race)
	return true


## Race.record dropping the recording's first `by` ticks.
func shift(by: int) -> void:
	var kept := {}
	for tick: int in _seconds:
		if tick >= by:
			var copy: StateCopy = _seconds[tick]
			copy.shift_frame(by)
			kept[tick - by] = copy
	_seconds = kept
