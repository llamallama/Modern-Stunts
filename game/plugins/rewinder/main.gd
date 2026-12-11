extends StuntsPlugin
## Chocolate Stunts' rewind (race_rewind.c): while the action is held the
## drive runs back from where it was; let go, it drives on from there.

const ACTION := "rewinder.hold"
## Chocolate's speeds: 3 units per 1/100 s timer tick at 20 units per race
## tick, twice that once the action is held RACE_REWIND_DOUBLE_AFTER_TICKS.
const TICKS_PER_SECOND := 15.0
const FAST_TICKS_PER_SECOND := 30.0
const FAST_AFTER_SECONDS := 10.0

var _holding := false
var _seconds := 0.0  # how long the rewind has been held
var _back := 0.0  # race ticks gone back


func _plugin_loaded() -> void:
	var spec := {"label": "Rewind (held)", "keys": ["Q"], "pad": ["face_left"], "cosmetic": true, "read_in": ["race"]}
	if not input.add_action(ACTION, spec):
		fail("the action %s is taken" % ACTION)


func _input_frame(_feed: InputFeedApi, delta: float) -> void:
	if not input.held(ACTION):
		if _holding:
			_holding = false
			race.drive_on()
		return
	if _holding:
		var slow := clampf(FAST_AFTER_SECONDS - _seconds, 0.0, delta)
		_seconds += delta
		_back += slow * TICKS_PER_SECOND + (delta - slow) * FAST_TICKS_PER_SECOND
	else:
		_seconds = 0.0
		_back = 0.0
	_holding = race.rewind_by(floori(_back)) >= 0
