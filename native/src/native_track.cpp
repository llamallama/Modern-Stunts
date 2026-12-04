#include "native_track.h"

#include <algorithm>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include "bto_godot.h"

using namespace godot;

NativeTrack::NativeTrack() {
	core.track_writes = true;
	core.report = [](const std::string &text) {
		UtilityFunctions::push_error(String("NativeTrack: ") + String(text.c_str()));
	};
}

void NativeTrack::set_memory(const PackedByteArray &bytes) {
	core.clear_writes();
	bto_godot::set_memory(core, bytes);
}

String NativeTrack::set_layout(const Dictionary &values) {
	return bto_godot::set_layout(core, values);
}

String NativeTrack::set_program(const PackedInt32Array &program, const PackedStringArray &natives) {
	return bto_godot::set_program(core, program, natives);
}

void NativeTrack::set_tables(const Array &tables, const PackedInt32Array &driver_pairs) {
	bto_godot::set_tables(core, tables, driver_pairs);
}

void NativeTrack::set_helpers(const PackedInt32Array &sintab, int atantable_at, int filetemp_at) {
	bto_godot::set_helpers(core, sintab, atantable_at, filetemp_at);
}

void NativeTrack::set_results(const PackedInt32Array &spec) {
	results.assign(spec.ptr(), spec.ptr() + spec.size());
}

PackedInt32Array NativeTrack::build_track_object(int entry, int args_at, const PackedInt32Array &pos_prev) {
	for (int64_t i = 0; i < 6 && i < pos_prev.size(); i++) {
		core.w16(args_at + i * 2, pos_prev[i]);
	}
	core.call_proc(entry, {args_at, args_at + 6});
	PackedInt32Array out;
	out.resize(int64_t(results.size()));
	int32_t *w = out.ptrw();
	for (size_t i = 0; i < results.size(); i++) {
		int64_t at = results[i] >> 1;
		w[i] = (results[i] & 1) ? int32_t(core.peek(at)) : int32_t(BtoCore::to_signed(core.r16(at), 16));
	}
	return out;
}

PackedInt32Array NativeTrack::call_proc(int entry, const PackedInt32Array &args) {
	std::vector<int64_t> words(args.ptr(), args.ptr() + args.size());
	core.call_proc(entry, words);
	PackedInt32Array out;
	out.resize(8);
	for (int i = 0; i < 8; i++) {
		out[i] = int32_t(core.regs[i]);
	}
	return out;
}

int NativeTrack::peek(int at) {
	return core.peek(at);
}

int NativeTrack::r16(int at) {
	return int(core.r16(at));
}

void NativeTrack::poke(int at, int value) {
	core.poke(at, value);
}

void NativeTrack::w16(int at, int value) {
	core.w16(at, value);
}

// the part of [at, at + count) inside the memory
int64_t NativeTrack::span(int at, int64_t count) const {
	const int64_t size = int64_t(core.mem.size());
	return at < 0 || at > size ? 0 : std::clamp<int64_t>(count, 0, size - at);
}

PackedByteArray NativeTrack::read_bytes(int at, int count) {
	PackedByteArray out;
	out.resize(span(at, count));
	if (out.is_empty()) {
		return out;
	}
	std::copy_n(core.mem.begin() + at, out.size(), out.ptrw());
	return out;
}

// BtoCore::put reports each byte outside the memory, as BtoVm errors on it
void NativeTrack::write_bytes(int at, const PackedByteArray &bytes) {
	const uint8_t *r = bytes.ptr();
	for (int64_t i = 0; i < bytes.size(); i++) {
		core.poke(at + i, r[i]);
	}
}

PackedByteArray NativeTrack::merge_writes(const PackedByteArray &into) {
	PackedByteArray out = into;
	uint8_t *w = out.ptrw();
	const int64_t size = out.size();
	for (size_t i = 0; i < core.writes.size(); i++) {
		int64_t at = core.writes[i];
		if (at < size && w[at] == core.before[i]) {
			w[at] = core.mem[size_t(at)];
		}
	}
	core.clear_writes();
	return out;
}

void NativeTrack::_bind_methods() {
	ClassDB::bind_method(D_METHOD("set_memory", "bytes"), &NativeTrack::set_memory);
	ClassDB::bind_method(D_METHOD("set_layout", "values"), &NativeTrack::set_layout);
	ClassDB::bind_method(D_METHOD("set_program", "program", "natives"), &NativeTrack::set_program);
	ClassDB::bind_method(D_METHOD("set_tables", "tables", "driver_pairs"), &NativeTrack::set_tables);
	ClassDB::bind_method(D_METHOD("set_helpers", "sintab", "atantable_at", "filetemp_at"), &NativeTrack::set_helpers);
	ClassDB::bind_method(D_METHOD("set_results", "spec"), &NativeTrack::set_results);
	ClassDB::bind_method(D_METHOD("build_track_object", "entry", "args_at", "pos_prev"), &NativeTrack::build_track_object);
	ClassDB::bind_method(D_METHOD("merge_writes", "into"), &NativeTrack::merge_writes);
	ClassDB::bind_method(D_METHOD("call_proc", "entry", "args"), &NativeTrack::call_proc);
	ClassDB::bind_method(D_METHOD("peek", "at"), &NativeTrack::peek);
	ClassDB::bind_method(D_METHOD("r16", "at"), &NativeTrack::r16);
	ClassDB::bind_method(D_METHOD("poke", "at", "value"), &NativeTrack::poke);
	ClassDB::bind_method(D_METHOD("w16", "at", "value"), &NativeTrack::w16);
	ClassDB::bind_method(D_METHOD("read_bytes", "at", "count"), &NativeTrack::read_bytes);
	ClassDB::bind_method(D_METHOD("write_bytes", "at", "bytes"), &NativeTrack::write_bytes);
}
