// Pack.unpack_gd in C++ (game/sim/pack.gd), byte for byte, failures included
#pragma once

#include <godot_cpp/classes/object.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>

namespace godot {

class NativePack : public Object {
	GDCLASS(NativePack, Object)

public:
	// the unpacked bytes, empty on failure; the limits are Pack's constants
	static PackedByteArray unpack(const PackedByteArray &src, int64_t max_size, int64_t max_work,
			int64_t max_seq_work);

protected:
	static void _bind_methods();
};

} // namespace godot
