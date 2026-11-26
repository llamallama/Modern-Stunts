// The sound machine (as gd_sound_machine.gd): the translated engine and driver,
// the card (Opl2, or Munt behind an MPU-401) and the original's timer callbacks
#pragma once

#include <algorithm>
#include <atomic>
#include <chrono>
#include <deque>
#include <memory>
#include <mutex>

#include <godot_cpp/classes/audio_stream.hpp>
#include <godot_cpp/classes/audio_stream_playback_resampled.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/callable.hpp>
#include <godot_cpp/variant/dictionary.hpp>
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

	NativeSound();
	~NativeSound();

	// the sound timer's rate (Hz), Munt's output rate and the stream's rate when
	// it has no sound, from GdSoundMachine; before the first render
	void set_clock(double timer_hz, int mt32_rate, int fallback_rate);

	// "ad15" the AdLib, "mt15" the MT-32 from `roms` (whole or in halves, any
	// names; false without them); call before audio_load_driver
	bool set_card(const String &driver, const PackedStringArray &roms);

	// the interpreter's memory, program (native_program.gd) and helpers' tables
	void set_memory(const PackedByteArray &bytes);
	PackedByteArray get_memory() const;
	String set_layout(const Dictionary &values);  // BtoCore::Layout, before set_program
	String set_program(const PackedInt32Array &program, const PackedStringArray &natives);
	void set_tables(const Array &tables, const PackedInt32Array &driver_pairs);
	void set_helpers(const PackedInt32Array &sintab, int atantable_at, int filetemp_at);
	// (name: String, packed: bool) -> PackedByteArray, the file unpacked if packed
	void set_file_loader(const Callable &loader);

	void set_max_steps(int64_t steps);
	bool stopped() const;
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

	// BtoVm's timer waits: take their time while samples are made, or
	// finish_waits runs a waiting routine's rest at once
	void set_timer_symbols(int counter_at, int copy_at);
	void set_timer_waits(bool on);
	bool is_waiting() const;
	void finish_waits();
	// whether Godot's audio thread has pulled the stream lately; if not, the
	// timer stands still, and advance_timer moves it on by `seconds` (the caller
	// holds the lock)
	bool is_pulled() const;
	void advance_timer(double seconds);
	// the soundboard's hard song switch: play every queued MIDI message at once
	void flush_midi();
	// a plugin's note (Sound.note_on): an out to 388h/389h (AdLib) or 330h
	// (MT-32 MIDI data), as the driver's out instruction does
	void write_port(int port, int value);
	void lock();
	void unlock();
	// the next `frames` samples, the timer callbacks run at their rate between
	PackedVector2Array render(int frames);
	int sample_rate() const;
	Ref<AudioStream> stream();
	// every port write from now on as (samples made before it, port, value)
	void log_ports(bool on);
	PackedInt32Array port_log() const;

	// interleaved stereo; `wait` false (audio thread): past LOCK_WAIT_MS of the
	// game holding the lock, the rest is silence rather than a stalled mixer
	void produce(float *out, int frames, bool wait = true);
	static constexpr int LOCK_WAIT_MS = 2;
	// a pull this recent counts as the stream being pulled; Godot's mix steps
	// are a few milliseconds
	static constexpr int PULL_GAP_MS = 100;
	void note_pull();
	int fallback_rate = 0;

protected:
	static void _bind_methods();

private:
	BtoCore core;
	Ref<Opl2> opl;
	Callable file_loader;
	std::timed_mutex mutex;
	int latch = 0;
	double owed = 0.0;  // samples to make before the next timer tick
	double timer_hz = 0.0;
	int mt32_rate = 0;
	double ticks_owed = 0.0;  // advance_timer's fraction of a tick
	std::atomic<int64_t> last_pull_ms{-1};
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
	// the timer chip's channel 2, which the MT-32 driver waits on (42h/43h/61h)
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
	int fallback_rate = 0;  // the rate when `sound` is gone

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
	int fallback_rate = 0;

	Ref<AudioStreamPlayback> _instantiate_playback() const override;
	String _get_stream_name() const override { return "NativeSound"; }

protected:
	static void _bind_methods() {}
};

}  // namespace godot
