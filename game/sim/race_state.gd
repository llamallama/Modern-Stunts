class_name RaceState
extends RefCounted
## The GAMESTATE fields and globals the race's cars share; each CarSim holds the
## same RaceState and Race steps it.

## framespersec: 20, or a replay's 10 or 20; init_game_state picks the steering
## table and timer step from it.
var fps := CarSim.TICKS_PER_SECOND
## elapsed_time1: ticks the full replay buffer moved on by (30 s each time);
## race time is elapsed_time1 + game_frame.
var elapsed_time1 := 0
## state.game_frame
var game_frame := 0
## state.game_inputmode: 0 before the first input, 1 racing, 2 the intro's drive
## (init_plantrak).
var input_mode := 1
## game_replay_mode == 1: the start sequence, played as a replay.
var intro_active := false
## The start sequence on the swapped side (Race.starts_swapped). The wheels
## probe the mirrored point, since sfLine has the truck deck on one side only.
var intro_mirrored := false
## game_replay_mode == 2: input from Race.rpl; the race never ends by itself.
var replaying := false
## state.field_3FA: signs knocked over.
var signs_hit: Array[bool] = []
## Crash pieces and signs in flight (state_op_unk, sub_19BA0).
var debris := Debris.new()
## game_3F6autoLoadEvalFlag (first crash kind, 3 finish), game_frame_in_sec,
## game_frames_per_sec, byte_449DA (off to the evaluation screen).
var end_kind := 0
var end_ticks := 0
var end_ticks_needed := 1
var race_over := false
## state.field_45E (opponent_op): "Opponent Near" and its arrow, 1 or 2 by
## side; 0 none.
var opponent_near := 0
## followOpponentFlag (key T).
var follow_opponent := false
## This tick's sounds: [SOUND_CRASH, car] (audio_function2_wrap), [SOUND_HIT,
## car, field_CF] (audio_unk3). Race.step clears it.
var sound_events: Array = []
const SOUND_CRASH := 0
const SOUND_HIT := 1
## Plugin event kinds (SoundRegistry.event_kind) start here; the original's
## sound skips them.
const SOUND_PLUGIN := 0x100
## Stack residue (Chocolate's reconstruction): grip = update_player_state's
## start distances, plane/opp = a stopped player's/opponent's wheel angles.
var residue_grip := PackedInt32Array([0, 0, 0, 0])
var residue_plane := PackedInt32Array([0, 0, 0, 0])
var residue_opp := PackedInt32Array([0, 0, 0, 0])
## GAMESTATE game_travDist ... game_jumpCount; total_finish includes the
## penalty, field_144 is the opponent's finish.
var trav_dist := 0
var total_finish := 0
var field_144 := 0
var p_end_frame := 0
var o_end_frame := 0
var penalty := 0
var impact_speed := 0
var top_speed := 0
var jump_count := 0
## gState_*: the statistics as update_crash_state last copied them.
var stats := {}
## byte_43966 & 4: a replay from the evaluation, which leaves gState_* alone.
var eval_replay := false
## byte_43966 & 2: continued from a rewound point ("con"), until Re-Start.
var continued := false
## Plugins' race-wide entities (SimPlugins.spawn) and the last entity or
## attachment id; kept by the state copies.
var entities: Array = []
var entity_serial := 0
## This tick's plugin action bits (InputRouter.plugin_bit order), recorded in
## replays; not in a state copy.
var plugin_bits := 0
## Null without sim plugins.
var plugins: SimPlugins
var _vm: BtoVm


func _init(vm: BtoVm = null) -> void:
	_vm = vm


## init_game_state: everything back to the start of a race.
func reset(sign_count: int) -> void:
	game_frame = 0
	trav_dist = 0
	total_finish = 0
	field_144 = 0
	p_end_frame = 0
	o_end_frame = 0
	penalty = 0
	impact_speed = 0
	top_speed = 0
	jump_count = 0
	stats = {}
	end_kind = 0
	end_ticks = 0
	end_ticks_needed = 1
	race_over = false
	intro_active = false
	intro_mirrored = false
	opponent_near = 0
	signs_hit.clear()
	signs_hit.resize(sign_count)
	debris.clear()
	if not entities.is_empty():
		entities.clear()
	entity_serial = 0


## update_crash_state's copy of the statistics into gState_*.
func copy_stats() -> void:
	if eval_replay:
		return
	stats = {"trav_dist": trav_dist, "frame": game_frame, "total_finish": total_finish, "field_144": field_144,
		"p_end_frame": p_end_frame, "o_end_frame": o_end_frame, "penalty": penalty,
		"impact_speed": impact_speed, "top_speed": top_speed, "jump_count": jump_count}


func set_input_mode(mode: int) -> void:
	input_mode = mode
	if _vm != null:
		_vm.set_byte("state.game_inputmode", mode)
