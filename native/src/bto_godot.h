// Loading BtoCore from Godot types (native_program.gd), for NativeSound/Track.
#pragma once

#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>

#include "bto_core.h"

namespace bto_godot {

inline void set_memory(BtoCore &core, const godot::PackedByteArray &bytes) {
	core.mem.assign(bytes.ptr(), bytes.ptr() + bytes.size());
}

inline godot::PackedByteArray get_memory(const BtoCore &core) {
	godot::PackedByteArray out;
	out.resize(int64_t(core.mem.size()));
	std::copy(core.mem.begin(), core.mem.end(), out.ptrw());
	return out;
}

// BtoVm's constants, by name (NativeProgram.layout)
inline void set_layout(BtoCore &core, const godot::Dictionary &values) {
	BtoCore::Layout layout;
	layout.end = values["end"];
	layout.stack_top = values["stack_top"];
	layout.interrupt_gap = values["interrupt_gap"];
	layout.far_target = values["far_target"];
	layout.code_seg = values["code_seg"];
	layout.driver_seg = values["driver_seg"];
	layout.heap_seg = values["heap_seg"];
	layout.record = values["record"];
	core.set_layout(layout);
}

inline void set_program(BtoCore &core, const godot::PackedInt32Array &program, const godot::PackedStringArray &natives) {
	std::vector<std::string> names;
	for (int64_t i = 0; i < natives.size(); i++) {
		names.push_back(natives[i].utf8().get_data());
	}
	core.set_program(program.ptr(), program.size() / core.layout.record, names);
}

inline void set_tables(BtoCore &core, const godot::Array &tables, const godot::PackedInt32Array &driver_pairs) {
	core.tables.clear();
	for (int64_t i = 0; i < tables.size(); i++) {
		godot::PackedInt32Array t = tables[i];
		core.tables.emplace_back(t.ptr(), t.ptr() + t.size());
	}
	std::fill(core.driver.begin(), core.driver.end(), -1);
	for (int64_t i = 0; i + 1 < driver_pairs.size(); i += 2) {
		core.driver[size_t(driver_pairs[i] & 0xFFFF)] = driver_pairs[i + 1];
	}
}

// the atan table is read from the memory, so set_memory comes first
inline void set_helpers(BtoCore &core, const godot::PackedInt32Array &sintab, int atantable_at, int filetemp_at) {
	for (int64_t i = 0; i < 257 && i < sintab.size(); i++) {
		core.sintab[i] = sintab[i];
	}
	for (int i = 0; i < 257; i++) {
		core.atan_table[i] = core.peek(atantable_at + i);
	}
	core.filetemp_at = filetemp_at;
}

}  // namespace bto_godot
