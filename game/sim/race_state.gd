class_name RaceState
extends RefCounted
## The part of the original's GAMESTATE (`state`) and globals that every car of a race shares: the
## frame counter, the input mode, the start sequence flag, flying debris and knocked-over signs, the
## race-end count (driven by the player's car, as update_crash_state only counts for it), "Opponent
## Near" and the camera's follow-opponent flag. Each CarSim holds the same RaceState; Race steps it.

## framespersec: the race's ticks per second, 20 (framespersec2) or a replay's 10 or 20
## (gameconfig.game_framespersec). init_game_state picks the steering table and the timer's step from it.
var fps := CarSim.TICKS_PER_SECOND
## elapsed_time1: the ticks the replay buffer has moved on by (30 seconds each time it was full); the
## race's time is elapsed_time1 + game_frame.
var elapsed_time1 := 0
## state.game_frame (counted from the first step).
var game_frame := 0
## state.game_inputmode: 0 before the first input, 1 racing, 2 the 3D intro's drive (init_plantrak).
## Tools that drive a car directly keep 1.
var input_mode := 1
## game_replay_mode == 1: the start sequence plays (the original runs it as a replay).
var intro_active := false
## game_replay_mode == 2: a replay plays (each tick's input from Race.rpl; the race never ends by itself).
var replaying := false
## Signs knocked over (state.field_3FA).
var signs_hit: Array[bool] = []
## Pieces of crashed cars and knocked-over signs in flight (state_op_unk, sub_19BA0).
var debris := Debris.new()
## The end of the race (update_crash_state, update_gamestate): state.game_3F6autoLoadEvalFlag (the
## player's first crash kind, 3 for the finish), game_frame_in_sec / game_frames_per_sec (the ticks
## run since, and how many to run before the race ends) and byte_449DA (the race is over: the
## original leaves for the evaluation screen there).
var end_kind := 0
var end_ticks := 0
var end_ticks_needed := 1
var race_over := false
## state.field_45E, set by opponent_op: 1 the opponent is close beside or behind the player
## ("Opponent Near" and an arrow), 2 the same on the other side; 0 none.
var opponent_near := 0
## followOpponentFlag: the cameras follow the opponent (key T).
var follow_opponent := false
## The sounds the cars started this tick, in order, for Sound: [SOUND_CRASH, car] (update_crash_state's
## audio_function2_wrap), [SOUND_HIT, car, field_CF] (update_player_state's audio_unk3). Race.step clears it.
var sound_events: Array = []
const SOUND_CRASH := 0
const SOUND_HIT := 1
## Kinds from here on are plugins' (SoundRegistry.event_kind), appended after the original's; the
## original's sound passes over them.
const SOUND_PLUGIN := 0x100
## Stack words the original reads without having written them this tick (Chocolate Stunts' execution
## residue, checked against the original's state dumps): the contact distances update_player_state starts
## from (left by player_op's update_car_speed and update_grip), the wheel angles a stopped player car
## reads (and the words written there by the moving cars), and the ones a stopped opponent reads
## (and the player's wall and plane rotation words written there). Zero before the first tick; never
## part of a state copy.
var residue_grip := PackedInt32Array([0, 0, 0, 0])
var residue_plane := PackedInt32Array([0, 0, 0, 0])
var residue_opp := PackedInt32Array([0, 0, 0, 0])
## The race's statistics (GAMESTATE game_travDist ... game_jumpCount): the player's speed2 added up
## each tick, the player's finish (game_total_finish, with the penalty) and the opponent's (field_144),
## the frames of the player's and the opponent's end (game_pEndFrame, game_oEndFrame), the penalty, the
## player's speed at its crash, the highest speed of either car and the player's jumps.
var trav_dist := 0
var total_finish := 0
var field_144 := 0
var p_end_frame := 0
var o_end_frame := 0
var penalty := 0
var impact_speed := 0
var top_speed := 0
var jump_count := 0
## A second player's (CarSim.two_players, not in the original): its speed2 added up, its speed at its
## crash, its highest speed (top_speed then the player's alone), its jumps and its penalty.
var o_trav_dist := 0
var o_impact_speed := 0
var o_top_speed := 0
var o_jump_count := 0
var o_penalty := 0
## gState_*: the statistics as update_crash_state last copied them (the evaluation screen reads these).
var stats := {}
## byte_43966 & 4: a replay from the evaluation plays (update_crash_state leaves gState_* as they are).
var eval_replay := false
## The plugins' race-wide entities (SimPlugins.spawn: projectiles, oil slicks), plain Dictionaries
## kept by the state copies, and the last id given to an entity or attachment. Empty without plugins.
var entities: Array = []
var entity_serial := 0
## This tick's plugin action bits (InputRouter.plugin_bit's order; Race.step), what a plugin action
## that changes the race reads, so replays play it back; 0 without plugins. Not part of a state copy.
var plugin_bits := 0
## The race's plugin side (SimPlugins), null without (vanilla).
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
	o_trav_dist = 0
	o_impact_speed = 0
	o_top_speed = 0
	o_jump_count = 0
	o_penalty = 0
	stats = {}
	end_kind = 0
	end_ticks = 0
	end_ticks_needed = 1
	race_over = false
	intro_active = false
	opponent_near = 0
	signs_hit.clear()
	signs_hit.resize(sign_count)
	debris.clear()
	if not entities.is_empty():
		entities.clear()
	entity_serial = 0


## update_crash_state's copy of the statistics into gState_* (not while a replay from the evaluation
## plays).
func copy_stats() -> void:
	if eval_replay:
		return
	stats = {"trav_dist": trav_dist, "frame": game_frame, "total_finish": total_finish, "field_144": field_144,
		"p_end_frame": p_end_frame, "o_end_frame": o_end_frame, "penalty": penalty,
		"impact_speed": impact_speed, "top_speed": top_speed, "jump_count": jump_count,
		"o_trav_dist": o_trav_dist, "o_impact_speed": o_impact_speed, "o_top_speed": o_top_speed,
		"o_jump_count": o_jump_count, "o_penalty": o_penalty}


func set_input_mode(mode: int) -> void:
	input_mode = mode
	if _vm != null:
		_vm.set_byte("state.game_inputmode", mode)
