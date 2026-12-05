class_name MenuScreen
extends CanvasLayer
## The original's 320x200 menu screen (seg008.asm): picture, pointer, 100 Hz
## timer and input_checking, one pass per frame; a pixel is vh/240 x vh/200.

## Palette colours; where `layer` is set the 3D picture over them, where it
## is LAYER_HIRES the sharper picture (LAYER_SCENE_HIRES: 3D over that).
const SHADER := """
shader_type canvas_item;
uniform sampler2D palette_tex : filter_nearest;
uniform sampler2D layer_tex : filter_nearest;
uniform sampler2D scene_tex : filter_linear;
uniform sampler2D hires_tex : filter_nearest;
uniform bool has_layer = false;
uniform bool has_scene = false;
uniform bool see_through = false;
void fragment() {
	float i = texture(TEXTURE, UV).r;
	vec3 c = texture(palette_tex, vec2((i * 255.0 + 0.5) / 256.0, 0.5)).rgb;
	float a = 1.0;
	float v = has_layer ? texture(layer_tex, UV).r * 255.0 : 0.0;
	if (v > 1.5) {
		c = texture(hires_tex, UV).rgb;
	}
	if ((v > 0.5 && v < 1.5 || v > 2.5) && (has_scene || see_through)) {
		if (see_through) {
			a = 0.0;
		} else {
			vec4 s = texture(scene_tex, UV);
			c = mix(c, s.rgb, s.a);
		}
	}
	COLOR = vec4(c, a);
}
"""

## BIOS key codes as kb_get_char returns them (ASCII, or scan code << 8).
const KEY_ENTER_CODE := 0x0D
const KEY_ESC_CODE := 0x1B
const KEY_SPACE_CODE := 0x20
const KEY_UP_CODE := 0x4800
const KEY_DOWN_CODE := 0x5000
const KEY_LEFT_CODE := 0x4B00
const KEY_RIGHT_CODE := 0x4D00
const KEY_HOME_CODE := 0x4700
const KEY_END_CODE := 0x4F00
const KEY_INSERT_CODE := 0x5200
const KEY_DELETE_CODE := 0x5300
const KEY_PLUS_CODE := 0x2B
const KEY_MINUS_CODE := 0x2D
const KEY_SHIFT_F1_CODE := 0x5400

var data_dir := ""
## Keys, mouse buttons and devices' presses (Game.input; set before setup).
var input: InputRouter
var palette := PackedColorArray()
var video := Bitmap8.new()
## FONTDEF.FNT, the font set by font_set_fontdef (dialogs, menus).
var font: GameFont
## The mouse pointer's mask and picture (SDMAIN mmou, smou; load_palandcursor).
var _mmou: StuntsSprite
var _smou: StuntsSprite

## input_checking's state: kbormouse (the mouse was last used, its pointer
## shows), the mouse in original pixels, buttons (bit 0 left, bit 1 right).
var kbormouse := false
var mouse_x := 0
var mouse_y := 0
var mouse_buttons := 0
## kbjoyflags after input_checking: get_kb_or_joy_flags, plus 0x20 left / 0x10
## right mouse button while held (the replay panel reads it).
var kbjoyflags := 0
var _mouse_old := Vector3i(-1, -1, 0)
var _input_framecount := 0
## The process frame of the last input_checking: the screen waits for input.
var polled_frame := -1
## blit_to_video's dissolve is under way: the picture is not all drawn.
var dissolving := false
var _input_framecount2 := 0
var _input_framecounter := 0
var _mousebut_code := 0
var _keys: Array[int] = []
## Per entry of _keys: true for a keyboard key, false for a device's press.
var _typed: Array[bool] = []
## The last key read came from the keyboard or mouse, not an action press.
var last_key_typed := true

## The frame clock in microseconds (process time: --fixed-fps keeps timing).
var _clock_usec := 0
var _last_usec := 0
var _rest_usec := 0
var _rect: TextureRect
var _index_image: Image
var _texture: ImageTexture
var _layer_texture: ImageTexture
## Copies of the pixels and layer last uploaded, to skip an unchanged upload
## (copies, as an assigned packed array shares later element writes).
var _shown_pixels := PackedByteArray()
var _shown_layer := PackedByteArray()
var _sent_flags := []
var _hires_texture: ImageTexture
var _shown_hires_rev := -1
## The 3D picture shown where `video`'s layer is set (null: none).
var _scene: Texture2D
## Where `video`'s layer is set the screen is clear, showing the race's last
## picture, as the original's screen still holds it when the menus return.
var _see_through := false
var _back: ColorRect
## mmou's 0 pixels in smou's colours (mouse_draw_transparent's and-then-or as
## a transparent sprite), above everything, the car menu's 3D car too.
var _pointer: TextureRect
var _covers: Array[TextureRect] = []
## mouse_draw_*_check: the pointer taken off the screen (read_line).
var pointer_hidden := false


func setup(dir: String, game_palette: PackedColorArray) -> void:
	data_dir = dir
	palette = game_palette
	if input == null:
		input = InputRouter.new()
		add_child(input)
	font = GameFont.load_file(dir.path_join("FONTDEF.FNT"))
	_load_pointer()
	var back := ColorRect.new()
	back.color = Color.BLACK
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(back)
	_back = back
	_rect = TextureRect.new()
	_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = SHADER
	mat.set_shader_parameter("palette_tex", _palette_texture())
	_rect.material = mat
	add_child(_rect)
	_pointer = TextureRect.new()
	_pointer.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pointer.stretch_mode = TextureRect.STRETCH_SCALE
	_pointer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_pointer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pointer.z_index = 10
	_pointer.texture = _pointer_texture()
	add_child(_pointer)
	_layout()
	_update_mouse(get_viewport().get_mouse_position())
	# ported_stuntsmain_: input_do_checking twice, then kbormouse = 0 (no pointer)
	input_checking(1)
	input_checking(1)
	kbormouse = false
	refresh()


## `video` shown again, and the pointer when kbormouse (mouse_draw_transparent).
func refresh() -> void:
	if _texture == null or video.pixels != _shown_pixels:
		_shown_pixels = video.pixels.duplicate()
		_index_image = Image.create_from_data(320, 200, false, Image.FORMAT_R8, video.pixels)
		if _texture == null:
			_texture = ImageTexture.create_from_image(_index_image)
			_rect.texture = _texture
		else:
			_texture.update(_index_image)
	var mat := _rect.material as ShaderMaterial
	var show := (_scene != null or _see_through or video.hires != null) and not video.layer.is_empty()
	var flags := [show, _scene != null]
	if flags != _sent_flags:
		mat.set_shader_parameter("has_layer", flags[0])
		mat.set_shader_parameter("has_scene", flags[1])
		_sent_flags = flags
	if show and video.hires != null and video.hires_rev != _shown_hires_rev:
		_shown_hires_rev = video.hires_rev
		if _hires_texture == null or _hires_texture.get_size() != Vector2(video.hires.get_size()):
			_hires_texture = ImageTexture.create_from_image(video.hires)
			mat.set_shader_parameter("hires_tex", _hires_texture)
		else:
			_hires_texture.update(video.hires)
	if show and (_layer_texture == null or video.layer != _shown_layer):
		_shown_layer = video.layer.duplicate()
		var layer_image := Image.create_from_data(320, 200, false, Image.FORMAT_R8, video.layer)
		if _layer_texture == null:
			_layer_texture = ImageTexture.create_from_image(layer_image)
			mat.set_shader_parameter("layer_tex", _layer_texture)
		else:
			_layer_texture.update(layer_image)
	_layout()


## The screen is see-through (set_see_through).
func is_see_through() -> bool:
	return _see_through


## Clear where `video`'s layer is set: the race under it shows, no black border.
func set_see_through(on: bool) -> void:
	_see_through = on
	_back.visible = not on
	(_rect.material as ShaderMaterial).set_shader_parameter("see_through", on)


## The 3D picture for the layer of `video` (Bitmap8.layer), or null.
func set_scene(texture: Texture2D) -> void:
	_scene = texture
	(_rect.material as ShaderMaterial).set_shader_parameter("scene_tex", texture)


func _layout() -> void:
	var view := get_viewport().get_visible_rect().size
	var px := _pixel()
	var shown := ViewRegistry.original_rect(view)
	_rect.position = shown.position
	_rect.size = shown.size
	for c in _covers:
		var region: Rect2i = c.get_meta("region")
		c.position = _rect.position + Vector2(region.position) * px
		c.size = Vector2(region.size) * px
	if _pointer != null and _mmou != null:
		_pointer.visible = kbormouse and not pointer_hidden
		_pointer.size = Vector2(_mmou.width * px.x, _mmou.height * px.y)
		_pointer.position = to_screen(Vector2(mouse_x, mouse_y))


## `region` of the picture shown again above the layers at z_index `z` (the
## car menu's opponent picture over its car); it follows `video`.
func cover(region: Rect2i, z: int) -> TextureRect:
	var atlas := AtlasTexture.new()
	atlas.atlas = _texture
	atlas.region = Rect2(region)
	var r := TextureRect.new()
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.material = _rect.material
	r.texture = atlas
	r.z_index = z
	r.set_meta("region", region)
	add_child(r)
	_covers.append(r)
	_layout()
	return r


func remove_cover(r: TextureRect) -> void:
	_covers.erase(r)
	r.queue_free()


## A point of the 320x200 picture in window pixels.
func to_screen(p: Vector2) -> Vector2:
	var px := _pixel()
	return _rect.position + Vector2(p.x * px.x, p.y * px.y)


## One original pixel in window pixels (vh / 240 wide, vh / 200 tall).
func pixel_size() -> Vector2:
	return _pixel()


func _pixel() -> Vector2:
	return ViewRegistry.original_pixel(get_viewport().get_visible_rect().size)


## One pass of a menu loop: the picture shown, then the next frame.
func frame() -> void:
	refresh()
	await NextFrame.of(get_tree())
	# process_frame precedes every _process: the router's frame (devices, hooks)
	if input != null:
		input.update(get_process_delta_time())


## timer_get_delta: hundredths of a second since the last call (the timer
## interrupt runs at 1193182 / 11932 Hz, timer_setup_interrupt).
func timer_get_delta() -> int:
	var now := _clock_usec
	_rest_usec += now - _last_usec
	_last_usec = now
	var ticks := _rest_usec / 10000
	_rest_usec -= ticks * 10000
	return ticks


## timer_get_counter in microseconds (the frame clock).
func clock_usec() -> int:
	return _clock_usec


func _process(delta: float) -> void:
	_clock_usec += roundi(delta * 1000000.0)


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		var code := input.menu_code(event)
		if code != 0:
			_keys.append(code)
			_typed.append(true)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		_update_mouse(event.position)
		if event.relative == Vector2.ZERO:
			# the window appearing under the pointer, not a move of the mouse
			_mouse_old.x = mouse_x
			_mouse_old.y = mouse_y
	elif event is InputEventMouseButton:
		_update_mouse(event.position)


func _update_mouse(pos: Vector2) -> void:
	var px := _pixel()
	mouse_x = clampi(int((pos.x - _rect.position.x) / px.x), 0, 319)
	mouse_y = clampi(int(pos.y / px.y), 0, 199)


## kb_call_readchar_callback: the next key (devices' presses after the keys),
## or 0 (no mouse, no pointer).
func read_key() -> int:
	_take_device_codes()
	return _next_key() if not _keys.is_empty() else 0


func _take_device_codes() -> void:
	for code in input.take_codes():
		_keys.append(code)
		_typed.append(false)


func _next_key() -> int:
	last_key_typed = _typed.pop_front()
	return _keys.pop_front()


## get_kb_or_joy_flags: 0x10 Space (menu_select), 0x20 Enter (menu_accept);
## the arrows' bits are not needed here.
func kb_flags() -> int:
	var flags := 0
	if input.held("menu_select"):
		flags |= 0x10
	if input.held("menu_accept"):
		flags |= 0x20
	return flags


## input_checking(delta): the next key; the mouse shows its pointer until 500
## ticks idle; left gives Space, right Enter, every 20 ticks while held.
func input_checking(delta: int) -> int:
	polled_frame = Engine.get_process_frames()
	_input_framecount += delta
	if _input_framecount > 20000:
		_input_framecount -= 10000
		_input_framecount2 -= 10000
	var si := 0
	_take_device_codes()
	if not _keys.is_empty():
		si = _next_key()
		kbormouse = false
	# mouse_get_state: the buttons held now (a release during a race counts);
	# a device's pointer moves come on top
	mouse_buttons = input.pointer_buttons()
	var moved := input.take_pointer_motion()
	if moved != Vector2i.ZERO:
		mouse_x = clampi(mouse_x + moved.x, 0, 319)
		mouse_y = clampi(mouse_y + moved.y, 0, 199)
		_layout()
	if mouse_x != _mouse_old.x or mouse_y != _mouse_old.y or mouse_buttons != _mouse_old.z:
		_mouse_old.x = mouse_x
		_mouse_old.y = mouse_y
		kbormouse = true
		_input_framecounter = 0
	elif kbormouse:
		_input_framecounter += delta
		if _input_framecounter > 500:
			_input_framecounter = 0
			kbormouse = false
	if kbormouse:
		var press := false
		if mouse_buttons != _mouse_old.z:
			_mouse_old.z = mouse_buttons
			press = true
		elif mouse_buttons != 0 and _input_framecount2 + 20 < _input_framecount:
			press = true
		if press:
			if mouse_buttons & 1:
				_mousebut_code = KEY_SPACE_CODE
			elif mouse_buttons & 2:
				_mousebut_code = KEY_ENTER_CODE
			if _mousebut_code != 0:
				_input_framecount2 = _input_framecount
			_input_framecounter = 0
	kbjoyflags = kb_flags()
	if kbormouse:
		if mouse_buttons & 1:
			kbjoyflags |= 0x20
		elif mouse_buttons & 2:
			kbjoyflags |= 0x10
	if si == 0 and _mousebut_code != 0:
		si = _mousebut_code
		last_key_typed = true
		_mousebut_code = 0
	return si


## check_input: waits until Space, Enter and the mouse buttons are let go and
## the keyboard buffer is empty.
func check_input() -> void:
	while true:
		var busy := (kb_flags() & 0x30) != 0
		if not busy:
			busy = input_checking(timer_get_delta()) != 0
		if not busy:
			busy = kbormouse and (mouse_buttons & 3) != 0
		if not busy:
			return
		await frame()


## mouse_multi_hittest: the first rectangle (inclusive) holding the mouse
## while its pointer shows, or -1.
func hit_test(count: int, x1: Array, x2: Array, y1: Array, y2: Array) -> int:
	if not kbormouse:
		return -1
	for i in count:
		if x1[i] <= mouse_x and x2[i] >= mouse_x and y1[i] <= mouse_y and y2[i] >= mouse_y:
			return i
	return -1


## input_repeat_check(ticks): waits that long or for a key; the key, else 0.
func input_repeat_check(ticks: int) -> int:
	var waited := 0
	timer_get_delta()
	while ticks > waited:
		await frame()
		var d := timer_get_delta()
		waited += d
		var key := input_checking(d)
		if key != 0:
			return key
	return 0


## sprite_blit_to_video(wnd, mode): -2 at once, else four dissolve passes, one
## a frame (the original's as fast as it draws); a key ends it and is returned.
func blit_to_video(wnd: Bitmap8, mode: int) -> int:
	if mode == -2:
		video.copy_from(wnd)
		return 0
	dissolving = true
	for i in 4:
		var key := input_checking(timer_get_delta())
		if key != 0:
			video.copy_from(wnd)
			dissolving = false
			return key
		video.dissolve_pass(wnd, i)
		await frame()
	dissolving = false
	return 0


## A resource file of the game folder (file_load_resource type 2: .PVS).
func load_pvs(name: String) -> ResFile:
	return ResFile.load_file(data_dir.path_join(name.to_upper() + ".PVS"))


## SDMAIN.PVS's pointer sprites, when the file has them.
func _load_pointer() -> void:
	var main := ResFile.load_file(data_dir.path_join("SDMAIN.PVS"))
	if main != null and main.chunks.has("mmou") and main.chunks.has("smou"):
		_mmou = StuntsSprite.parse(main.chunks["mmou"])
		_smou = StuntsSprite.parse(main.chunks["smou"])


## The game folder's palette, font and pointer read again once the plugins'
## layers are there (GameFiles).
func reload_files(game_palette: PackedColorArray) -> void:
	palette = game_palette
	var f := GameFont.load_file(data_dir.path_join("FONTDEF.FNT"))
	if f != null:
		font = f
	_load_pointer()
	(_rect.material as ShaderMaterial).set_shader_parameter("palette_tex", _palette_texture())
	_pointer.texture = _pointer_texture()


func _palette_texture() -> ImageTexture:
	var pal := Image.create(256, 1, false, Image.FORMAT_RGB8)
	for i in 256:
		pal.set_pixel(i, 0, palette[i] if i < palette.size() else Color.BLACK)
	return ImageTexture.create_from_image(pal)


func _pointer_texture() -> ImageTexture:
	var img := _pointer_image()
	return ImageTexture.create_from_image(img) if img != null else null


func _pointer_image() -> Image:
	if _mmou == null or _smou == null or _smou.pixels.size() < _mmou.pixels.size():
		return null
	var img := Image.create(_mmou.width, _mmou.height, false, Image.FORMAT_RGBA8)
	for py in _mmou.height:
		for px in _mmou.width:
			var i := py * _mmou.width + px
			if _mmou.pixels[i] == 0:
				img.set_pixel(px, py, palette[_smou.pixels[i]])
	return img


## The screen as the original draws it, 320x200, with the pointer when shown.
func raw_frame() -> Image:
	var frame := video.to_image(palette)
	var pointer := _pointer_image()
	if pointer != null and kbormouse and not pointer_hidden:
		frame.convert(Image.FORMAT_RGBA8)
		frame.blend_rect(pointer, Rect2i(Vector2i.ZERO, pointer.get_size()), Vector2i(mouse_x, mouse_y))
		frame.convert(Image.FORMAT_RGB8)
	return frame


## Runs `fn` with the menu's key groups set to `groups`, then restores them.
static func with_groups(screen: MenuScreen, groups: PackedStringArray, fn: Callable) -> Variant:
	var saved := screen.input.menu_groups
	screen.input.menu_groups = groups
	var result: Variant = await fn.call()
	screen.input.menu_groups = saved
	return result
