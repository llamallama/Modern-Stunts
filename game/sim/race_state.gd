class_name RaceState
extends RefCounted
## The part of the original's GAMESTATE (`state`) and globals that every car of a race shares: the
## frame counter, the input mode, the start sequence flag, flying debris and knocked-over signs, the
## race-end count (driven by the player's car, as update_crash_state only counts for it), "Opponent
## Near" and the camera's follow-opponent flag. Each CarSim holds the same RaceState; Race steps it.

## state.game_frame (counted from the first step).
var game_frame := 0
## state.game_inputmode: 0 before the first input, 1 racing. Tools that drive a car directly keep 1.
var input_mode := 1
## game_replay_mode == 1: the start sequence plays (the original runs it as a replay).
var intro_active := false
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
var _vm: BtoVm


func _init(vm: BtoVm = null) -> void:
	_vm = vm


## init_game_state: everything back to the start of a race.
func reset(sign_count: int) -> void:
	game_frame = 0
	end_kind = 0
	end_ticks = 0
	end_ticks_needed = 1
	race_over = false
	intro_active = false
	opponent_near = 0
	signs_hit.clear()
	signs_hit.resize(sign_count)
	debris.clear()


func set_input_mode(mode: int) -> void:
	input_mode = mode
	if _vm != null:
		_vm.set_byte("state.game_inputmode", mode)
