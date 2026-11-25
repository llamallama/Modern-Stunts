class_name CarMenu
extends RefCounted
## run_car_menu (seg000.asm), for the opponent's car with `opponent`; lists
## every car found, sorted (deviation: the original, the first 32 CAR*.RES).

## carmenu_buttons_* (dseg; their names there swap x and y): one column of five.
const BUTTONS_X1 := [229, 229, 229, 229, 229]
const BUTTONS_X2 := [316, 316, 316, 316, 316]
const BUTTONS_Y1 := [107, 125, 143, 161, 179]
const BUTTONS_Y2 := [124, 142, 160, 178, 196]
## word_407F4, word_407F6, word_407F8: draw_button's light, dark and face.
const LIGHT := 15
const DARK := 8
const FACE := 7
const GRAPH_COLOUR := 1  # performGraphColor
const IDLE_TICKS := 12000  # idle_counter > 2EE0h

var screen: MenuScreen
var menus: Menus
var _misc: ResFile
var _fontn: GameFont
var _sdcsel: ResFile
var _car: MenuCar
var _blink := FrameBlinker.new()
## 0 for the player's car, else the opponent (game_opponenttype) it picks for.
var opponent := 0
## The second player's opponent menu entry when it picks its car, {} otherwise.
var human := {}
## Config keys set (game_playercarid ... or game_opponentcarid ...).
var _k_car := "car"
var _k_paint := "paint"
var _k_trans := "transmission"


func _init(owner: Menus, opponent_type := 0, human_entry := {}) -> void:
	menus = owner
	screen = owner.screen
	opponent = opponent_type
	human = human_entry
	if opponent != 0:
		_k_car = "opp_car"
		_k_paint = "opp_paint"
		_k_trans = "opp_transmission"


## Tells the controller lights which car is being picked, and whose.
func _show_picking(car: Array) -> void:
	if menus.game == null or menus.game.controllers == null:
		return
	if opponent == 0:
		menus.game.controllers.picking = car
	else:
		menus.game.controllers.picking_opponent = car


## Every car id found (StuntsData.car_ids, no limit), sorted as strcmp sorts.
func car_ids() -> PackedStringArray:
	var ids := PackedStringArray()
	for id in StuntsData.car_ids(screen.data_dir):
		var dir := StuntsData.car_dir(screen.data_dir, id)
		if ResFile.load_file(dir.path_join("CAR%s.RES" % id)) != null:
			ids.append(id)
	return ids


## config's car, paint and transmission (or the opponent's) change as picked.
func run(config: Dictionary) -> void:
	menus.game.backlights = 0x2D  # run_car_menu: the shape's own back lights
	var ids := car_ids()
	if ids.is_empty():
		return
	var index := maxi(0, ids.find(str(config[_k_car]).to_upper()))
	menus.waitflag = 0x5A
	var first_blit := 0xFF  # var_3E
	_sdcsel = screen.load_pvs("sdcsel")
	_misc = ResFile.load_file(screen.data_dir.path_join("MISC.PRE"))
	_fontn = GameFont.load_file(screen.data_dir.path_join("FONTN.FNT"))
	var data := StuntsData.new()
	data.palette = screen.palette
	_car = MenuCar.new(screen, data, menus.game.plugins if menus.game != null else null)
	var opp_picture: StuntsSprite = null
	var human_sdosel: ResFile = null
	var cover: TextureRect = null
	if opponent != 0:
		if human.is_empty():
			var sdosel := screen.load_pvs("sdosel")
			if sdosel != null and sdosel.chunks.has("opp%d" % opponent):
				opp_picture = StuntsSprite.parse(sdosel.chunks["opp%d" % opponent])
		else:
			human_sdosel = screen.load_pvs("sdosel")
		cover = screen.cover(Rect2i(240, 0, 80, MenuCar.CLIP_ROWS), 2)
	var prev_index := 0xFF
	var rotation := 0
	var selected := 0  # var_106
	var drawn := 0xFF  # var_F2
	var shown := false  # var_108: the car was drawn once
	var rotation_delta := 0
	_blink.reset()
	screen.timer_get_delta()
	var wnd := Bitmap8.new()
	var shape: StuntsShape
	var paint_count := 1
	while true:
		if index != prev_index:
			var id := ids[index]
			var dir := StuntsData.car_dir(screen.data_dir, id)
			shape = StuntsData.load_car_chunk(dir, id, "car0")
			var car := CarData.load_car(dir, id)
			var res := ResFile.load_file(dir.path_join("CAR%s.RES" % id))
			paint_count = shape.num_paints if shape != null else 1
			wnd.reset_clip()
			wnd.clear(0)
			_draw_panels(wnd, config, car, Menus.text(res, "des"))
			if _sdcsel != null and _sdcsel.chunks.has("stop"):
				wnd.put_shape(StuntsSprite.parse(_sdcsel.chunks["stop"]))
			if opp_picture != null:
				wnd.put_transparent_at(opp_picture, 240, 0)
			elif human_sdosel != null:
				OpponentMenu.entry_picture(human, wnd, human_sdosel, screen.palette, Vector2i(240, 0))
			drawn = 0xFF
			if int(config[_k_paint]) >= paint_count:
				config[_k_paint] = 0
			if shape != null:
				_car.set_car(shape, int(config[_k_paint]))
			if first_blit != 0xFE:
				await screen.blit_to_video(wnd, first_blit)
				first_blit = 0xFE
			else:
				screen.video.copy_from(wnd)
			prev_index = index
			shown = true
			_car.rect.visible = shape != null
		rotation += rotation_delta
		if int(config[_k_paint]) >= paint_count:
			config[_k_paint] = 0
		if shape != null:
			_car.set_car(shape, int(config[_k_paint]))
		_show_picking([ids[index], int(config[_k_paint])])
		_car.set_rotation(rotation)
		if selected != drawn:
			if drawn != 0xFF:
				copy_rect(wnd, screen.video, 229, 317, 107, 197)
			_blink.reset()
			drawn = selected
		rotation_delta = _blink_frame(selected)
		await screen.frame()
		_car.layout(screen)
		menus.idle_counter += rotation_delta
		if menus.idle_counter > IDLE_TICKS:
			menus.idle_counter = 0
			menus.idle_expired += 1
		var key := screen.input_checking(rotation_delta)
		var hit := screen.hit_test(5, BUTTONS_X1, BUTTONS_X2, BUTTONS_Y1, BUTTONS_Y2)
		if hit != -1:
			selected = hit
		if menus.idle_expired != 0:
			selected = 0  # loc_125BA: Done, as if Enter was pressed
			key = MenuScreen.KEY_ENTER_CODE
		match key:
			MenuScreen.KEY_ENTER_CODE, MenuScreen.KEY_ESC_CODE, MenuScreen.KEY_SPACE_CODE:
				match selected:
					0:
						if shown:
							break
					1:
						index = 0 if index + 1 == ids.size() else index + 1
					2:
						index = ids.size() - 1 if index == 0 else index - 1
					3:
						config[_k_trans] = int(config[_k_trans]) ^ 1
						_transmission_button(wnd, config)
						_transmission_button(screen.video, config)
					4:
						config[_k_paint] = int(config[_k_paint]) + 1
			MenuScreen.KEY_UP_CODE:
				selected = 4 if selected == 0 else selected - 1
			MenuScreen.KEY_DOWN_CODE:
				selected = 0 if selected >= 4 else selected + 1
	config[_k_car] = ids[index]
	_show_picking([])
	menus.idle_expired = 0  # loc_12768: the main menu starts its own minute
	if cover != null:
		screen.remove_cover(cover)
	_car.free_nodes()
	_car = null


## A new car's screen: three panels, the graph's frame and labels, the five
## buttons, the acceleration curve and the description.
func _draw_panels(wnd: Bitmap8, config: Dictionary, car: CarData, description: String) -> void:
	draw_button(wnd, null, "", 0, 0x67, 0x140, 0x61, LIGHT, DARK, FACE, 0)
	draw_button(wnd, null, "", 5, 0x6D, 0x46, 0x55, LIGHT, DARK, FACE, 0)
	draw_button(wnd, null, "", 0x52, 0x6D, 0x8C, 0x55, LIGHT, DARK, FACE, 0)
	if _sdcsel != null and _sdcsel.chunks.has("grap"):
		wnd.put_shape(StuntsSprite.parse(_sdcsel.chunks["grap"]))
	for label in [["150", 0x73], ["100", 0x87], [" 50", 0x9B], ["  0", 0xAF]]:
		wnd.text(_fontn, label[0], 9, label[1], 0)
	wnd.text(_fontn, "0  20  40", 0x1A, 0xB9, 0)
	var font := screen.font
	for i in 3:
		draw_button(wnd, font, Menus.text(_misc, ["bdo", "bnx", "bla"][i]), BUTTONS_X1[i] + 1, BUTTONS_Y1[i] + 1, 0x56, 0x10, LIGHT, DARK, FACE, 0)
	_transmission_button(wnd, config)
	draw_button(wnd, font, Menus.text(_misc, "bco"), BUTTONS_X1[4] + 1, BUTTONS_Y1[4] + 1, 0x56, 0x10, LIGHT, DARK, FACE, 0)
	if car != null:
		_draw_curve(wnd, car)
	var y := 0x74
	for text_line in Menus.bracket_lines(description):
		if text_line != "":
			wnd.text(_fontn, text_line, 0x58, y, 0)
		y += _fontn.height()


func _transmission_button(bitmap: Bitmap8, config: Dictionary) -> void:
	var label := Menus.text(_misc, "bau" if int(config[_k_trans]) != 0 else "bma")
	draw_button(bitmap, screen.font, label, BUTTONS_X1[3] + 1, BUTTONS_Y1[3] + 1, 0x56, 0x10, LIGHT, DARK, FACE, 0)


## The acceleration curve: 800 ticks of update_car_speed, automatic, throttle
## held; tick i at x = 38 i / 800 + 28, y = 181 - mph * 64 / 150, until y < 117.
func _draw_curve(wnd: Bitmap8, car: CarData) -> void:
	var sim := CarSim.new(car)
	sim.automatic = true
	for i in 800:
		sim._update_speed(CarSim.INPUT_ACCELERATE)
		var mph := sim.speed >> 8
		var y := 0xB5 - (mph << 6) / 150
		if y < 0x75:
			break
		var x := 0x26 * i / 0x320 + 0x1C
		wnd.fill(x, y, 1, 1, GRAPH_COLOUR)
	sim.wheels.sim = null  # no Race to break the CarSim <-> CarWheels cycle


## draw_lines_unk(x, y, w, h, light, inner, dark): two light/dark bevel lines
## each side (light top and left), then one `inner` all round.
static func draw_bevel(b: Bitmap8, x: int, y: int, w: int, h: int, light: int, inner: int, dark: int) -> void:
	var r := x + w
	var bottom := y + h
	line(b, x, y, r, y, light)
	line(b, x + 1, y + 1, r - 1, y + 1, light)
	line(b, x + 2, y + 2, r - 2, y + 2, inner)
	line(b, x, y, x, bottom, light)
	line(b, x + 1, y + 1, x + 1, bottom - 1, light)
	line(b, x + 2, y + 2, x + 2, bottom - 2, inner)
	line(b, x, bottom, r, bottom, dark)
	line(b, x + 1, bottom - 1, r - 1, bottom - 1, dark)
	line(b, x + 2, bottom - 2, r - 2, bottom - 2, inner)
	line(b, r, y, r, bottom, dark)
	line(b, r - 1, y + 1, r - 1, bottom - 1, dark)
	line(b, r - 2, y + 2, r - 2, bottom - 2, inner)


## draw_button (seg008.asm): a w x h face with 3-pixel bevels, light top/left,
## dark bottom/right; the label's lines ("]" between) centred, 8 rows apart.
static func draw_button(b: Bitmap8, font: GameFont, label: String, x: int, y: int, w: int, h: int, light: int, dark: int, face: int, text_colour: int) -> void:
	var r := x + w
	var bottom := y + h
	b.fill(x, y, w, h, face)
	for k in 3:
		line(b, x + k, y + k, r - k, y + k, light)
	for k in 3:
		line(b, x + k, y + k, x + k, bottom - k, light)
	for k in 3:
		line(b, x + k, bottom - k, r - k, bottom - k, dark)
	for k in 3:
		line(b, r - k, y + k, r - k, bottom - k, dark)
	if font == null or label == "":
		return
	var lines := label.split("]")
	var top := _trunc_half(h - lines.size() * 8) + 1
	for i in lines.size():
		var tx := _trunc_half(w - font.text_width(lines[i])) + x
		b.text(font, lines[i], tx, i * 8 + y + top, text_colour)


## preRender_line for the button's straight lines, both ends drawn.
static func line(b: Bitmap8, x1: int, y1: int, x2: int, y2: int, colour: int) -> void:
	b.fill(mini(x1, x2), mini(y1, y2), absi(x2 - x1) + 1, absi(y2 - y1) + 1, colour)


static func _trunc_half(v: int) -> int:
	return -((-v) >> 1) if v < 0 else v >> 1


## sprite_set_1_size + sprite_putimage: a rectangle of `src` copied to `dst`.
static func copy_rect(src: Bitmap8, dst: Bitmap8, left: int, right: int, top: int, bottom: int) -> void:
	for py in range(top, mini(bottom, dst.height)):
		for px in range(left, mini(right, dst.width)):
			dst.pixels[py * dst.width + px] = src.pixels[py * src.width + px]


## mouse_timer_sprite_unk on the car menu's buttons.
func _blink_frame(selected: int) -> int:
	return _blink.frame(
		screen, BUTTONS_X1[selected], BUTTONS_Y1[selected], BUTTONS_X2[selected], BUTTONS_Y2[selected]
	)
