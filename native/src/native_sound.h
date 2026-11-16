// The faithful sound backend's machine (game/sim/sound.gd drives it): the translated sound engine and
// AdLib driver in BtoCore, the AdLib card's chip (Opl2) on ports 388h/389h, and the original's timer
// (1193182 / 11977 Hz) running the registered callbacks between samples. Godot's audio thread pulls
// the samples through NativeSoundStream; the game's thread holds lock() while it writes the cars'
// state and runs audio_carstate. Same methods as game/sim/gd_sound_machine.gd (the GDScript one).
#pragma once

#include <mutex>

#include <godot_cpp/classes/audio_stream.hpp>
#include <godot_cpp/classes/audio_stream_playback_resampled.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/callable.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>

#include "bto_core.h"
#include "opl2.h"

namespace godot {

class NativeSound : public RefCounted {
	GDCLASS(NativeSound, RefCounted)

public:
	static constexpr int OPL_PORT = 0x388;

	NativeSound();

	// the interpreter's memory, program (game/sim/native_program.gd) and helpers' tables
	void set_memory(const PackedByteArray &bytes);
	PackedByteArray get_memory() const;
	void set_program(const PackedInt32Array &program, const PackedStringArray &natives);
	void set_tables(const Array &tables, const PackedInt32Array &driver_pairs);
	void set_helpers(const PackedInt32Array &sintab, int atantable_at, int filetemp_at);
	// (name: String, packed: bool) -> PackedByteArray, the file unpacked if packed
	void set_file_loader(const Callable &loader);

	void call_proc(int entry, const PackedInt32Array &args);
	void call_far_proc(int offset, int segment, const PackedInt32Array &args);
	// test_vm: runs from pc with the registers, flags and segments as they are
	void run_from(int pc);
	int reg(int i) const;
	void set_reg(int i, int value);
	PackedInt32Array get_regs() const;
	void set_regs(const PackedInt32Array &values);
	int get_flags() const;  // carry 1, zero 2, sign 4, overflow 8
	void set_flags(int bits);
	int seg(int i) const;  // es, cs, ds, ss
	void set_seg(int i, int value);
	int peek(int at);
	void poke(int at, int value);
	int r16(int at);
	void w16(int at, int value);
	int heap() const;
	void set_heap(int value);
	void add_timer_callback(int offset, int segment);
	void remove_timer_callback(int offset, int segment);

	// BtoVm's timer waits (game/sim/gd_sound_machine.gd): the counter's and timer_copy_unk's offsets,
	// waits that take their time while samples are made, a routine waiting, its rest at once
	void set_timer_symbols(int counter_at, int copy_at);
	void set_timer_waits(bool on);
	bool is_waiting() const;
	void finish_waits();
	void lock();
	void unlock();
	// the next frames samples, the timer callbacks run at their rate in between
	PackedVector2Array render(int frames);
	int sample_rate() const;
	Ref<AudioStream> stream();

	// mono samples into out (the audio thread)
	void produce(float *out, int frames);

protected:
	static void _bind_methods();

private:
	BtoCore core;
	Ref<Opl2> opl;
	Callable file_loader;
	std::mutex mutex;
	int latch = 0;
	double owed = 0.0;  // samples to make before the next timer tick
};

class NativeSoundPlayback : public AudioStreamPlaybackResampled {
	GDCLASS(NativeSoundPlayback, AudioStreamPlaybackResampled)

public:
	Ref<NativeSound> sound;

	void _start(double from_pos) override;
	void _stop() override;
	bool _is_playing() const override;
	int32_t _mix_resampled(AudioFrame *dst, int32_t frames) override;
	float _get_stream_sampling_rate() const override;

protected:
	static void _bind_methods() {}

private:
	bool active = false;
	std::vector<float> buffer;
};

class NativeSoundStream : public AudioStream {
	GDCLASS(NativeSoundStream, AudioStream)

public:
	Ref<NativeSound> sound;

	Ref<AudioStreamPlayback> _instantiate_playback() const override;
	String _get_stream_name() const override { return "NativeSound"; }

protected:
	static void _bind_methods() {}
};

}  // namespace godot
