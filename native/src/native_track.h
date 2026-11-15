// build_track_object in the C++ interpreter, for game/sim/bto_vm.gd (BtoVm.probe_track_object): its
// memory is a copy of the BtoVm's, put in with set_memory when the BtoVm's has changed, and the bytes
// the routine wrote go back with merge_writes when the BtoVm next reads or runs anything.
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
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
	void set_program(const PackedInt32Array &program, const PackedStringArray &natives);
	void set_tables(const Array &tables, const PackedInt32Array &driver_pairs);
	void set_helpers(const PackedInt32Array &sintab, int atantable_at, int filetemp_at);
	// what build_track_object returns: per value its address * 2, + 1 for an unsigned byte (else a signed word)
	void set_results(const PackedInt32Array &spec);
	// writes pos and prev (6 words) at args_at, runs the routine at `entry` with pointers to them
	PackedInt32Array build_track_object(int entry, int args_at, const PackedInt32Array &pos_prev);
	// `into` with the bytes written since the last merge or set_memory; a byte `into` has changed
	// since then (written straight into the BtoVm's memory) keeps its value
	PackedByteArray merge_writes(const PackedByteArray &into);
	bool has_writes() const;
	int peek(int at);

protected:
	static void _bind_methods();

private:
	BtoCore core;
	std::vector<int32_t> results;
};

}  // namespace godot
