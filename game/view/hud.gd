class_name Hud
extends RefCounted
## The 2D picture drawn over the 3D view, in the original's 320x200 pixels: the dashboard, the race
## timer, "Fasten your Seatbelt!", the windscreen cracks, the water of a sinking car and the explosion.

var _view: TrackView
## The crash explosion (frame.c, shape_op_explosion).
var _explosion_sprite: TextureRect
## The windscreen cracks seen from inside (init_crak): the crack data, its picture and the line count that picture shows.
var crack: WindscreenCrack
var _crack_sprite: TextureRect
var _crack_shown := -1
var _dash_sprite: TextureRect
var _timer_sprite: TextureRect
var _timer_font: GameFont
var _seatbelt_sprite: TextureRect
var _seatbelt_font: GameFont
var _seatbelt_text := ""
## The water rising over the cockpit view when the car sinks (do_sinking).
var _sink_rect: ColorRect


func _init(view: TrackView) -> void:
	_view = view


## The overlays for this picture, after the car and the camera are placed.
func update() -> void:
	update_explosion()
	update_crack()
	update_sinking()
	update_dashboard()
	update_timer()


## The overlay layer and its sprites (all hidden until an update shows them).
func build() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 0
	_explosion_sprite = TextureRect.new()
	_explosion_sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_explosion_sprite.stretch_mode = TextureRect.STRETCH_SCALE
	_explosion_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_explosion_sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_explosion_sprite.visible = false
	layer.add_child(_explosion_sprite)
	_crack_sprite = TextureRect.new()
	_crack_sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_crack_sprite.stretch_mode = TextureRect.STRETCH_SCALE
	_crack_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_crack_sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crack_sprite.visible = false
	layer.add_child(_crack_sprite)
	_sink_rect = ColorRect.new()
	_sink_rect.color = _view.meshes.material_color(100)  # skybox_wat_color: word 0xC8 of the material color list
	_sink_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sink_rect.visible = false
	layer.add_child(_sink_rect)
	_timer_font = GameFont.load_file(_view.data_dir.path_join("FONTLED.FNT"))
	_timer_sprite = TextureRect.new()
	_timer_sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_timer_sprite.stretch_mode = TextureRect.STRETCH_SCALE
	_timer_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_timer_sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_timer_sprite.visible = false
	layer.add_child(_timer_sprite)
	_seatbelt_sprite = TextureRect.new()
	_seatbelt_sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_seatbelt_sprite.stretch_mode = TextureRect.STRETCH_SCALE
	_seatbelt_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_seatbelt_sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_seatbelt_sprite.visible = false
	layer.add_child(_seatbelt_sprite)
	_seatbelt_font = GameFont.load_file(_view.data_dir.path_join("FONTDEF.FNT"))
	var game_pre := ResFile.load_file(_view.data_dir.path_join("GAME.PRE"))
	if game_pre != null and game_pre.chunks.has("epre"):
		_seatbelt_text = game_pre.chunks["epre"].get_string_from_ascii()
	if _view.dashboard != null:
		# the dashboard's palette indices go through a palette lookup, drawn nearest-neighbour
		var shader := Shader.new()
		shader.code = """
shader_type canvas_item;
uniform sampler2D palette : filter_nearest;
void fragment() {
	vec4 t = texture(TEXTURE, UV);
	float index = floor(t.r * 255.0 + 0.5);
	COLOR = vec4(texture(palette, vec2((index + 0.5) / 256.0, 0.5)).rgb, t.a);
}
"""
		var palette := Image.create(256, 1, false, Image.FORMAT_RGBA8)
		for i in 256:
			palette.set_pixel(i, 0, _view.data.palette[i])
		var material := ShaderMaterial.new()
		material.shader = shader
		material.set_shader_parameter("palette", ImageTexture.create_from_image(palette))
		_dash_sprite = TextureRect.new()
		_dash_sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_dash_sprite.stretch_mode = TextureRect.STRETCH_SCALE
		_dash_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_dash_sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_dash_sprite.material = material
		_dash_sprite.visible = false
		layer.add_child(_dash_sprite)
	_view.add_child(layer)


## The race timer (frame.c, seg003.asm): while racing (game_inputmode not 0), in every camera
## mode, intro_draw_text puts "mm:ss" of the elapsed frames in FONTLED at (0x8C, roofbmpheight + 2),
## first in colour 0 one pixel right and down, then in dialog_fnt_colour (15). Drawn into a small
## picture whose top left is that spot, nearest-neighbour in original pixels.
func update_timer() -> void:
	if _timer_sprite == null or _timer_font == null:
		return
	_timer_sprite.visible = false
	_seatbelt_sprite.visible = false
	if _view.sim.input_mode == 0:
		# draw_ingame_text: while waiting at the start line (not during the start sequence, which
		# is replay mode 1) the "epre" text of GAME.PRE, centred by font_op2_alt, at y 0x5A in FONTDEF
		if not _view.sim.intro_active and _seatbelt_font != null and _seatbelt_text != "":
			var width := _seatbelt_font.text_width(_seatbelt_text)
			var x := (320 - width) >> 1  # sar of (320 - width) rounded towards zero
			_show_text(_seatbelt_sprite, _seatbelt_font, _seatbelt_text, x, 0x5A)
		return
	var text := GameFont.format_time(_view.sim.game_frame, CarSim.TICKS_PER_SECOND)
	_show_text(_timer_sprite, _timer_font, text, 0x8C, (_view.dashboard.roof_height if _view.dashboard != null else 0) + 2)


## intro_draw_text: `text` at (x, y) of the 320x200 picture, colour 0 one pixel right and down
## first, then dialog_fnt_colour (15). Drawn into a small picture, nearest-neighbour.
func _show_text(sprite: TextureRect, font: GameFont, text: String, x: int, y: int) -> void:
	var w := font.text_width(text) + 2
	var h := font.height() + 2
	var key := "%s|%d|%d" % [text, x, y]
	if sprite.get_meta("key", "") != key:
		sprite.set_meta("key", key)
		var idx := Image.create(w, h, false, Image.FORMAT_LA8)
		font.draw_text(idx, text, 1, 1, 0)
		font.draw_text(idx, text, 0, 0, 15)
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		for py in h:
			for px in w:
				var t := idx.get_pixel(px, py)
				if t.a > 0.5:
					img.set_pixel(px, py, _view.data.palette[roundi(t.r * 255.0)])
		sprite.texture = ImageTexture.create_from_image(img)
	var view := _view.get_viewport().get_visible_rect().size
	var px := _original_pixel()
	sprite.size = Vector2(w * px.x, h * px.y)
	sprite.position = Vector2((view.x - 320.0 * px.x) / 2.0 + x * px.x, y * px.y)
	sprite.visible = true


## The original draws in 320x200 pixels that the monitor stretches to 4:3, so
## one of its pixels is vh / 240 wide and vh / 200 tall here.
func _original_pixel() -> Vector2:
	var vh := _view.get_viewport().get_visible_rect().size.y
	return Vector2(vh / 240.0, vh / 200.0)


## The car's rectangle in original pixels as transformed_shape_op builds it
## (seg006.asm): it starts inverted (cliprect_unk) and grows to the projected
## vertices of every drawn polygon (two-sided or facing the camera,
## is_facing_camera), +1 on the right and bottom, and for each wheel to both cap
## centres plus or minus the nearer cap's larger radius + 1. Clipped to the view.
func _car_screen_rect() -> Rect2i:
	var px := _original_pixel()
	var view := _view.get_viewport().get_visible_rect().size
	var to_world := _view.car_view.node.global_transform
	var lo := Vector2i(9999, 9999)
	var hi := Vector2i(-1, -1)
	for prim in _view.car_view.shape.prims:
		var is_wheel: bool = prim.type == StuntsShape.PRIM_WHEEL
		if not is_wheel and (prim.type < 3 or prim.type > 10):
			continue
		var pts: Array[Vector2i] = []
		var behind := false
		for index in prim.indices:
			var w: Vector3 = to_world * ShapeMesh._to_godot(_view.car_view.shape.verts[index])
			if _view.camera.is_position_behind(w):
				behind = true
				break
			var p := _view.camera.unproject_position(w)
			pts.append(Vector2i(floori(p.x / px.x), floori(p.y / px.y)))
		if behind:
			continue
		if is_wheel:
			var d0 := pts[2] - pts[1]
			var d1 := pts[0] - pts[1]
			var near := 0 if d0.x * d1.y - d1.x * d0.y > 0 else 3
			var radius := maxi(roundi(Vector2(pts[near] - pts[near + 1]).length()), roundi(Vector2(pts[near] - pts[near + 2]).length())) + 1
			for c in [pts[0], pts[3]]:
				lo = lo.min(c - Vector2i(radius, radius))
				hi = hi.max(c + Vector2i(radius, radius) + Vector2i.ONE)
			continue
		if not (prim.flags & StuntsShape.PRIM_FLAG_TWOSIDED):
			var a := pts[0] - pts[1]
			var b := pts[2] - pts[1]
			if b.x * a.y - a.x * b.y <= 0:
				continue
		for p in pts:
			lo = lo.min(p)
			hi = hi.max(p + Vector2i.ONE)
	if lo.x > hi.x:
		return Rect2i()
	var clip := Rect2i(0, 0, ceili(view.x / px.x), 200)
	return Rect2i(lo, hi - lo).intersection(clip)


## frame.c, camera mode 0: after a crash (flag 1) init_crak draws the cracks in
## the windscreen, more of them as the frames since the crash (game_frame -
## game_pEndFrame) go by. The 3D view is the whole 320x200 picture here (no
## dashboard), drawn in the middle 4:3 of the window.
func update_crack() -> void:
	if _crack_sprite == null:
		return
	_crack_sprite.visible = false
	if _view.sim.camera.mode != 0 or crack == null or _view.sim.crash_state != 1:
		return
	var count := crack.line_count(_view.sim.game_frame - _view.sim.crash_frame, CarSim.TICKS_PER_SECOND)
	if count != _crack_shown:
		_crack_shown = count
		var rows := _view.drive_camera.view_rows()
		_crack_sprite.texture = ImageTexture.create_from_image(crack.render(count, rows.x, rows.y, _view.data.palette[15], _view.data.palette[0]))
	var view := _view.get_viewport().get_visible_rect().size
	var px := _original_pixel()
	_crack_sprite.size = Vector2(WindscreenCrack.WIDTH * px.x, WindscreenCrack.HEIGHT * px.y)
	_crack_sprite.position = Vector2((view.x - _crack_sprite.size.x) / 2.0, 0.0)
	_crack_sprite.visible = true


## frame.c, camera mode 0: with the car in water (flag 2) do_sinking fills the
## 3D view with the water colour from the bottom up, rows = height * frames / (4 *
## framespersec) with the frames since the crash capped at 4 * framespersec, so
## the screen is full after 4 seconds. The view is 200 original rows here (no dashboard).
func update_sinking() -> void:
	if _sink_rect == null:
		return
	_sink_rect.visible = false
	if _view.sim.camera.mode != 0 or _view.sim.crash_state != 2:
		return
	var limit := CarSim.TICKS_PER_SECOND * 4
	var frames := mini(_view.sim.game_frame - _view.sim.crash_frame, limit)
	var view_rows := _view.drive_camera.view_rows()
	var rows := view_rows.y * frames / limit
	if rows <= 0:
		return
	var view := _view.get_viewport().get_visible_rect().size
	var px := _original_pixel()
	_sink_rect.position = Vector2(0.0, (view_rows.x + view_rows.y - rows) * px.y)
	_sink_rect.size = Vector2(view.x, rows * px.y)
	_sink_rect.visible = true


## frame.c: while the player car is crashed (flag 1) and drawn, ex01-ex03 cycle
## every 4 game frames (`(game_frame >> 2) % 3`) over the car. The scale is the
## larger side of the car's rectangle * 256 / the sprite's width, the anchor
## the rectangle's centre, and the sprite is clipped to the rectangle
## (shape_op_explosion, StuntsSprite.blit).
func update_explosion() -> void:
	if _explosion_sprite == null:
		return
	_explosion_sprite.visible = false
	if _view.sim.crash_state != 1 or _view.sim.camera.mode == 0 or not _view.data.sprites.has("ex01"):
		return
	var rect := _car_screen_rect()
	if rect.size.x <= 0 or rect.size.y <= 0:
		return
	var sprite: StuntsSprite = _view.data.sprites["ex0%d" % ((_view.game_frame >> 2) % 3 + 1)]
	var scale := (maxi(rect.size.x, rect.size.y) << 8) / sprite.width
	var center := Vector2i((rect.position.x + rect.end.x) >> 1, (rect.position.y + rect.end.y) >> 1)
	var drawn := sprite.blit(scale, center.x, center.y, rect, _view.data.palette)
	if drawn.is_empty():
		return
	var px := _original_pixel()
	var image: Image = drawn.image
	_explosion_sprite.texture = ImageTexture.create_from_image(image)
	_explosion_sprite.position = Vector2(drawn.x * px.x, drawn.y * px.y)
	_explosion_sprite.size = Vector2(image.get_width() * px.x, image.get_height() * px.y)
	_explosion_sprite.visible = true


## The dashboard overlay for the first-person view, in the middle 4:3 of the window.
func update_dashboard() -> void:
	if _dash_sprite == null:
		return
	_dash_sprite.visible = _view.drive_camera.dash_visible()
	if not _view.drive_camera.dash_visible():
		return
	if _view.dashboard.update(_view.sim.steering_angle, _view.sim.speed, _view.sim.currpm, _view.sim.knob, _view.sim.changing_gear, _view.sim.gear_timer) or _dash_sprite.texture == null:
		_dash_sprite.texture = ImageTexture.create_from_image(_view.dashboard.image)
	var view := _view.get_viewport().get_visible_rect().size
	var px := _original_pixel()
	_dash_sprite.size = Vector2(Dashboard.WIDTH * px.x, Dashboard.HEIGHT * px.y)
	_dash_sprite.position = Vector2((view.x - _dash_sprite.size.x) / 2.0, 0.0)
