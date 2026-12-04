#include "native_bitmap.h"

#include <godot_cpp/core/class_db.hpp>

#include <algorithm>
#include <cstdint>

using namespace godot;

namespace {

// a w by h part of the source at (sx, sy), copied to (dx, dy)
struct Area {
	int64_t sx, sy, dx, dy, w, h;

	bool empty() const {
		return w <= 0 || h <= 0;
	}
};

int64_t rows_of(const PackedByteArray &pixels, int64_t width) {
	return width > 0 ? pixels.size() / width : 0;
}

// `from` and its place `to` cut to both pictures, as Image's
// _get_clipped_src_and_dest_rects does
Area clipped(int64_t src_w, int64_t src_h, const Rect2i &from, int64_t dst_w, int64_t dst_h, const Vector2i &to) {
	Area a{from.position.x, from.position.y, to.x, to.y, from.size.x, from.size.y};
	if (a.sx < 0) {
		a.dx -= a.sx;
		a.w += a.sx;
		a.sx = 0;
	}
	if (a.sy < 0) {
		a.dy -= a.sy;
		a.h += a.sy;
		a.sy = 0;
	}
	if (a.dx < 0) {
		a.sx -= a.dx;
		a.w += a.dx;
		a.dx = 0;
	}
	if (a.dy < 0) {
		a.sy -= a.dy;
		a.h += a.dy;
		a.dy = 0;
	}
	a.w = std::min({a.w, src_w - a.sx, dst_w - a.dx});
	a.h = std::min({a.h, src_h - a.sy, dst_h - a.dy});
	return a;
}

} // namespace

PackedByteArray NativeBitmap::fill(const PackedByteArray &pixels, int64_t width, const Rect2i &rect, int64_t value) {
	const Area a = clipped(rect.size.x, rect.size.y, Rect2i(Vector2i(), rect.size), width, rows_of(pixels, width),
			rect.position);
	if (a.empty()) {
		return pixels;
	}
	PackedByteArray out = pixels;
	uint8_t *w = out.ptrw();
	for (int64_t y = 0; y < a.h; y++) {
		std::fill_n(w + (a.dy + y) * width + a.dx, a.w, uint8_t(value));
	}
	return out;
}

PackedByteArray NativeBitmap::copy(const PackedByteArray &dst, int64_t dst_width, const PackedByteArray &src,
		int64_t src_width, const Rect2i &from, const Vector2i &to) {
	const Area a = clipped(src_width, rows_of(src, src_width), from, dst_width, rows_of(dst, dst_width), to);
	if (a.empty()) {
		return dst;
	}
	PackedByteArray out = dst;
	uint8_t *w = out.ptrw();
	const uint8_t *r = src.ptr();
	for (int64_t y = 0; y < a.h; y++) {
		std::copy_n(r + (a.sy + y) * src_width + a.sx, a.w, w + (a.dy + y) * dst_width + a.dx);
	}
	return out;
}

PackedByteArray NativeBitmap::copy_masked(const PackedByteArray &dst, int64_t dst_width, const PackedByteArray &src,
		int64_t src_width, const PackedByteArray &mask, const Vector2i &to) {
	const int64_t src_rows = rows_of(src, src_width);
	const Area a = clipped(src_width, src_rows, Rect2i(0, 0, src_width, src_rows), dst_width, rows_of(dst, dst_width), to);
	if (a.empty() || mask.size() < src.size() * 2) {
		return dst;
	}
	PackedByteArray out = dst;
	uint8_t *w = out.ptrw();
	const uint8_t *r = src.ptr();
	const uint8_t *m = mask.ptr();
	for (int64_t y = 0; y < a.h; y++) {
		for (int64_t x = 0; x < a.w; x++) {
			const int64_t i = (a.sy + y) * src_width + a.sx + x;
			if (m[i * 2 + 1] != 0) {
				w[(a.dy + y) * dst_width + a.dx + x] = r[i];
			}
		}
	}
	return out;
}

PackedByteArray NativeBitmap::combine_la8(const PackedByteArray &dst, int64_t dst_width, const PackedByteArray &src,
		int64_t src_width, const Vector2i &to, bool use_and) {
	const int64_t src_rows = rows_of(src, src_width);
	const Area a = clipped(src_width, src_rows, Rect2i(0, 0, src_width, src_rows), dst_width,
			rows_of(dst, dst_width * 2), to);
	if (a.empty()) {
		return dst;
	}
	PackedByteArray out = dst;
	uint8_t *w = out.ptrw();
	const uint8_t *r = src.ptr();
	for (int64_t y = 0; y < a.h; y++) {
		for (int64_t x = 0; x < a.w; x++) {
			const uint8_t s = r[(a.sy + y) * src_width + a.sx + x];
			uint8_t *la = w + ((a.dy + y) * dst_width + a.dx + x) * 2;
			la[0] = use_and ? la[0] & s : la[0] | s;
			la[1] = 255;
		}
	}
	return out;
}

void NativeBitmap::_bind_methods() {
	ClassDB::bind_static_method("NativeBitmap", D_METHOD("fill", "pixels", "width", "rect", "value"), &NativeBitmap::fill);
	ClassDB::bind_static_method("NativeBitmap", D_METHOD("copy", "dst", "dst_width", "src", "src_width", "from", "to"),
			&NativeBitmap::copy);
	ClassDB::bind_static_method("NativeBitmap",
			D_METHOD("copy_masked", "dst", "dst_width", "src", "src_width", "mask", "to"), &NativeBitmap::copy_masked);
	ClassDB::bind_static_method("NativeBitmap",
			D_METHOD("combine_la8", "dst", "dst_width", "src", "src_width", "to", "use_and"), &NativeBitmap::combine_la8);
}
