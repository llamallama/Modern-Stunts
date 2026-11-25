class_name FpsCounter
extends CanvasLayer
## DEVIATION: the frames per second in the window's top right corner, over
## races and menus, in the menu font as intro_draw_text draws (Hud._show_text).

## In the original's pixels, from the window's top and right edges.
const MARGIN := 2
const SHADOW := 0
const COLOUR := 15

var _screen: MenuScreen
var _sprite := TextureRect.new()
var _drawn := []


## Its font and palette are the menu screen's, reread when files change.
func _init(screen: MenuScreen) -> void:
	_screen = screen
	layer = ViewRegistry.POST_LAYER + 1  # the post passes leave it as drawn
	_sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_sprite.stretch_mode = TextureRect.STRETCH_SCALE
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_sprite)
	show_counter(false)


func show_counter(on: bool) -> void:
	visible = on
	set_process(on)


func _process(_delta: float) -> void:
	var font := _screen.font
	if font == null:
		return
	var text := "%d FPS" % roundi(Engine.get_frames_per_second())
	var key := [text, font, _screen.palette]
	if key != _drawn:
		_drawn = key
		_sprite.texture = ImageTexture.create_from_image(font.shadowed_image(text, _screen.palette, COLOUR, SHADOW))
	var view := get_viewport().get_visible_rect().size
	var pixel := ViewRegistry.original_pixel(view)
	_sprite.size = Vector2(_sprite.texture.get_size()) * pixel
	_sprite.position = Vector2(view.x - _sprite.size.x - MARGIN * pixel.x, MARGIN * pixel.y)

