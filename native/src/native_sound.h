// The faithful sound backend's machine (game/sim/sound.gd drives it): the translated sound engine and
// sound driver in BtoCore, the card (the AdLib's chip, Opl2, on ports 388h/389h, or the MT-32, Munt, behind
// an MPU-401 on 330h/331h, with the PC's timer chip on 42h/43h/61h that its driver waits on), and the
// original's timer (1193182 / 11977 Hz) running the registered callbacks between samples. Godot's audio thread pulls
// the samples through NativeSoundStream; the game's thread holds lock() while it writes the cars'
// state and runs audio_carstate. Sound calls the same methods on game/sim/gd_sound_machine.gd (the
// GDScript one); the registers, flags, segments and memory ones are for game/tools/test_vm.gd.
#pragma once

#include <algorithm>
#include <chrono>
#include <deque>
#include <memory>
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

namespace MT32Emu {
class Synth;
class DefaultMidiStreamParser;
}  // namespace MT32Emu

namespace godot {

class NativeSound : public RefCounted {
	GDCLASS(NativeSound, RefCounted)

public:
	static constexpr int OPL_PORT = 0x388;
	static constexpr int MPU_PORT = 0x330;
	static constexpr int MT32_RATE = 32000;  // Munt's MT-32 output (its coarse analog mode)

	NativeSound();
	~NativeSound();

	// The card for `driver` (audiodriverstring, before audio_load_driver): "ad15" the AdLib, "mt15" the
	// MT-32 from the control and PCM ROM images among `roms` (whole or in halves, any names); false if
	// the MT-32's ROMs are not there.
	bool set_card(const String &driver, const PackedStringArray &roms);

	// the interpreter's memory, program (game/sim/native_program.gd) and helpers' tables
	void set_memory(const PackedByteArray &bytes);
	PackedByteArray get_memory() const;
	void set_program(const PackedInt32Array &program, const PackedStringArray &natives);
	void set_tables(const Array &tables, const PackedInt32Array &driver_pairs);
	void set_helpers(const PackedInt32Array &sintab, int atantable_at, int filetemp_at);
	// (name: String, packed: bool) -> PackedByteArray, the file unpacked if packed
	void set_file_loader(const Callable &loader);

	void call_proc(int entry, const PackedInt32Array &args);
	// test_vm: runs from pc with the registers, flags and segments as they are
	void run_from(int pc);
	int reg(int i) const;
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

	// BtoVm's timer waits (game/sim/bto_vm.gd): the counter's and timer_copy_unk's offsets,
	// waits that take their time while samples are made, a routine waiting, its rest at once
	void set_timer_symbols(int counter_at, int copy_at);
	void set_timer_waits(bool on);
	bool is_waiting() const;
	void finish_waits();
	// the soundboard's hard song switch: the MT-32 plays every queued MIDI message at once
	void flush_midi();
	// a plugin's note (Sound.note_on, not the original's): `value` written to the card's port `port`
	// (388h/389h the AdLib's chip, 330h the MT-32's MIDI data), as the driver's out instruction does
	void write_port(int port, int value);
	void lock();
	void unlock();
	// the next frames samples, the timer callbacks run at their rate in between
	PackedVector2Array render(int frames);
	int sample_rate() const;
	Ref<AudioStream> stream();
	// the tools' check: every port write from now on as (sample, port, value), the sample being how many
	// samples were made before it
	void log_ports(bool on);
	PackedInt32Array port_log() const;

	// stereo samples, left and right in turn, into out; `wait` false (the audio thread): when the game's
	// thread holds the lock for more than LOCK_WAIT_MS (a file load, the MT-32 driver's busy waits), the
	// rest is silence instead of a mixer stalled past its buffer
	void produce(float *out, int frames, bool wait = true);
	static constexpr int LOCK_WAIT_MS = 2;

protected:
	static void _bind_methods();

private:
	BtoCore core;
	Ref<Opl2> opl;
	Callable file_loader;
	std::timed_mutex mutex;
	int latch = 0;
	double owed = 0.0;  // samples to make before the next timer tick
	int64_t produced = 0;
	bool logging = false;
	std::vector<int32_t> log;

	int port_in(int port);
	void port_out(int port, int value);
	int pit_count() const;

	// the MT-32: Munt and its MIDI input
	std::unique_ptr<MT32Emu::Synth> synth;
	std::unique_ptr<MT32Emu::DefaultMidiStreamParser> midi;
	// the MPU-401: bytes to read at 330h (acknowledgements), UART mode
	std::deque<int> mpu_in;
	bool uart = false;
	// the timer chip's channel 2 (the MT-32 driver's waits): its count, clocks since it was loaded, the
	// latched count, which byte the next access takes, port 61h
	int pit_reload = 0;
	int64_t pit_clocks = 0;
	int pit_latch = 0;
	bool pit_read_high = false;
	bool pit_write_high = false;
	int port61 = 0;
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
	std::vector<float> buffer;  // stereo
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
