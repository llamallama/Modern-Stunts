class_name ReplayPanel
extends RefCounted
## run_game's replay mode after Esc ended the drive (asmorig/seg005.asm): loop_game draws SDGAME's
## replay panel over the race's last picture (rply; the camera mode's picture rpic/rpac/rpmc/rptc;
## the buttons, the lit one bon, the others bof; the LED times of the replay position and length; the
## position bar; a frame round the focused button) and loop_game(3) reads the keys: the arrows move
## the focus (byte_3E9DC/E6/F0/FA), the mouse puts it on the button under it, Enter or Space presses
## it, Esc opens the Replay Menu (GAME.PRE "men", a kind 2 dialog; Return to Evaluation greyed unless
## a replay from the evaluation plays, Continue Driving when the car has crashed or finished).
## Wired: the menu button, Return to REPLAY, Re-Start Driving, Continue Driving and Main Menu; run
## returns "restart", "continue" or "main_menu". Not yet: the replay itself (its buttons, the
## camera keys and pictures' buttons), Load/Save REPLAY and Display Options.

## game_camera_buttons_*: >>, <<, fast play, play, stop, step back, menu; zoom and pan (camera modes
## 2 and 3) over the camera picture.
const BUTTONS_X1 := [272, 109, 274, 232, 190, 151, 108, 66, 10]
const BUTTONS_X2 := [314, 151, 314, 274, 232, 190, 151, 91, 47]
const BUTTONS_Y1 := [176, 176, 156, 156, 156, 156, 156, 156, 156]
const BUTTONS_Y2 := [193, 193, 173, 173, 173, 173, 173, 193, 193]
## game_camera_buttons_count: the last button index per camera mode.
const BUTTON_COUNT := [6, 6, 8, 7]
## The focus moved by Left, Right, Up, Down (byte_3E9DC, byte_3E9E6, byte_3E9F0, byte_3E9FA).
const LEFT := [1, 7, 3, 4, 5, 6, 7, 8, 8]
const RIGHT := [0, 0, 2, 2, 3, 4, 5, 1, 7]
const UP := [2, 6, 2, 3, 4, 5, 6, 7, 8]
const DOWN := [0, 1, 0, 0, 1, 1, 1, 7, 8]
## gameunk_button: the camera picture (Enter there changes the camera).
const PICTURE := Rect2i(0, 151, 104, 49)
const MENU_BUTTON := 6
const STOP_BUTTON := 4
const BAR_COLOUR := 1  # word_407FC
const MARK_COLOUR := 4  # word_407FE
## The replay menu's items as show_dialog numbers them.
const RETURN_TO_REPLAY := 0
const RETURN_TO_EVALUATION := 1
const RESTART := 2
const CONTINUE := 3
const SAVE := 5
const MAIN_MENU := 7

var screen: MenuScreen
var menus: Menus
var _shapes := {}
var _fontled: GameFont
var _game_res: ResFile
var _lit := STOP_BUTTON  # byte_40E6A: loop_game(2, 4) on entering the replay


func _init(owner: Menus) -> void:
	menus = owner
	screen = owner.screen


func run(config: Dictionary) -> String:
	var view: TrackView = menus.race_view
	var race := view.race
	var sdgame := screen.load_pvs("sdgame")
	for id in ["rply", "rpic", "rpac", "rpmc", "rptc", "bof6", "bof5", "bof4", "bof3", "bof2", "bof1", "bof0", "zoom", "pann", "bon6", "bon5", "bon4", "bon3", "bon2", "bon1"]:
		if sdgame != null and sdgame.chunks.has(id):
			_shapes[id] = StuntsSprite.parse(sdgame.chunks[id])
	_fontled = GameFont.load_file(screen.data_dir.path_join("FONTLED.FNT"))
	_game_res = ResFile.load_file(screen.data_dir.path_join("GAME.PRE"))
	var recorded := race.state.game_frame  # gameconfig.game_recordedframes
	var mode := race.camera.mode
	if menus.replay_focus > BUTTON_COUNT[mode]:
		menus.replay_focus = BUTTON_COUNT[mode]
	_draw(recorded, mode)
	screen.timer_get_delta()
	while true:
		await screen.frame()
		var key := screen.input_checking(screen.timer_get_delta())
		var focus: int = menus.replay_focus
		var hit := screen.hit_test(BUTTON_COUNT[mode] + 1, BUTTONS_X1, BUTTONS_X2, BUTTONS_Y1, BUTTONS_Y2)
		if hit != -1:
			focus = hit
			if (key == MenuScreen.KEY_ENTER_CODE or key == MenuScreen.KEY_SPACE_CODE) and focus >= 7:
				key = 0  # zoom and pan: not yet
		elif screen.hit_test(1, [PICTURE.position.x], [PICTURE.end.x], [PICTURE.position.y], [PICTURE.end.y]) == 0:
			if key == MenuScreen.KEY_ENTER_CODE or key == MenuScreen.KEY_SPACE_CODE:
				key = 0  # 'c', the next camera: not yet
		match key:
			MenuScreen.KEY_ESC_CODE:
				var action := await _menu(view, recorded)
				if action != "":
					return action
				_draw(recorded, mode)
			MenuScreen.KEY_ENTER_CODE, MenuScreen.KEY_SPACE_CODE:
				if focus == MENU_BUTTON:
					var action := await _menu(view, recorded)
					if action != "":
						return action
					_draw(recorded, mode)
			MenuScreen.KEY_LEFT_CODE:
				if LEFT[focus] <= BUTTON_COUNT[mode]:
					focus = LEFT[focus]
			MenuScreen.KEY_RIGHT_CODE:
				focus = RIGHT[focus]
			MenuScreen.KEY_UP_CODE:
				if focus != 7:
					focus = UP[focus]
			MenuScreen.KEY_DOWN_CODE:
				if focus != 7:
					focus = DOWN[focus]
		if focus != menus.replay_focus:
			_button(menus.replay_focus)
			menus.replay_focus = focus
			_focus_frame()
	return "main_menu"


## loop_game(1): the whole panel at the replay's end (position and length both `recorded`).
func _draw(recorded: int, mode: int) -> void:
	var video := screen.video
	video.reset_clip()
	_put("rply")
	var fps := CarSim.TICKS_PER_SECOND
	video.text(_fontled, GameFont.format_time(recorded, fps, true), 0xD8, 0xBB, Dialog.DIALOG_FNT_COLOUR, 0)
	video.text(_fontled, GameFont.format_time(recorded, fps, true), 0x98, 0xBB, Dialog.DIALOG_FNT_COLOUR, 0)
	_put(["rpic", "rpac", "rpmc", "rptc"][mode])
	# the position bar: 0x6E columns for the replay, a white mark at the position, a red frame at the cursor
	var at := 0x6E if recorded != 0 else 0
	video.fill(0x9A, 0xB1, 0x74, 6, BAR_COLOUR)
	video.fill(at + 0x9A, 0xB1, 6, 6, Dialog.DIALOG_FNT_COLOUR)
	video.frame(at + 0x9A, 0xB1, at + 0x9F, 0xB6, MARK_COLOUR)
	for i in 7:
		_button(i)
	_focus_frame()


## A button's picture: lit (bon) or not (bof); zoom and pan as they are.
func _button(i: int) -> void:
	if i >= 7:
		_put(["zoom", "pann"][i - 7])
		return
	var off: Array = ["bof6", "bof5", "bof4", "bof3", "bof2", "bof1", "bof0"]
	var on: Array = ["bon6", "bon5", "bon4", "bon3", "bon2", "bon1", "bof0"]
	_put(on[i] if i == _lit else off[i])


func _focus_frame() -> void:
	var f: int = menus.replay_focus
	screen.video.frame(BUTTONS_X1[f], BUTTONS_Y1[f], BUTTONS_X2[f], BUTTONS_Y2[f], MARK_COLOUR)


## shape2d_op_unk: the shape at its own place.
func _put(id: String) -> void:
	if _shapes.has(id):
		screen.video.put_shape(_shapes[id])


## loc_24346: the Replay Menu. Returns the action, or "" to stay in the replay.
func _menu(view: TrackView, recorded: int) -> String:
	var greyed := [0, 0, 0, 0, 0, 0, 0, 0]
	greyed[RETURN_TO_EVALUATION] = 1  # byte_43966 & 4: no replay from the evaluation plays
	if view.race.player.crash_state != 0:
		greyed[CONTINUE] = 1
	if recorded == 0:
		greyed[SAVE] = 1
	var pick := await Dialog.show(screen, 2, true, Menus.text(_game_res, "men"), -1, -1, Dialog.BORDER_COLOUR, greyed, 0)
	await screen.check_input()
	match pick:
		RESTART:
			return "restart"
		CONTINUE:
			return "continue"
		MAIN_MENU:
			view.race.player.crash(4)  # loc_24760: update_crash_state(4, 0), byte_43966 = 0 (no evaluation)
			return "main_menu"
	return ""  # Return to REPLAY, Esc; Load/Save REPLAY and Display Options are not yet
