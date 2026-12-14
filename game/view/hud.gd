class_name Hud
extends RefCounted
## The 2D overlay in the original's 320x200 pixels: dashboard, timer,
## draw_ingame_text, windscreen cracks, sinking water and explosions.

## The dashboard image holds palette indices.
const DASH_SHADER := """
shader_type canvas_item;
uniform sampler2D palette : filter_nearest;
void fragment() {
	vec4 t = texture(TEXTURE, UV);
	float index = floor(t.r * 255.0 + 0.5);
	COLOR = vec4(texture(palette, vec2((index + 0.5) / 256.0, 0.5)).rgb, t.a);
}
"""
## Dashboard.edge over the view: its colour index, the palette entry nearest
## the colour behind, ANDs with the mask (R), then ORs with the top (G).
const EDGE_SHADER := """
shader_type canvas_item;
uniform sampler2D behind : hint_screen_texture, filter_nearest;
uniform sampler2D palette : filter_nearest;
void fragment() {
	ivec2 edge = ivec2(texture(TEXTURE, UV).rg * 255.0 + 0.5);
	// Dashboard._mixes in GLSL: change both together
	if (edge.x == 0 || (edge.x == 255 && edge.y == 0))
		discard;
	vec3 colour = texture(behind, SCREEN_UV).rgb;
	vec3 first = texelFetch(palette, ivec2(0, 0), 0).rgb - colour;
	int best = 0;
	float best_distance = dot(first, first);
	for (int i = 1; i < 256; i++) {
		vec3 d = texelFetch(palette, ivec2(i, 0), 0).rgb - colour;
		if (dot(d, d) < best_distance) {
			best_distance = dot(d, d);
			best = i;
		}
	}
	int index = (best & edge.x) | edge.y;
	COLOR = vec4(texelFetch(palette, ivec2(index, 0), 0).rgb, 1.0);
}
"""

var _view: TrackView
## Not in the original: the timer stops at the car's own finish, not race over.
var finish_at_once := false
var _explosion_sprite: TextureRect
var _opponent_explosion_sprite: TextureRect
## Each explosion's last [sprite, clip] and what blit drew.
var _explosion_keys := [[], []]
var _explosion_drawn := [{}, {}]
## init_crak's windscreen cracks.
var crack: WindscreenCrack
var _crack_sprite: TextureRect
var _crack_shown := Vector3i(-1, -1, -1)  # the line count and view rows drawn
var _dash_sprite: TextureRect
## Dashboard.edge, over the view's effects and under the dashboard (seg005),
## with the screen copy it reads; null unless the edge mixes.
var _edge_sprite: TextureRect
var _edge_copy: BackBufferCopy
var _timer_sprite: TextureRect
var _timer_font: GameFont
var _seatbelt_sprite: TextureRect
var _seatbelt_font: GameFont
var _seatbelt_text := ""
var _arrow_sprite: TextureRect
var _wrong_way_sprite: TextureRect
var _penalty_sprite: TextureRect
var _wrong_way_text := ""
var _penalty_text := ""
var _near_text := ""
var _near_arrow_sprite: TextureRect
var _near_sprite: TextureRect
var _replay_text := ""
## The idle demo's texts ("Professional Driver", "on Closed Circuit").
var _demo_texts := ["", ""]
var _replay_sprite: TextureRect
var _sink_rect: ColorRect


func _init(view: TrackView) -> void:
	_view = view


## Null without a dashboard.
func dash_sprite() -> TextureRect:
	return _dash_sprite


## After the car and the camera are placed.
func update() -> void:
	update_explosion()
	update_crack()
	update_sinking()
	update_dashboard()
	update_timer()
	update_messages()


func build() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 0
	_explosion_sprite = _sprite(layer)
	_opponent_explosion_sprite = _sprite(layer)
	_crack_sprite = _sprite(layer)
	_sink_rect = ColorRect.new()
	_sink_rect.color = _view.meshes.material_color(100)  # skybox_wat_color (word 0xC8 of the list)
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
		var palette := _palette_texture()
		if _view.dashboard.edge_mixes:
			_edge_copy = BackBufferCopy.new()
			_edge_copy.copy_mode = BackBufferCopy.COPY_MODE_RECT
			layer.add_child(_edge_copy)
			_edge_sprite = _sprite(layer)
			_edge_sprite.material = _material(EDGE_SHADER, palette)
			_edge_sprite.texture = ImageTexture.create_from_image(_view.dashboard.edge)
		_dash_sprite = _sprite(layer)
		_dash_sprite.material = _material(DASH_SHADER, palette)
	_view.add_child(layer)


func _palette_texture() -> ImageTexture:
	var palette := Image.create(256, 1, false, Image.FORMAT_RGBA8)
	for i in 256:
		palette.set_pixel(i, 0, _view.data.palette[i])
	return ImageTexture.create_from_image(palette)


static func _material(code: String, palette: ImageTexture) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = code
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("palette", palette)
	return material


func _sprite(layer: CanvasLayer) -> TextureRect:
	var sprite := TextureRect.new()
	sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sprite.stretch_mode = TextureRect.STRETCH_SCALE
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sprite.visible = false
	layer.add_child(sprite)
	return sprite


## frame.c: while racing, in every mode, intro_draw_text's "mm:ss" in FONTLED
## at (0x8C, roofbmpheight + 2); before that the demo, replay and start texts.
func update_timer() -> void:
	if _timer_sprite == null or _timer_font == null:
		return
	_timer_sprite.visible = false
	_seatbelt_sprite.visible = false
	_replay_sprite.visible = false
	if _view.demo:
		# draw_ingame_text with idle_expired: "dm1", "dm2" centred at y 0xAA, 0xB6
		if _seatbelt_font != null:
			for line in [[_seatbelt_sprite, _demo_texts[0], 0xAA], [_replay_sprite, _demo_texts[1], 0xB6]]:
				if line[1] != "":
					_show_centred(line[0], line[1], line[2])
		return
	if _view.race.state.replaying and not _view.race_rewinding():
		# draw_ingame_text, game_replay_mode 2: "rpl" blinks, half of each second;
		# frame.c draws the timer only in replay mode 0. A rewind shows the timer.
		var fps := _view.race.state.fps
		if fps >> 1 > _view.race.state.game_frame % fps and _seatbelt_font != null and _replay_text != "":
			_show_text(_replay_sprite, _seatbelt_font, _replay_text, 0x138 - 8 * _replay_text.length(), 0x0F)
		return
	if _view.race.state.input_mode == 0:
		# draw_ingame_text: "epre" while waiting at the start line, not during the
		# start sequence (replay mode 1)
		if not _view.race.state.intro_active and _seatbelt_font != null and _seatbelt_text != "":
			_show_centred(_seatbelt_sprite, _seatbelt_text, 0x5A)
		return
	# elapsed_time1 + elapsed_time2 (game_frame here). DEVIATION: after race over
	# the timer holds the finish time, where the original leaves for evaluation
	var done := _view.race.state.race_over or finish_at_once
	var frames := _view.sim.finish_frame if done and _view.sim.crash_state == 3 else _view.race.state.game_frame + _view.race.state.elapsed_time1
	var text := GameFont.format_time(frames, _view.race.state.fps)
	_view.fontled_recoloured = true  # intro_draw_text's font_set_unk
	_show_text(_timer_sprite, _timer_font, text, 0x8C, (_view.dashboard.roof_height if _view.dashboard != null else 0) + 2)


## draw_ingame_text (seg003 loc_1D2BE) while racing in the cockpit, not crashed.
## Left out: the copy protection text (passed_security taken as passed).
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


## font_op2_alt + intro_draw_text in FONTDEF; in a view narrower than the text
## (never 4:3), shrunk to the view's width about its own centre.
func _show_centred(sprite: TextureRect, text: String, y: int) -> void:
	var width := _seatbelt_font.text_width(text)
	_show_text(sprite, _seatbelt_font, text, (320 - width) >> 1, y)
	var view_w := _view.get_viewport().get_visible_rect().size.x
	var full := sprite.size
	if full.x > view_w:
		sprite.size = full * (view_w / full.x)
		sprite.position = Vector2(0.0, sprite.position.y + (full.y - sprite.size.y) / 2.0)


## sprite_putimage_transparent: index 0xFF left out.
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
	sprite.position = Vector2(_inside(view.x, ViewRegistry.original_rect(view).position.x + x * pixel.x, sprite.size.x), y * pixel.y)
	sprite.visible = true


## intro_draw_text: colour 0 one pixel right and down, then dialog_fnt_colour.
func _show_text(sprite: TextureRect, font: GameFont, text: String, x: int, y: int) -> void:
	var key := "%s|%d|%d" % [text, x, y]
	if sprite.get_meta("key", "") != key:
		sprite.set_meta("key", key)
		var img := font.shadowed_image(text, _view.data.palette, 15, 0)
		sprite.texture = ImageTexture.create_from_image(img)
	var view := _view.get_viewport().get_visible_rect().size
	var px := _original_pixel()
	sprite.size = sprite.texture.get_size() * px
	sprite.position = Vector2(_inside(view.x, ViewRegistry.original_rect(view).position.x + x * px.x, sprite.size.x), y * px.y)
	sprite.visible = true


## `x` moved so that `width` from it stays within a view `view_w` wide (a view
## narrower than 4:3 crops the 320-wide picture's sides).
static func _inside(view_w: float, x: float, width: float) -> float:
	return clampf(x, 0.0, view_w - width) if width <= view_w else x


## Refills the texture in place when size and format match.
static func _show_image(sprite: TextureRect, image: Image) -> void:
	var texture := sprite.texture as ImageTexture
	if texture != null and texture.get_size() == Vector2(image.get_size()) and texture.get_format() == image.get_format() and not image.has_mipmaps():
		texture.update(image)
	else:
		sprite.texture = ImageTexture.create_from_image(image)


## 320x200 stretched to 4:3: a pixel is vh / 240 wide and vh / 200 tall.
func _original_pixel() -> Vector2:
	return ViewRegistry.original_pixel(_view.get_viewport().get_visible_rect().size)


## transformed_shape_op (seg006): drawn polygons' vertices, +1 right and bottom;
## wheels: both cap centres +- the nearer cap's larger radius + 1.
func _car_screen_rect(car_view: CarView) -> Rect2i:
	var px := _original_pixel()
	var view := _view.get_viewport().get_visible_rect().size
	var to_world := car_view.node.global_transform
	var stretch := ShapeMesh.horizontal_stretch(_view.camera)
	var lo := Vector2i(9999, 9999)
	var hi := Vector2i(-1, -1)
	for prim in car_view.shape.prims:
		var is_wheel: bool = prim.type == StuntsShape.PRIM_WHEEL
		if not is_wheel and not StuntsShape.is_polygon(prim.type):
			continue
		var pts: Array[Vector2i] = []
		var behind := false
		for index in prim.indices:
			var w: Vector3 = to_world * ShapeMesh.to_scene(car_view.shape.verts[index])
			if _view.camera.is_position_behind(w):
				behind = true
				break
			var p := _view.camera.unproject_position(w)
			p.x = view.x / 2.0 + (p.x - view.x / 2.0) * stretch  # as the shaders draw it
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


## frame.c, mode 0, crash state 1: init_crak's cracks, more as the frames since
## the crash (game_frame - game_pEndFrame) go by.
func update_crack() -> void:
	if _crack_sprite == null:
		return
	_crack_sprite.visible = false
	var car := _view.followed()  # frame.c uses the opponent's while following it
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


## frame.c, mode 0, crash state 2: do_sinking fills the 3D view from the bottom,
## full after 4 seconds.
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


## frame.c shape_op_explosion: ex01-ex03 over a drawn car in crash state 1,
## scaled to its rectangle's larger side, centred and clipped to it.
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
		var key := [sprite, rect]
		if key != _explosion_keys[i]:
			_explosion_keys[i] = key
			var fresh := sprite.blit(scale, center.x, center.y, rect, _view.data.palette)
			_explosion_drawn[i] = fresh
			if not fresh.is_empty():
				_show_image(sprites[i], fresh.image)
		var drawn: Dictionary = _explosion_drawn[i]
		if drawn.is_empty():
			continue
		var px := _original_pixel()
		var image: Image = drawn.image
		sprites[i].position = Vector2(drawn.x * px.x, drawn.y * px.y)
		sprites[i].size = Vector2(image.get_width() * px.x, image.get_height() * px.y)
		sprites[i].visible = true


func update_dashboard() -> void:
	if _dash_sprite == null:
		return
	_dash_sprite.visible = _view.drive_camera.dash_visible()
	if _edge_sprite != null:
		_edge_sprite.visible = _dash_sprite.visible
		_edge_copy.visible = _dash_sprite.visible
	if not _view.drive_camera.dash_visible():
		return
	if _view.dashboard.update(_view.sim.steering_angle, _view.sim.speed, _view.sim.currpm, _view.sim.knob, _view.sim.changing_gear, _view.sim.gear_timer) or _dash_sprite.texture == null:
		_show_image(_dash_sprite, _view.dashboard.image)
	var place := _view.views.dashboard_rect(_view.get_viewport().get_visible_rect().size)
	_dash_sprite.position = place.position
	_dash_sprite.size = place.size
	if _edge_sprite != null:
		var px := place.size / Vector2(Dashboard.WIDTH, Dashboard.HEIGHT)
		var rect := Rect2(place.position + Vector2(_view.dashboard.edge_rect.position) * px, Vector2(_view.dashboard.edge_rect.size) * px)
		_edge_sprite.position = rect.position
		_edge_sprite.size = rect.size
		# whole pixels: a copy that ends inside a pixel leaves that row uncopied
		_edge_copy.rect = Rect2(rect.position.floor(), rect.end.ceil() - rect.position.floor())
