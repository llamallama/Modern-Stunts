extends StuntsPlugin
## Moon Gravity: the wheels' fall speed (CarSim.wheel_fall, the original's car_rc1) grows by only a
## share of what the original adds each tick, so a car that leaves the ground hangs in the air: a
## jump flies higher and further, and the landing (the too-fast fall's crash) comes softer. The share
## is the "Gravity" setting: the Moon's 1/6, Mars's 3/8, Pluto's 1/16, a half, or the Earth's (the
## original's fall, for comparing).
## How: the wheel_pass routine (SimRegistry, wheels_planes) wrapped; after the original's pass the
## growth of the wheel's fall is scaled, in integers, the remainder carried per wheel (RaceVars,
## kept by the state copies), so it stays deterministic and replays play the same. Falls that end
## (a landing, the fall set back to 0) and slowing falls are left as the original made them.
## The setting is read at each race's start (sim_reset), so a change on the settings screen never
## changes a race half-way. It changes the race, so a replay's sidecar records it and get_option
## gives the replay's value while it plays (a Mars replay plays on Mars whatever the setting says).
## No flags or env vars; option in settings.cfg [plugin.moon_gravity]: world.

## Gravity's share per world, as [numerator, denominator].
const WORLDS := {"Moon": [1, 6], "Mars": [3, 8], "Pluto": [1, 16], "Half": [1, 2], "Earth": [1, 1]}


## The race state: the share for this race and each wheel's remainder (player's 0-3, the
## opponent's 4-7), put back by rewinds, replay jumps and Restart.
class RaceVars:
	extends RefCounted
	var num := 1
	var den := 6
	var rest := [0, 0, 0, 0, 0, 0, 0, 0]


var vars := RaceVars.new()
## Wheel passes scaled since the launch (for a check; not race state).
var scaled := 0


func _plugin_loaded() -> void:
	wrap_routine("wheel_pass", _moon_pass)
	register_sim_state(vars)


## The share of the setting on now.
func share() -> Array:
	return WORLDS.get(str(get_option("world", "Moon")), WORLDS["Moon"])


func _sim_reset(_race: Race) -> void:
	var s := share()
	vars.num = s[0]
	vars.den = s[1]
	vars.rest = [0, 0, 0, 0, 0, 0, 0, 0]


## The original's pass for wheel `i`, then the fall's growth scaled to this world's gravity.
func _moon_pass(w: CarWheels, i: int, original: Callable) -> bool:
	var sim: CarSim = w.sim
	var before := int(sim.wheel_fall[i])
	var restarted: bool = original.call(w, i)
	var after := int(sim.wheel_fall[i])
	if after > before and before >= 0 and vars.num < vars.den:
		var k := i + (4 if sim.is_opponent else 0)
		var grown: int = (after - before) * vars.num + int(vars.rest[k])
		@warning_ignore("integer_division")
		var kept: int = grown / vars.den
		vars.rest[k] = grown - kept * vars.den
		sim.wheel_fall[i] = before + kept
		scaled += 1
	return restarted
