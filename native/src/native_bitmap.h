// Bitmap8's rectangle copies (game/menu/bitmap8.gd) on pictures of one byte
// per pixel; each returns a changed copy, as packed arrays copy on write
#pragma once

#include <godot_cpp/classes/object.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/rect2i.hpp>
#include <godot_cpp/variant/vector2i.hpp>

namespace godot {

class NativeBitmap : public Object {
	GDCLASS(NativeBitmap, Object)

public:
	// `pixels`, rows `width` long, with `rect` set to `value`
	static PackedByteArray fill(const PackedByteArray &pixels, int64_t width, const Rect2i &rect, int64_t value);
	// `dst` with the `from` part of `src` copied in at `to`
	static PackedByteArray copy(const PackedByteArray &dst, int64_t dst_width, const PackedByteArray &src,
			int64_t src_width, const Rect2i &from, const Vector2i &to);
	// `dst` with all of `src` copied in at `to` where the LA8 `mask` (two bytes
	// per pixel of `src`) has alpha, as Image.blit_rect_mask does
	static PackedByteArray copy_masked(const PackedByteArray &dst, int64_t dst_width, const PackedByteArray &src,
			int64_t src_width, const PackedByteArray &mask, const Vector2i &to);

protected:
	static void _bind_methods();
};

} // namespace godot
