extends RefCounted
## Asks the GPU whether float textures keep 32 bits: Godot halves them on
## OpenGL ES without GL_OES_texture_float_linear, which bends the shadows.

## The first whole number past 2048, which a half float can't hold.
const VALUE := 2049.0
const SIZE := Vector2i(4, 4)
enum Answer { EXACT, ROUNDED, UNREAD }
const SHADER := """shader_type canvas_item;
uniform sampler2D probe : filter_nearest;
void fragment() {
	float v = texelFetch(probe, ivec2(0), 0).r;
	COLOR = vec4(0.0, v == %.1f ? 0.0 : 1.0, 0.0, 1.0);
}
"""

var _answer: Callable
var _viewport := RenderingServer.viewport_create()
var _canvas := RID()
var _item := RID()
var _material: ShaderMaterial


## Calls `answer`(Answer) after the next frame; no call where nothing draws
## (headless).
func _init(answer: Callable) -> void:
	_answer = answer
	RenderingServer.viewport_set_size(_viewport, SIZE.x, SIZE.y)
	if not RenderingServer.viewport_get_texture(_viewport).is_valid():
		stop()
		return
	var texel := Image.create_from_data(1, 1, false, Image.FORMAT_RGBAF, PackedFloat32Array([VALUE, 0.0, 0.0, 0.0]).to_byte_array())
	_material = ShaderMaterial.new()
	_material.shader = Shader.new()
	_material.shader.code = SHADER % VALUE
	_material.set_shader_parameter("probe", ImageTexture.create_from_image(texel))
	_canvas = RenderingServer.canvas_create()
	_item = RenderingServer.canvas_item_create()
	RenderingServer.viewport_set_disable_3d(_viewport, true)
	RenderingServer.viewport_attach_canvas(_viewport, _canvas)
	RenderingServer.canvas_item_set_parent(_item, _canvas)
	RenderingServer.canvas_item_add_rect(_item, Rect2(Vector2.ZERO, SIZE), Color.WHITE)
	RenderingServer.canvas_item_set_material(_item, _material.get_rid())
	RenderingServer.viewport_set_update_mode(_viewport, RenderingServer.VIEWPORT_UPDATE_ONCE)
	RenderingServer.viewport_set_active(_viewport, true)
	RenderingServer.frame_post_draw.connect(_read, CONNECT_ONE_SHOT)


func _read() -> void:
	var image := RenderingServer.texture_2d_get(RenderingServer.viewport_get_texture(_viewport))
	stop()
	if image == null or image.is_empty():
		_answer.call(Answer.UNREAD)
	else:
		_answer.call(Answer.ROUNDED if image.get_pixel(0, 0).g > 0.5 else Answer.EXACT)


## Frees the probe; it calls nothing after this.
func stop() -> void:
	if RenderingServer.frame_post_draw.is_connected(_read):
		RenderingServer.frame_post_draw.disconnect(_read)
	for rid in [_item, _canvas, _viewport]:
		if rid.is_valid():
			RenderingServer.free_rid(rid)
	_item = RID()
	_canvas = RID()
	_viewport = RID()
	_material = null
