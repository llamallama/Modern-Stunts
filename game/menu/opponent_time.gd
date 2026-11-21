class_name OpponentTime
extends RefCounted
## End of run_game (seg005.asm, loc_222F1): "Calculating Opponent Time" while
## the race runs on undrawn until the opponent stops, Esc, or 1500 seconds.

const TICKS_PER_FRAME := 400


static func run(screen: MenuScreen, data_dir: String, view: TrackView) -> void:
	var race := view.race
	if race.opponent == null or race.opponent.crash_state != 0 or race.opponent.human:
		return  # a second player's car (CarSim.human) has no computer to drive it on
	var game_res := ResFile.load_file(data_dir.path_join("GAME.PRE"))
	var fields := [0, 0]
	await Dialog.show(screen, 3, false, Menus.text(game_res, "cop"), -1, 0x50, Dialog.GREY_COLOUR, fields)
	var fps := race.state.fps
	var si := fps - 1
	var limit := 1500 * fps
	race.buffer_asked = true  # word_45D3E 1: a full buffer moves on without asking
	while true:
		for n in TICKS_PER_FRAME:
			race.record(0)  # replay_unk2(1): no input, into the replay buffer
			race.step(0)
			si += 1
			if si == fps:
				si = 0
				var text := GameFont.format_time(race.state.game_frame + race.state.elapsed_time1, fps, true)
				screen.video.text(screen.font, text, Dialog._trunc_half(320 - screen.font.text_width(text)), fields[1], Dialog.DIALOG_FNT_COLOUR, Dialog.BACK_COLOUR)
			if race.opponent.crash_state != 0 or race.state.game_frame + race.state.elapsed_time1 == limit:
				return
		await screen.frame()
		if screen.input_checking(screen.timer_get_delta()) == MenuScreen.KEY_ESC_CODE:
			return
