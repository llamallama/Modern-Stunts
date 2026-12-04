// Loading BtoCore from Godot types (native_program.gd), for NativeSound/Track.
#pragma once

#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/string.hpp>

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

// BtoVm's constants by name (NativeProgram.layout); "" when taken, else why
// not (a key missing or not an int, or a layout BtoVm never makes)
inline godot::String set_layout(BtoCore &core, const godot::Dictionary &values) {
	int64_t fields[10];
	const char *keys[10] = {"end", "stack_top", "interrupt_gap", "far_target", "code_seg", "driver_seg", "heap_seg",
		"record", "tcomp_offset", "far_segment"};
	for (int i = 0; i < 10; i++) {
		godot::Variant v = values.get(keys[i], godot::Variant());
		if (v.get_type() != godot::Variant::INT) {
			return godot::String(keys[i]) + " must be an int";
		}
		fields[i] = v;
	}
	BtoCore::Layout layout;
	layout.end = fields[0];
	layout.stack_top = fields[1];
	layout.interrupt_gap = fields[2];
	layout.far_target = fields[3];
	layout.code_seg = fields[4];
	layout.driver_seg = fields[5];
	layout.heap_seg = fields[6];
	layout.record = fields[7];
	layout.tcomp_offset = fields[8];
	layout.far_segment = fields[9];
	std::string problem = BtoCore::layout_problem(layout);
	if (!problem.empty()) {
		return problem.c_str();
	}
	core.set_layout(layout);
	return "";
}

// "" when taken, else why not (set_layout has not accepted a layout)
inline godot::String set_program(BtoCore &core, const godot::PackedInt32Array &program, const godot::PackedStringArray &natives) {
	std::vector<std::string> names;
	for (int64_t i = 0; i < natives.size(); i++) {
		names.push_back(natives[i].utf8().get_data());
	}
	if (!core.set_program(program.ptr(), program.size() / BtoCore::RECORD, names)) {
		return "set_layout has not accepted a layout";
	}
	return "";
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
