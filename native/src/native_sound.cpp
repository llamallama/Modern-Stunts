#include "native_sound.h"

#include "bto_godot.h"

#include <algorithm>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include "mt32emu.h"

using namespace godot;

namespace {
int64_t now_ms() {
	using namespace std::chrono;
	return duration_cast<milliseconds>(steady_clock::now().time_since_epoch()).count();
}

std::vector<int64_t> to_args(const PackedInt32Array &args) {
	std::vector<int64_t> out;
	for (int64_t i = 0; i < args.size(); i++) {
		out.push_back(args[i]);
	}
	return out;
}
}  // namespace

NativeSound::NativeSound() {
	opl.instantiate();
	core.port_in = [this](int port) { return port_in(port); };
	core.port_out = [this](int port, int value) { port_out(port, value); };
	core.report = [](const std::string &text) {
		UtilityFunctions::push_error(String("NativeSound: ") + String(text.c_str()));
	};
	core.stop_on_cap = true;
	core.warn = [](const std::string &text) {
		UtilityFunctions::push_warning(String(text.c_str()));
	};
	core.file_loader = [this](const std::string &name, bool packed) {
		std::vector<uint8_t> out;
		if (!file_loader.is_valid()) {
			return out;
		}
		PackedByteArray bytes = file_loader.call(String(name.c_str()), packed);
		if (int64_t(bytes.size()) > int64_t(core.mem.size())) {  // before the copy
			core.fault("sound memory full");
			return out;
		}
		out.assign(bytes.ptr(), bytes.ptr() + bytes.size());
		return out;
	};
}

NativeSound::~NativeSound() {
	midi.reset();
	if (synth) {
		synth->close();
	}
}

void NativeSound::set_clock(double hz, int mt32, int fallback) {
	timer_hz = hz;
	mt32_rate = mt32;
	fallback_rate = fallback;
}

bool NativeSound::set_card(const String &driver, const PackedStringArray &roms) {
	if (driver != String("mt15")) {
		return true;
	}
	using namespace MT32Emu;
	{  // a second call: the parser goes before the synth it points at
		std::lock_guard<std::timed_mutex> guard(mutex);
		midi.reset();
		synth.reset();
	}
	const ROMImage *control = nullptr;
	const ROMImage *pcm = nullptr;
	std::vector<const ROMImage *> halves;
	std::vector<const ROMImage *> images;  // freed once the synth has read them
	std::vector<std::unique_ptr<FileStream>> files;
	for (int64_t i = 0; i < roms.size(); i++) {
		files.push_back(std::make_unique<FileStream>());
		if (!files.back()->open(roms[i].utf8().get_data())) {
			continue;
		}
		const ROMImage *image = ROMImage::makeROMImage(files.back().get(), ROMInfo::getAllROMInfos());
		if (image == nullptr) {
			continue;
		}
		images.push_back(image);
		const ROMInfo *info = image->getROMInfo();
		if (info == nullptr) {
			continue;
		}
		if (info->pairType != ROMInfo::Full) {
			// a half: merged with its other half when that comes
			for (size_t k = 0; k < halves.size(); k++) {
				const ROMImage *whole = ROMImage::mergeROMImages(halves[k], image);
				if (whole != nullptr) {
					images.push_back(whole);
					image = whole;
					info = image->getROMInfo();
					halves.erase(halves.begin() + int64_t(k));
					break;
				}
			}
			if (info->pairType != ROMInfo::Full) {
				halves.push_back(image);
				continue;
			}
		}
		const ROMImage *&slot = info->type == ROMInfo::Control ? control : pcm;
		if (slot == nullptr && (info->type == ROMInfo::Control || info->type == ROMInfo::PCM)) {
			slot = image;
		}
	}
	bool ok = control != nullptr && pcm != nullptr;
	if (ok) {
		auto made = std::make_unique<Synth>();
		ok = made->open(*control, *pcm);
		if (ok) {
			std::lock_guard<std::timed_mutex> guard(mutex);
			synth = std::move(made);
			midi = std::make_unique<DefaultMidiStreamParser>(*synth);
		}
	}
	for (const ROMImage *image : images) {
		ROMImage::freeROMImage(image);
	}
	return ok;
}

// An AdLib status or PIT count read takes about a microsecond, so the drivers'
// waits end; MIDI reaches the MT-32 at its sample (the song plays on in waits)
int NativeSound::port_in(int port) {
	switch (port) {
		case OPL_PORT:
			opl->advance(4);
			return opl->status();
		case MPU_PORT: {
			if (mpu_in.empty()) {
				return 0xFF;
			}
			int value = mpu_in.front();
			mpu_in.pop_front();
			return value;
		}
		case MPU_PORT + 1:
			return mpu_in.empty() ? 0x80 : 0x00;
		case 0x42: {
			int value = pit_read_high ? pit_latch >> 8 : pit_latch & 0xFF;
			pit_read_high = !pit_read_high;
			pit_clocks++;
			return value;
		}
		case 0x61:
			return port61;
	}
	return 0;
}

void NativeSound::port_out(int port, int value) {
	if (logging) {
		log.insert(log.end(), {int32_t(produced), int32_t(port), int32_t(value)});
	}
	switch (port) {
		case OPL_PORT:
			latch = value;
			break;
		case OPL_PORT + 1:
			opl->write(latch, value);
			break;
		case MPU_PORT:
			if (midi) {
				const MT32Emu::Bit8u byte = MT32Emu::Bit8u(value);
				midi->setTimestamp(MT32Emu::Bit32u(produced));
				midi->parseStream(&byte, 1);
			}
			break;
		case MPU_PORT + 1:
			if (value == 0xFF) {
				uart = false;
				mpu_in.push_back(0xFE);
			} else if (!uart) {
				uart = value == 0x3F;
				mpu_in.push_back(0xFE);
			}
			break;
		case 0x43:
			if ((value & 0xC0) == 0x80) {  // channel 2
				if ((value & 0x30) == 0) {  // latch the count
					pit_latch = pit_count();
					pit_read_high = false;
				} else {
					pit_write_high = false;
				}
			}
			break;
		case 0x42:
			if (pit_write_high) {
				pit_reload = (pit_reload & 0xFF) | (value << 8);
				pit_clocks = 0;
			} else {
				pit_reload = (pit_reload & 0xFF00) | value;
			}
			pit_write_high = !pit_write_high;
			break;
		case 0x61:
			port61 = value;
			break;
	}
}

// Channel 2's count: the MT-32 driver's mode 3 counts down by two each clock.
int NativeSound::pit_count() const {
	int64_t period = pit_reload != 0 ? pit_reload : 0x10000;
	return int(period - (2 * pit_clocks) % period) & 0xFFFF;
}

void NativeSound::set_memory(const PackedByteArray &bytes) {
	bto_godot::set_memory(core, bytes);
}

PackedByteArray NativeSound::get_memory() const {
	return bto_godot::get_memory(core);
}

String NativeSound::set_layout(const Dictionary &values) {
	return bto_godot::set_layout(core, values);
}

String NativeSound::set_program(const PackedInt32Array &program, const PackedStringArray &natives) {
	return bto_godot::set_program(core, program, natives);
}

void NativeSound::set_tables(const Array &tables, const PackedInt32Array &driver_pairs) {
	bto_godot::set_tables(core, tables, driver_pairs);
}

void NativeSound::set_helpers(const PackedInt32Array &sintab, int atantable_at, int filetemp_at) {
	bto_godot::set_helpers(core, sintab, atantable_at, filetemp_at);
}

void NativeSound::set_file_loader(const Callable &loader) {
	file_loader = loader;
}

void NativeSound::set_max_steps(int64_t steps) {
	core.max_steps = steps;
}

bool NativeSound::stopped() const {
	return core.stopped;
}

void NativeSound::call_proc(int entry, const PackedInt32Array &args) {
	core.call_proc(entry, to_args(args));
}

void NativeSound::run_from(int pc) {
	core.pc = pc;
	core.run();
}

int NativeSound::reg(int i) const {
	return int(core.regs[i & 7]);
}

PackedInt32Array NativeSound::get_regs() const {
	PackedInt32Array out;
	for (int64_t r : core.regs) {
		out.push_back(int32_t(r));
	}
	return out;
}

void NativeSound::set_regs(const PackedInt32Array &values) {
	for (int64_t i = 0; i < 8 && i < values.size(); i++) {
		core.regs[i] = values[i];
	}
}

int NativeSound::get_flags() const {
	return (core.cf ? 1 : 0) | (core.zf ? 2 : 0) | (core.sf ? 4 : 0) | (core.of ? 8 : 0);
}

void NativeSound::set_flags(int bits) {
	core.cf = bits & 1;
	core.zf = bits & 2;
	core.sf = bits & 4;
	core.of = bits & 8;
}

int NativeSound::seg(int i) const {
	switch (i) {
		case 0:
			return int(core.es);
		case 1:
			return int(core.cs);
		case 2:
			return int(core.ds);
	}
	return int(core.ss);
}

void NativeSound::set_seg(int i, int value) {
	switch (i) {
		case 0:
			core.es = value;
			break;
		case 1:
			core.cs = value;
			break;
		case 2:
			core.ds = value;
			break;
		default:
			core.ss = value;
	}
}

int NativeSound::peek(int at) {
	return core.peek(at);
}

void NativeSound::poke(int at, int value) {
	core.poke(at, value);
}

int NativeSound::r16(int at) {
	return int(core.r16(at));
}

void NativeSound::w16(int at, int value) {
	core.w16(at, value);
}

int NativeSound::heap() const {
	return int(core.heap);
}

void NativeSound::set_heap(int value) {
	core.heap = value;
}

void NativeSound::add_timer_callback(int offset, int segment) {
	core.timer_callbacks.emplace_back(offset, segment);
}

void NativeSound::remove_timer_callback(int offset, int segment) {
	auto &list = core.timer_callbacks;
	auto it = std::find(list.begin(), list.end(), std::make_pair(int64_t(offset), int64_t(segment)));
	if (it != list.end()) {
		list.erase(it);
	}
}

void NativeSound::set_timer_symbols(int counter_at, int copy_at) {
	core.counter_at = counter_at;
	core.copy_at = copy_at;
}

void NativeSound::set_timer_waits(bool on) {
	core.timer_waits = on;
}

bool NativeSound::is_waiting() const {
	return core.waiting;
}

void NativeSound::finish_waits() {
	core.finish_waits();
}

bool NativeSound::is_pulled() const {
	int64_t last = last_pull_ms.load();
	return last >= 0 && now_ms() - last <= PULL_GAP_MS;
}

void NativeSound::note_pull() {
	last_pull_ms.store(now_ms());
}

void NativeSound::advance_timer(double seconds) {
	ticks_owed += seconds * timer_hz;
	for (; ticks_owed >= 1.0; ticks_owed -= 1.0) {
		core.timer_tick();
	}
}

void NativeSound::flush_midi() {
	if (synth) {
		synth->flushMIDIQueue();
	}
}

void NativeSound::write_port(int port, int value) {
	port_out(port, value & 0xFF);
}

void NativeSound::lock() {
	mutex.lock();
}

void NativeSound::unlock() {
	mutex.unlock();
}

void NativeSound::produce(float *out, int frames, bool wait) {
	if (timer_hz <= 0.0) {  // set_clock not called
		std::fill(out, out + 2 * std::max(frames, 0), 0.0f);
		return;
	}
	const double rate = sample_rate();
	int done = 0;
	while (done < frames) {
		// one timer tick's worth at a time, so the game's thread never waits long
		std::unique_lock<std::timed_mutex> guard(mutex, std::defer_lock);
		if (wait) {
			guard.lock();
		} else if (!guard.try_lock_for(std::chrono::milliseconds(LOCK_WAIT_MS))) {
			std::fill(out + 2 * done, out + 2 * frames, 0.0f);
			return;
		}
		if (owed < 1.0) {
			core.timer_tick();
			owed += rate / timer_hz;
		}
		int n = std::min(frames - done, int(owed));
		float *at = out + 2 * done;
		if (synth) {
			synth->render(at, MT32Emu::Bit32u(n));
		} else {
			opl->generate_into(at, n);
			for (int i = n - 1; i >= 0; i--) {  // the mono samples spread to both sides
				at[2 * i] = at[2 * i + 1] = at[i];
			}
		}
		owed -= n;
		done += n;
		produced += n;
	}
}

PackedVector2Array NativeSound::render(int frames) {
	std::vector<float> lr(size_t(std::max(frames, 0)) * 2);
	produce(lr.data(), frames);
	PackedVector2Array out;
	out.resize(frames);
	Vector2 *w = out.ptrw();
	for (int i = 0; i < frames; i++) {
		w[i] = Vector2(lr[size_t(2 * i)], lr[size_t(2 * i + 1)]);
	}
	return out;
}

int NativeSound::sample_rate() const {
	return synth ? mt32_rate : opl->sample_rate();
}

Ref<AudioStream> NativeSound::stream() {
	Ref<NativeSoundStream> s;
	s.instantiate();
	s->sound = Ref<NativeSound>(this);
	s->fallback_rate = fallback_rate;
	return s;
}

void NativeSound::log_ports(bool on) {
	logging = on;
	log.clear();
}

PackedInt32Array NativeSound::port_log() const {
	PackedInt32Array out;
	out.resize(int64_t(log.size()));
	std::copy(log.begin(), log.end(), out.ptrw());
	return out;
}

void NativeSound::_bind_methods() {
	ClassDB::bind_method(D_METHOD("set_clock", "timer_hz", "mt32_rate", "fallback_rate"), &NativeSound::set_clock);
	ClassDB::bind_method(D_METHOD("set_card", "driver", "roms"), &NativeSound::set_card);
	ClassDB::bind_method(D_METHOD("set_memory", "bytes"), &NativeSound::set_memory);
	ClassDB::bind_method(D_METHOD("get_memory"), &NativeSound::get_memory);
	ClassDB::bind_method(D_METHOD("set_layout", "values"), &NativeSound::set_layout);
	ClassDB::bind_method(D_METHOD("set_program", "program", "natives"), &NativeSound::set_program);
	ClassDB::bind_method(D_METHOD("set_tables", "tables", "driver_pairs"), &NativeSound::set_tables);
	ClassDB::bind_method(D_METHOD("set_helpers", "sintab", "atantable_at", "filetemp_at"), &NativeSound::set_helpers);
	ClassDB::bind_method(D_METHOD("set_file_loader", "loader"), &NativeSound::set_file_loader);
	ClassDB::bind_method(D_METHOD("call_proc", "entry", "args"), &NativeSound::call_proc);
	ClassDB::bind_method(D_METHOD("run_from", "pc"), &NativeSound::run_from);
	ClassDB::bind_method(D_METHOD("reg", "i"), &NativeSound::reg);
	ClassDB::bind_method(D_METHOD("get_regs"), &NativeSound::get_regs);
	ClassDB::bind_method(D_METHOD("set_regs", "values"), &NativeSound::set_regs);
	ClassDB::bind_method(D_METHOD("get_flags"), &NativeSound::get_flags);
	ClassDB::bind_method(D_METHOD("set_flags", "bits"), &NativeSound::set_flags);
	ClassDB::bind_method(D_METHOD("seg", "i"), &NativeSound::seg);
	ClassDB::bind_method(D_METHOD("set_seg", "i", "value"), &NativeSound::set_seg);
	ClassDB::bind_method(D_METHOD("peek", "at"), &NativeSound::peek);
	ClassDB::bind_method(D_METHOD("poke", "at", "value"), &NativeSound::poke);
	ClassDB::bind_method(D_METHOD("r16", "at"), &NativeSound::r16);
	ClassDB::bind_method(D_METHOD("w16", "at", "value"), &NativeSound::w16);
	ClassDB::bind_method(D_METHOD("heap"), &NativeSound::heap);
	ClassDB::bind_method(D_METHOD("set_heap", "value"), &NativeSound::set_heap);
	ClassDB::bind_method(D_METHOD("set_max_steps", "steps"), &NativeSound::set_max_steps);
	ClassDB::bind_method(D_METHOD("stopped"), &NativeSound::stopped);
	ClassDB::bind_method(D_METHOD("add_timer_callback", "offset", "segment"), &NativeSound::add_timer_callback);
	ClassDB::bind_method(D_METHOD("remove_timer_callback", "offset", "segment"), &NativeSound::remove_timer_callback);
	ClassDB::bind_method(D_METHOD("set_timer_symbols", "counter_at", "copy_at"), &NativeSound::set_timer_symbols);
	ClassDB::bind_method(D_METHOD("set_timer_waits", "on"), &NativeSound::set_timer_waits);
	ClassDB::bind_method(D_METHOD("is_waiting"), &NativeSound::is_waiting);
	ClassDB::bind_method(D_METHOD("finish_waits"), &NativeSound::finish_waits);
	ClassDB::bind_method(D_METHOD("is_pulled"), &NativeSound::is_pulled);
	ClassDB::bind_method(D_METHOD("advance_timer", "seconds"), &NativeSound::advance_timer);
	ClassDB::bind_method(D_METHOD("flush_midi"), &NativeSound::flush_midi);
	ClassDB::bind_method(D_METHOD("write_port", "port", "value"), &NativeSound::write_port);
	ClassDB::bind_method(D_METHOD("lock"), &NativeSound::lock);
	ClassDB::bind_method(D_METHOD("unlock"), &NativeSound::unlock);
	ClassDB::bind_method(D_METHOD("render", "frames"), &NativeSound::render);
	ClassDB::bind_method(D_METHOD("sample_rate"), &NativeSound::sample_rate);
	ClassDB::bind_method(D_METHOD("stream"), &NativeSound::stream);
	ClassDB::bind_method(D_METHOD("log_ports", "on"), &NativeSound::log_ports);
	ClassDB::bind_method(D_METHOD("port_log"), &NativeSound::port_log);
}

// --- the stream Godot's audio thread pulls from ---

void NativeSoundPlayback::_start(double) {
	begin_resample();
	active = true;
}

void NativeSoundPlayback::_stop() {
	active = false;
}

bool NativeSoundPlayback::_is_playing() const {
	return active;
}

int32_t NativeSoundPlayback::_mix_resampled(AudioFrame *dst, int32_t frames) {
	if (!active || sound.is_null()) {
		for (int32_t i = 0; i < frames; i++) {
			dst[i] = {0.0f, 0.0f};
		}
		return frames;
	}
	if (buffer.size() < size_t(frames) * 2) {
		buffer.resize(size_t(frames) * 2);
	}
	sound->note_pull();
	sound->produce(buffer.data(), frames, false);
	for (int32_t i = 0; i < frames; i++) {
		dst[i] = {buffer[size_t(2 * i)], buffer[size_t(2 * i + 1)]};
	}
	return frames;
}

float NativeSoundPlayback::_get_stream_sampling_rate() const {
	return sound.is_valid() ? float(sound->sample_rate()) : float(fallback_rate);
}

Ref<AudioStreamPlayback> NativeSoundStream::_instantiate_playback() const {
	Ref<NativeSoundPlayback> p;
	p.instantiate();
	p->sound = sound;
	p->fallback_rate = fallback_rate;
	return p;
}
