// BtoVm's track routines in BtoCore, on a copy of its memory that BtoVm reads
// and writes here meanwhile; merge_writes hands the writes back to BtoVm
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>

#include "bto_core.h"

namespace godot {

class NativeTrack : public RefCounted {
	GDCLASS(NativeTrack, RefCounted)

public:
	NativeTrack();

	// the BtoVm's memory; forgets the bytes written since the last merge
	void set_memory(const PackedByteArray &bytes);
	String set_layout(const Dictionary &values);  // BtoCore::Layout, before set_program
	String set_program(const PackedInt32Array &program, const PackedStringArray &natives);
	void set_tables(const Array &tables, const PackedInt32Array &driver_pairs);
	void set_helpers(const PackedInt32Array &sintab, int atantable_at, int filetemp_at);
	// the values returned: address * 2, + 1 for an unsigned byte, else signed word
	void set_results(const PackedInt32Array &spec);
	// writes pos and prev (6 words) at args_at, runs `entry` with pointers to them
	PackedInt32Array build_track_object(int entry, int args_at, const PackedInt32Array &pos_prev);
	// runs `entry` with cdecl word arguments; returns the registers after
	PackedInt32Array call_proc(int entry, const PackedInt32Array &args);
	int peek(int at);
	int r16(int at);  // unsigned
	void poke(int at, int value);
	void w16(int at, int value);
	PackedByteArray read_bytes(int at, int count);
	void write_bytes(int at, const PackedByteArray &bytes);
	// `into` plus the bytes written since the last merge or set_memory, except
	// those `into` itself changed since then
	PackedByteArray merge_writes(const PackedByteArray &into);

protected:
	static void _bind_methods();

private:
	BtoCore core;
	std::vector<int32_t> results;
	int64_t span(int at, int64_t count) const;
};

}  // namespace godot
