class_name OpponentMenu
extends RefCounted
## run_opponent_menu (asmorig/seg000.asm): SDOSEL's "scrn", the driver's picture and the "clip" over
## it, the driver's "des" text from OPPn (MISC's "rac" for the clock) in FONTN, and the buttons
## Last, Next, Clock, Car and Done along the bottom, picked with Left/Right or the mouse; Enter,
## Space and Esc press the picked one. Car opens the car menu for the opponent's car (not for the
## clock, whose Car button is skipped). Done gives a new opponent the player's car in the other
## paint; the clock clears the opponent's car.
## With a plugin that drives the opponent's car (SimRegistry.drive_opponent; not in the original) a
## seventh entry follows the six drivers, the second player (Menus.human_entry: a picture in a
## driver's frame, dark red with a person's silhouette, human_picture; its text): gameconfig human_opponent, the opponent its stand-in driver; a driver picked
## races as the computer.

## opponentmenu_buttons_* (dseg).
const BUTTONS_X1 := [20, 76, 132, 188, 244]
const BUTTONS_X2 := [76, 132, 188, 244, 300]
const BUTTONS_Y1 := [177, 177, 177, 177, 177]
const BUTTONS_Y2 := [197, 197, 197, 197, 197]
## The buttons' left edges for draw_button, and their texts in MISC.
const BUTTON_LEFT := [0x15, 0x4D, 0x85, 0xBD, 0xF5]
const BUTTON_TEXTS := ["bla", "bnx", "bcl", "bca", "bdo"]
const CAR_BUTTON := 3
## The drivers Last and Next go round (game_opponenttype 1-6; 0 is the clock).
const DRIVERS := 6
## The second player's place after them (human_entry), shown only here.
const HUMAN := DRIVERS + 1
## Its picture's background (the palette's colour nearest) and silhouette (palette index 0, black).
const HUMAN_BACK := Color(0.42, 0.0, 0.0)
const HUMAN_INK := 0
## A driver picture's frame: 2 white pixels round it, 2 of shadow beyond its right edge.
const FRAME := 2
const SHADOW := 2

var screen: MenuScreen
var menus: Menus
var _blink_time := 0
var _blink_colour := 0


func _init(owner: Menus) -> void:
	menus = owner
	screen = owner.screen


func run(config: Dictionary) -> void:
	var misc := ResFile.load_file(screen.data_dir.path_join("MISC.PRE"))
	var sdosel := screen.load_pvs("sdosel")
	var fontn := GameFont.load_file(screen.data_dir.path_join("FONTN.FNT"))
	var selected := 0  # var_1C
	var shown_type := 0xFF  # var_1E
	var first_blit := 0xFF  # var_4
	var blitted := 0xFF  # var_14
	_blink_time = 0
	_blink_colour = 0
	var wnd := Bitmap8.new()
	while true:
		var entry := menus.human_entry()
		if bool(config["human_opponent"]) and (entry.is_empty() or int(config["opponent"]) == 0):
			config["human_opponent"] = false  # its plugin was switched off
		var last := HUMAN if not entry.is_empty() else DRIVERS
		var type := HUMAN if bool(config["human_opponent"]) else int(config["opponent"])
		if shown_type != type:
			var opp_res: ResFile = null
			if type != 0 and type != HUMAN:
				var driver := OpponentData.load_driver(screen.data_dir, type)
				opp_res = driver.res if driver != null else null
			wnd = Bitmap8.new()
			shown_type = type
			blitted = 0xFF
			wnd.clear(0)
			wnd.put_shape_transparent(StuntsSprite.parse(sdosel.chunks["scrn"]))
			for i in 5:
				CarMenu.draw_button(wnd, screen.font, Menus.text(misc, BUTTON_TEXTS[i]), BUTTON_LEFT[i], BUTTONS_Y1[i] + 1, 0x36, 0x12, CarMenu.LIGHT, CarMenu.DARK, CarMenu.FACE, 0)
			if type == HUMAN:
				human_picture(wnd, sdosel, screen.palette, entry.get("silhouette") as Image)
			else:
				wnd.put_shape_transparent(StuntsSprite.parse(sdosel.chunks["opp%d" % type]))
			wnd.put_shape_transparent(StuntsSprite.parse(sdosel.chunks["clip"]))
			var description := Menus.text(opp_res, "des") if opp_res != null else Menus.text(misc, "rac")
			if type == HUMAN:
				description = str(entry["text"])
			var line := ""
			var y := 0
			for c in description:
				if c == "]":
					if line != "":
						wnd.text(fontn, line, 0x0C, y + 0x21, 0)
					line = ""
					y += fontn.height()
				else:
					line += c
		if blitted != selected:
			blitted = selected
			await screen.blit_to_video(wnd, first_blit)
			first_blit = -2
			screen.timer_get_delta()
			_blink_time = 0
			_blink_colour = 0
		var delta := _blink_frame(selected)
		await screen.frame()
		var key := screen.input_checking(delta)
		var hit := screen.hit_test(5, BUTTONS_X1, BUTTONS_X2, BUTTONS_Y1, BUTTONS_Y2)
		if hit != -1 and not (type == 0 and hit == CAR_BUTTON):
			selected = hit
		match key:
			MenuScreen.KEY_ENTER_CODE, MenuScreen.KEY_ESC_CODE, MenuScreen.KEY_SPACE_CODE:
				match selected:
					0:
						_pick(config, last if type - 1 < 1 else type - 1, entry)
					1:
						_pick(config, 1 if type + 1 > last else type + 1, entry)
					2:
						_pick(config, 0, entry)
					3:
						if type != 0:
							await screen.check_input()
							menus.show_waiting()
							await screen.frame()
							await menus.open("opponent_car", config)
							shown_type = 0xFF
					4:
						if type != 0:
							if str(config["opp_car"]) == "":
								config["opp_car"] = config["car"]
								config["opp_paint"] = (int(config["paint"]) & 1) ^ 1
								config["opp_transmission"] = 0
						else:
							config["opp_car"] = ""
						break
			MenuScreen.KEY_LEFT_CODE:
				selected = 4 if selected == 0 else selected - 1
				if type == 0 and selected == CAR_BUTTON:
					selected -= 1
			MenuScreen.KEY_RIGHT_CODE:
				selected = 0 if selected >= 4 else selected + 1
				if type == 0 and selected == CAR_BUTTON:
					selected += 1


## Entry `slot` picked: the clock (0), a driver (1-6) or the second player (HUMAN: its stand-in driver).
static func _pick(config: Dictionary, slot: int, entry: Dictionary) -> void:
	config["human_opponent"] = slot == HUMAN
	config["opponent"] = int(entry["stand_in"]) if slot == HUMAN else slot


## The second player's picture where a driver's stands, or with its top left at `at`: a driver's
## (`sdosel`'s opp1) white frame and shadow, inside it dark red (the nearest of `palette`) with a
## person's silhouette in black: `mask`'s (the entry's "silhouette": an Image stretched over the
## inside, a pixel the person where more than half its share of the mask is opaque), else a head and
## shoulders drawn here.
static func human_picture(wnd: Bitmap8, sdosel: ResFile, palette: PackedColorArray, mask: Image = null, at := Vector2i(-1, -1)) -> void:
	var sprite := StuntsSprite.parse(sdosel.chunks["opp1"])
	var back := _nearest(palette, HUMAN_BACK)
	var w := sprite.width
	var h := sprite.height
	var inner := Rect2i(FRAME, FRAME, w - 2 * FRAME - SHADOW, h - 2 * FRAME)
	var cx := inner.position.x + inner.size.x / 2.0
	var top := float(inner.position.y)
	var iw := float(inner.size.x)
	var ih := float(inner.size.y)
	# a head (round on screen: a pixel is 1.2 times as tall as wide), a short neck, and broad shoulders,
	# the top of a wide squarish ellipse the frame's bottom cuts
	var head := Vector2(cx, top + ih * 0.37)
	var head_r := iw * 0.22
	var body := Vector2(cx, top + ih)
	var body_r := Vector2(iw * 0.46, ih * 0.38)
	if mask != null and not mask.is_empty():
		var m := mask.duplicate() as Image
		m.convert(Image.FORMAT_RGBA8)
		m.resize(inner.size.x, inner.size.y, Image.INTERPOLATE_BILINEAR)  # each pixel its share of the mask
		for y in inner.size.y:
			for x in inner.size.x:
				var i := (inner.position.y + y) * w + inner.position.x + x
				sprite.pixels[i] = HUMAN_INK if m.get_pixel(x, y).a > 0.5 else back
		_put(wnd, sprite, at)
		return
	for y in range(inner.position.y, inner.end.y):
		for x in range(inner.position.x, inner.end.x):
			var p := Vector2(x + 0.5, y + 0.5)
			var in_head := pow((p.x - head.x) / head_r, 2) + pow((p.y - head.y) * 1.2 / head_r, 2) <= 1.0
			var in_neck := absf(p.x - cx) <= iw * 0.1 and p.y >= head.y and p.y <= top + ih * 0.64
			var in_body := pow(absf(p.x - body.x) / body_r.x, 4) + pow(absf(p.y - body.y) / body_r.y, 2.5) <= 1.0
			sprite.pixels[y * w + x] = HUMAN_INK if in_head or in_neck or in_body else back
	_put(wnd, sprite, at)


static func _put(wnd: Bitmap8, sprite: StuntsSprite, at: Vector2i) -> void:
	if at.x < 0:
		wnd.put_shape_transparent(sprite)
	else:
		wnd.put_transparent_at(sprite, at.x, at.y)


## The index of `palette`'s colour nearest `colour`.
static func _nearest(palette: PackedColorArray, colour: Color) -> int:
	var best := 0
	var best_d := INF
	for i in mini(palette.size(), 256):
		var c := palette[i]
		var d := Vector3(c.r - colour.r, c.g - colour.g, c.b - colour.b).length_squared()
		if d < best_d:
			best_d = d
			best = i
	return best


## mouse_timer_sprite_unk on the opponent menu's buttons.
func _blink_frame(selected: int) -> int:
	var delta := screen.timer_get_delta()
	_blink_time += delta
	while _blink_time > 60:
		_blink_time -= 60
	var colour := Menus.FRAME_COLOUR_A if _blink_time > 30 else Menus.FRAME_COLOUR_B
	if _blink_colour != colour:
		_blink_colour = colour
		screen.video.frame(BUTTONS_X1[selected], BUTTONS_Y1[selected], BUTTONS_X2[selected], BUTTONS_Y2[selected], colour)
	return delta
