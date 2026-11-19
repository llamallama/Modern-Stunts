class_name Hud
extends RefCounted
## The 2D picture drawn over the 3D view, in the original's 320x200 pixels: the dashboard, the race
## timer, the texts and arrows of draw_ingame_text, the windscreen cracks, the water of a sinking car and
## the explosion.

## The dashboard's palette indices go through a palette lookup, drawn nearest-neighbour.
const DASH_SHADER := """
shader_type canvas_item;
uniform sampler2D palette : filter_nearest;
void fragment() {
	vec4 t = texture(TEXTURE, UV);
	float index = floor(t.r * 255.0 + 0.5);
	COLOR = vec4(texture(palette, vec2((index + 0.5) / 256.0, 0.5)).rgb, t.a);
}
"""

var _view: TrackView
## The crash explosion (frame.c, shape_op_explosion).
var _explosion_sprite: TextureRect
var _opponent_explosion_sprite: TextureRect
## The windscreen cracks seen from inside (init_crak): the crack data, its picture and the line count that picture shows.
var crack: WindscreenCrack
var _crack_sprite: TextureRect
var _crack_shown := Vector3i(-1, -1, -1)  # the line count and view rows drawn
var _dash_sprite: TextureRect
## A split screen half narrower than 4:3: the dashboard picture scaled to the half's width, its rows
## above the dashboard's top (the roof, view_bottom) at the top and the rest at the bottom.
var _dash_top: TextureRect
var _dash_low: TextureRect
var _timer_sprite: TextureRect
var _timer_font: GameFont
var _seatbelt_sprite: TextureRect
var _seatbelt_font: GameFont
var _seatbelt_text := ""
## draw_ingame_text's racing messages: the turn arrow, "Wrong Way" and the penalty text.
var _arrow_sprite: TextureRect
var _wrong_way_sprite: TextureRect
var _penalty_sprite: TextureRect
var _wrong_way_text := ""
var _penalty_text := ""
## "Opponent Near" (text resource "opp") and its arrow.
var _near_text := ""
var _near_arrow_sprite: TextureRect
var _near_sprite: TextureRect
## GAME.PRE "rpl", blinking over a replay.
var _replay_text := ""
## GAME.PRE's "dm1" and "dm2" ("Professional Driver", "on Closed Circuit"), the idle demo's texts.
var _demo_texts := ["", ""]
var _replay_sprite: TextureRect
## The water rising over the cockpit view when the car sinks (do_sinking).
var _sink_rect: ColorRect


func _init(view: TrackView) -> void:
	_view = view


## The dashboard's sprite (null before build or with no dashboard), which a plugin may move or
## stretch after the Hud's update.
func dash_sprite() -> TextureRect:
	return _dash_sprite


## The overlays for this picture, after the car and the camera are placed.
func update() -> void:
	update_explosion()
	update_crack()
	update_sinking()
	update_dashboard()
	update_timer()
	update_messages()


## The overlay layer and its sprites (all hidden until an update shows them).
func build() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 0
	_explosion_sprite = _sprite(layer)
	_opponent_explosion_sprite = _sprite(layer)
	_crack_sprite = _sprite(layer)
	_sink_rect = ColorRect.new()
	_sink_rect.color = _view.meshes.material_color(100)  # skybox_wat_color: word 0xC8 of the material color list
	_sink_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sink_rect.visible = false
	layer.add_child(_sink_rect)
	_timer_font = GameFont.load_file(_view.data_dir.path_join("FONTLED.FNT"))
	_timer_sprite = _sprite(layer)
	_seatbelt_sprite = _sprite(layer)
	_seatbelt_font = GameFont.load_file(_view.data_dir.path_join("FONTDEF.FNT"))
	var game_pre := ResFile.load_file(_view.data_dir.path_join("GAME.PRE"))
	if game_pre != null and game_pre.chunks.has("epre"):
		_seatbelt_text = game_pre.chunks["epre"].get_string_from_ascii()
	# locate_text_res: textresprefix 'e' + "www" / "pen"
	if game_pre != null and game_pre.chunks.has("ewww"):
		_wrong_way_text = game_pre.chunks["ewww"].get_string_from_ascii()
	if game_pre != null and game_pre.chunks.has("epen"):
		_penalty_text = game_pre.chunks["epen"].get_string_from_ascii()
	if game_pre != null and game_pre.chunks.has("eopp"):
		_near_text = game_pre.chunks["eopp"].get_string_from_ascii()
	if game_pre != null and game_pre.chunks.has("erpl"):
		_replay_text = game_pre.chunks["erpl"].get_string_from_ascii()
	for i in 2:
		if game_pre != null and game_pre.chunks.has("edm%d" % (i + 1)):
			_demo_texts[i] = (game_pre.chunks["edm%d" % (i + 1)] as PackedByteArray).get_string_from_ascii()
	_replay_sprite = _sprite(layer)
	_arrow_sprite = _sprite(layer)
	_wrong_way_sprite = _sprite(layer)
	_near_arrow_sprite = _sprite(layer)
	_near_sprite = _sprite(layer)
	_penalty_sprite = _sprite(layer)
	if _view.dashboard != null:
		var shader := Shader.new()
		shader.code = DASH_SHADER
		var palette := Image.create(256, 1, false, Image.FORMAT_RGBA8)
		for i in 256:
			palette.set_pixel(i, 0, _view.data.palette[i])
		var material := ShaderMaterial.new()
		material.shader = shader
		material.set_shader_parameter("palette", ImageTexture.create_from_image(palette))
		_dash_sprite = _sprite(layer)
		_dash_sprite.material = material
		_dash_top = _sprite(layer)
		_dash_top.material = material
		_dash_low = _sprite(layer)
		_dash_low.material = material
	_view.add_child(layer)


## A hidden picture in original pixels (scaled, nearest-neighbour) on `layer`.
func _sprite(layer: CanvasLayer) -> TextureRect:
	var sprite := TextureRect.new()
	sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sprite.stretch_mode = TextureRect.STRETCH_SCALE
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sprite.visible = false
	layer.add_child(sprite)
	return sprite


## The race timer (frame.c, seg003.asm): while racing (game_inputmode not 0), in every camera
## mode, intro_draw_text puts "mm:ss" of the elapsed frames in FONTLED at (0x8C, roofbmpheight + 2),
## first in colour 0 one pixel right and down, then in dialog_fnt_colour (15). Drawn into a small
## picture whose top left is that spot, nearest-neighbour in original pixels.
func update_timer() -> void:
	if _timer_sprite == null or _timer_font == null:
		return
	_timer_sprite.visible = false
	_seatbelt_sprite.visible = false
	_replay_sprite.visible = false
	if _view.demo:
		# draw_ingame_text with idle_expired: GAME.PRE's "dm1" and "dm2" centred (font_op2_alt) at
		# y 0xAA and 0xB6 (intro_draw_text) instead of anything else
		if _seatbelt_font != null:
			for line in [[_seatbelt_sprite, _demo_texts[0], 0xAA], [_replay_sprite, _demo_texts[1], 0xB6]]:
				if line[1] != "":
					_show_text(line[0], _seatbelt_font, line[1], (320 - _seatbelt_font.text_width(line[1])) >> 1, line[2])
		return
	if _view.race.state.replaying:
		# draw_ingame_text with game_replay_mode 2: GAME.PRE's "rpl" at (0x138 - 8 * its length, 0x0F) in
		# FONTDEF for the first half of each second; no timer (frame.c draws it with game_replay_mode 0)
		var fps := _view.race.state.fps
		if fps >> 1 > _view.race.state.game_frame % fps and _seatbelt_font != null and _replay_text != "":
			_show_text(_replay_sprite, _seatbelt_font, _replay_text, 0x138 - 8 * _replay_text.length(), 0x0F)
		return
	if _view.race.state.input_mode == 0:
		# draw_ingame_text: while waiting at the start line (not during the start sequence, which
		# is replay mode 1) the "epre" text of GAME.PRE, centred by font_op2_alt, at y 0x5A in FONTDEF
		if not _view.race.state.intro_active and _seatbelt_font != null and _seatbelt_text != "":
			var width := _seatbelt_font.text_width(_seatbelt_text)
			var x := (320 - width) >> 1  # sar of (320 - width) rounded towards zero
			_show_text(_seatbelt_sprite, _seatbelt_font, _seatbelt_text, x, 0x5A)
		return
	# elapsed_time1 + elapsed_time2, which is game_frame here. DEVIATION (user's decision, until the
	# evaluation screen exists): once the race is over after the finish, where the original leaves
	# for that screen, the timer shows game_total_finish (the time with the penalty) and stays. With a
	# second player (CarSim.human, split screen) a car that has finished shows its time at once.
	var done := _view.race.state.race_over or (_view.race.opponent != null and _view.race.opponent.human)
	var frames := _view.sim.finish_frame if done and _view.sim.crash_state == 3 else _view.race.state.game_frame + _view.race.state.elapsed_time1
	var text := GameFont.format_time(frames, _view.race.state.fps)
	_view.fontled_recoloured = true  # intro_draw_text's font_set_unk: FONTLED's colour is dialog_fnt_colour from now on
	_show_text(_timer_sprite, _timer_font, text, 0x8C, (_view.dashboard.roof_height if _view.dashboard != null else 0) + 2)


## draw_ingame_text (seg003.asm, loc_1D2BE onwards) while racing (game_inputmode not 0): only with
## the camera in the car (cameramode 0, not following the opponent) and the car not crashed
## (car_crashBmpFlag 0). field_45D 1 / 2: SDGAME2's "left" / "righ" sprite at (0x94, 0x5D)
## (sprite_putimage_transparent, index 0xFF transparent); 3: "Wrong Way" centred at y 0x5D. Then,
## while show_penalty_counter is not 0, the "pen" text followed by format_frame_as_string(penalty_time)
## centred at y 0x66. Between them, field_45E 1 / 2 (opponent_op: the opponent is close): the "left"
## sprite at (0x44, 0x71) / the "righ" sprite at (0xE4, 0x71), and the "opp" text ("Opponent Near")
## centred at y 0x74. Left out: the copy protection text (passed_security is taken as passed).
func update_messages() -> void:
	if _arrow_sprite == null:
		return
	_arrow_sprite.visible = false
	_wrong_way_sprite.visible = false
	_near_arrow_sprite.visible = false
	_near_sprite.visible = false
	_penalty_sprite.visible = false
	var sim := _view.sim
	var race := _view.race
	if race.state.replaying or race.state.input_mode == 0 or _view.following_other() or _view.rig.mode != 0 or sim.crash_state != 0 or _seatbelt_font == null:
		return
	var guide := sim.guide
	if guide.state45d == 1 or guide.state45d == 2:
		var id := "left" if guide.state45d == 1 else "righ"
		if _view.data.sprites.has(id):
			_show_sprite(_arrow_sprite, id, 0x94, 0x5D)
	elif guide.state45d == 3 and _wrong_way_text != "":
		_show_centred(_wrong_way_sprite, _wrong_way_text, 0x5D)
	var near := race.state.opponent_near
	if near == 1 or near == 2:
		var id := "left" if near == 1 else "righ"
		if _view.data.sprites.has(id):
			_show_sprite(_near_arrow_sprite, id, 0x44 if near == 1 else 0xE4, 0x71)
		if _near_text != "":
			_show_centred(_near_sprite, _near_text, 0x74)
	if guide.show_penalty != 0 and _penalty_text != "":
		_show_centred(_penalty_sprite, _penalty_text + GameFont.format_time(guide.penalty_time, _view.race.state.fps), 0x66)


## font_op2_alt + intro_draw_text in the default font: `text` centred, x = (320 - width) / 2.
func _show_centred(sprite: TextureRect, text: String, y: int) -> void:
	var width := _seatbelt_font.text_width(text)
	_show_text(sprite, _seatbelt_font, text, (320 - width) >> 1, y)


## sprite_putimage_transparent: SDGAME2 sprite `id` with its top left at (x, y) of the 320x200
## picture, index 0xFF left out. Nearest-neighbour in original pixels.
func _show_sprite(sprite: TextureRect, id: String, x: int, y: int) -> void:
	var shape: StuntsSprite = _view.data.sprites[id]
	if sprite.get_meta("key", "") != id:
		sprite.set_meta("key", id)
		var img := Image.create(shape.width, shape.height, false, Image.FORMAT_RGBA8)
		for py in shape.height:
			for px in shape.width:
				var index := shape.pixels[px + py * shape.width]
				if index != StuntsSprite.TRANSPARENT:
					img.set_pixel(px, py, _view.data.palette[index])
		sprite.texture = ImageTexture.create_from_image(img)
	var view := _view.get_viewport().get_visible_rect().size
	var pixel := _original_pixel()
	sprite.size = Vector2(shape.width * pixel.x, shape.height * pixel.y)
	sprite.position = Vector2((view.x - 320.0 * pixel.x) / 2.0 + x * pixel.x, y * pixel.y)
	sprite.visible = true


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


## Puts the image on the sprite, refilling its texture when the size and format match.
static func _show_image(sprite: TextureRect, image: Image) -> void:
	var texture := sprite.texture as ImageTexture
	if texture != null and texture.get_size() == Vector2(image.get_size()) and texture.get_format() == image.get_format() and not image.has_mipmaps():
		texture.update(image)
	else:
		sprite.texture = ImageTexture.create_from_image(image)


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
func _car_screen_rect(car_view: CarView) -> Rect2i:
	var px := _original_pixel()
	var view := _view.get_viewport().get_visible_rect().size
	var to_world := car_view.node.global_transform
	var stretch := ShapeMesh.horizontal_stretch(_view.camera)
	var lo := Vector2i(9999, 9999)
	var hi := Vector2i(-1, -1)
	for prim in car_view.shape.prims:
		var is_wheel: bool = prim.type == StuntsShape.PRIM_WHEEL
		if not is_wheel and (prim.type < 3 or prim.type > 10):
			continue
		var pts: Array[Vector2i] = []
		var behind := false
		for index in prim.indices:
			var w: Vector3 = to_world * ShapeMesh._to_godot(car_view.shape.verts[index])
			if _view.camera.is_position_behind(w):
				behind = true
				break
			var p := _view.camera.unproject_position(w)
			p.x = view.x / 2.0 + (p.x - view.x / 2.0) * stretch  # as the shaders draw it (ShapeMesh.H_STRETCH)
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
	var car := _view.followed()  # frame.c: game_oEndFrame and the opponent's state while following it
	if _view.rig.mode != 0 or crack == null or car.crash_state != 1:
		return
	var count := crack.line_count(_view.race.state.game_frame - car.crash_frame, _view.race.state.fps)
	var rows := _view.drive_camera.view_rows()
	var key := Vector3i(count, rows.x, rows.y)
	if key != _crack_shown:
		_crack_shown = key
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
	var car := _view.followed()
	if _view.rig.mode != 0 or car.crash_state != 2:
		return
	var limit := _view.race.state.fps * 4
	var frames := mini(_view.race.state.game_frame - car.crash_frame, limit)
	var view_rows := _view.drive_camera.view_rows()
	var rows := view_rows.y * frames / limit
	if rows <= 0:
		return
	var view := _view.get_viewport().get_visible_rect().size
	var px := _original_pixel()
	_sink_rect.position = Vector2(0.0, (view_rows.x + view_rows.y - rows) * px.y)
	_sink_rect.size = Vector2(view.x, rows * px.y)
	_sink_rect.visible = true


## frame.c: while a car is crashed (flag 1) and drawn, ex01-ex03 cycle every 4 game frames
## (`(game_frame >> 2) % 3`) over it, the player's first, then the opponent's. The scale is the larger
## side of the car's rectangle * 256 / the sprite's width, the anchor the rectangle's centre, and the
## sprite is clipped to the rectangle (shape_op_explosion, StuntsSprite.blit).
func update_explosion() -> void:
	if _explosion_sprite == null:
		return
	var views: Array[CarView] = [_view.car_view, _view.opponent_view]
	var sprites: Array[TextureRect] = [_explosion_sprite, _opponent_explosion_sprite]
	for i in 2:
		sprites[i].visible = false
		var view := views[i]
		if view == null or i >= _view.race.cars.size() or not _view.data.sprites.has("ex01"):
			continue
		if _view.race.cars[i].crash_state != 1 or not view.node.visible:
			continue
		var rect := _car_screen_rect(view)
		if rect.size.x <= 0 or rect.size.y <= 0:
			continue
		var sprite: StuntsSprite = _view.data.sprites["ex0%d" % ((_view.game_frame >> 2) % 3 + 1)]
		var scale := (maxi(rect.size.x, rect.size.y) << 8) / sprite.width
		var center := Vector2i((rect.position.x + rect.end.x) >> 1, (rect.position.y + rect.end.y) >> 1)
		var drawn := sprite.blit(scale, center.x, center.y, rect, _view.data.palette)
		if drawn.is_empty():
			continue
		var px := _original_pixel()
		var image: Image = drawn.image
		_show_image(sprites[i], image)
		sprites[i].position = Vector2(drawn.x * px.x, drawn.y * px.y)
		sprites[i].size = Vector2(image.get_width() * px.x, image.get_height() * px.y)
		sprites[i].visible = true


## The dashboard overlay for the first-person view, in the middle 4:3 of the window; in a split
## screen half narrower than 4:3 (TrackView.split) scaled to the half's width instead, the rows above
## the dashboard's top (the roof) at the half's top and the dashboard at its bottom.
func update_dashboard() -> void:
	if _dash_sprite == null:
		return
	var shown := _view.drive_camera.dash_visible()
	_dash_sprite.visible = shown
	_dash_top.visible = false
	_dash_low.visible = false
	if not shown:
		return
	if _view.dashboard.update(_view.sim.steering_angle, _view.sim.speed, _view.sim.currpm, _view.sim.knob, _view.sim.changing_gear, _view.sim.gear_timer) or _dash_sprite.texture == null:
		_show_image(_dash_sprite, _view.dashboard.image)
	var view := _view.get_viewport().get_visible_rect().size
	if _view.split != "" and view.x * 3.0 < view.y * 4.0:
		var w := view.x / Dashboard.WIDTH
		var h := w * 240.0 / 200.0  # an original pixel 1.2 times as tall as wide
		var cut := clampi(_view.dashboard.view_bottom, 0, Dashboard.HEIGHT)
		_dash_sprite.visible = false
		_piece(_dash_top, Rect2(0, 0, Dashboard.WIDTH, cut), Vector2.ZERO, Vector2(view.x, cut * h))
		_piece(_dash_low, Rect2(0, cut, Dashboard.WIDTH, Dashboard.HEIGHT - cut), Vector2(0.0, view.y - (Dashboard.HEIGHT - cut) * h), Vector2(view.x, (Dashboard.HEIGHT - cut) * h))
		return
	var px := _original_pixel()
	_dash_sprite.size = Vector2(Dashboard.WIDTH * px.x, Dashboard.HEIGHT * px.y)
	_dash_sprite.position = Vector2((view.x - _dash_sprite.size.x) / 2.0, 0.0)


## Rows `region` of the dashboard's picture on `sprite` at `at`, `size` in window pixels.
func _piece(sprite: TextureRect, region: Rect2, at: Vector2, size: Vector2) -> void:
	if region.size.y <= 0.0:
		return
	var atlas := sprite.texture as AtlasTexture
	if atlas == null:
		atlas = AtlasTexture.new()
		sprite.texture = atlas
	if atlas.atlas != _dash_sprite.texture:
		atlas.atlas = _dash_sprite.texture
	if atlas.region != region:
		atlas.region = region
	sprite.position = at
	sprite.size = size
	sprite.visible = true
