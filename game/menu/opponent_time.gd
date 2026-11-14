class_name OpponentTime
extends RefCounted
## The end of run_game (asmorig/seg005.asm, loc_222F1): when the opponent is still racing as the race
## ends, GAME.PRE's "cop" ("Calculating Opponent Time" and a field) as a kind 3 dialog at row 0x50
## with a grey frame over the race's last picture, and the race run on (replay_unk2 and
## update_gamestate, no drawing) until the opponent finishes or crashes, Esc, or game_frame reaches
## 1500 seconds; once a second the time is drawn centred in the field. The original runs it as fast
## as the machine can; here a few hundred ticks a frame.

const TICKS_PER_FRAME := 400


static func run(screen: MenuScreen, data_dir: String, view: TrackView) -> void:
	var race := view.race
	if race.opponent == null or race.opponent.crash_state != 0:
		return
	var game_res := ResFile.load_file(data_dir.path_join("GAME.PRE"))
	var fields := [0, 0]
	await Dialog.show(screen, 3, false, Menus.text(game_res, "cop"), -1, 0x50, Dialog.GREY_COLOUR, fields)
	var fps := CarSim.TICKS_PER_SECOND
	var si := fps - 1
	var limit := 1500 * fps
	while true:
		for n in TICKS_PER_FRAME:
			race.step(0)
			si += 1
			if si == fps:
				si = 0
				var text := GameFont.format_time(race.state.game_frame, fps, true)
				screen.video.text(screen.font, text, Dialog._trunc_half(320 - screen.font.text_width(text)), fields[1], Dialog.DIALOG_FNT_COLOUR, Dialog.BACK_COLOUR)
			if race.opponent.crash_state != 0 or race.state.game_frame == limit:
				return
		await screen.frame()
		if screen.input_checking(screen.timer_get_delta()) == MenuScreen.KEY_ESC_CODE:
			return
