#include "native_sound.h"

#include <algorithm>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include "mt32emu.h"

using namespace godot;

namespace {
// timer_setup_interrupt: the PIT's 1193182 Hz divided by 11977
constexpr double PIT_HZ = 1193182.0;
constexpr double TIMER_HZ = PIT_HZ / 11977.0;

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
	core.file_loader = [this](const std::string &name, bool packed) {
		std::vector<uint8_t> out;
		if (!file_loader.is_valid()) {
			return out;
		}
		PackedByteArray bytes = file_loader.call(String(name.c_str()), packed);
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

bool NativeSound::set_card(const String &driver, const PackedStringArray &roms) {
	if (driver != String("mt15")) {
		return true;
	}
	using namespace MT32Emu;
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
		synth = std::make_unique<Synth>();
		ok = synth->open(*control, *pcm);
		if (ok) {
			midi = std::make_unique<DefaultMidiStreamParser>(*synth);
		} else {
			synth.reset();
		}
	}
	for (const ROMImage *image : images) {
		ROMImage::freeROMImage(image);
	}
	return ok;
}

// The cards' ports. The AdLib: each status read at 388h takes about a microsecond of the chip's time
// (the driver's detection counts on it). The MPU-401 (status 331h: bit 7 clear when a byte waits at 330h,
// bit 6 clear when it takes one; it acknowledges each command with FEh, in UART mode only a reset). The
// timer chip's channel 2: each read of its count takes one of its clocks (about a microsecond, like the
// AdLib's), which is the MT-32 driver's wait and the time its next MIDI byte reaches the MT-32.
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
			midi_time += sample_rate() / PIT_HZ;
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
				midi_time = std::max(midi_time, double(produced));
				const MT32Emu::Bit8u byte = MT32Emu::Bit8u(value);
				midi->setTimestamp(MT32Emu::Bit32u(int64_t(midi_time)));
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

// Channel 2's count: the MT-32 driver sets mode 3, which counts down by two each clock from the reload.
int NativeSound::pit_count() const {
	int64_t period = pit_reload != 0 ? pit_reload : 0x10000;
	return int(period - (2 * pit_clocks) % period) & 0xFFFF;
}

void NativeSound::set_memory(const PackedByteArray &bytes) {
	core.mem.assign(bytes.ptr(), bytes.ptr() + bytes.size());
}

PackedByteArray NativeSound::get_memory() const {
	PackedByteArray out;
	out.resize(int64_t(core.mem.size()));
	std::copy(core.mem.begin(), core.mem.end(), out.ptrw());
	return out;
}

void NativeSound::set_program(const PackedInt32Array &program, const PackedStringArray &natives) {
	std::vector<std::string> names;
	for (int64_t i = 0; i < natives.size(); i++) {
		names.push_back(natives[i].utf8().get_data());
	}
	core.set_program(program.ptr(), program.size() / BtoCore::RECORD, names);
}

void NativeSound::set_tables(const Array &tables, const PackedInt32Array &driver_pairs) {
	core.tables.clear();
	for (int64_t i = 0; i < tables.size(); i++) {
		PackedInt32Array t = tables[i];
		core.tables.emplace_back(t.ptr(), t.ptr() + t.size());
	}
	std::fill(core.driver.begin(), core.driver.end(), -1);
	for (int64_t i = 0; i + 1 < driver_pairs.size(); i += 2) {
		core.driver[size_t(driver_pairs[i] & 0xFFFF)] = driver_pairs[i + 1];
	}
}

void NativeSound::set_helpers(const PackedInt32Array &sintab, int atantable_at, int filetemp_at) {
	for (int64_t i = 0; i < 257 && i < sintab.size(); i++) {
		core.sintab[i] = sintab[i];
	}
	for (int i = 0; i < 257; i++) {
		core.atan_table[i] = core.peek(atantable_at + i);
	}
	core.filetemp_at = filetemp_at;
}

void NativeSound::set_file_loader(const Callable &loader) {
	file_loader = loader;
}

void NativeSound::call_proc(int entry, const PackedInt32Array &args) {
	core.call_proc(entry, to_args(args));
}

void NativeSound::call_far_proc(int offset, int segment, const PackedInt32Array &args) {
	core.call_far_proc(offset, segment, to_args(args));
}

void NativeSound::run_from(int pc) {
	core.pc = pc;
	core.run();
}

int NativeSound::reg(int i) const {
	return int(core.regs[i & 7]);
}

void NativeSound::set_reg(int i, int value) {
	core.regs[i & 7] = value;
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

void NativeSound::lock() {
	mutex.lock();
}

void NativeSound::unlock() {
	mutex.unlock();
}

void NativeSound::produce(float *out, int frames) {
	const double rate = sample_rate();
	int done = 0;
	while (done < frames) {
		// one timer tick's worth at a time, so the game's thread never waits long
		std::lock_guard<std::mutex> guard(mutex);
		if (owed < 1.0) {
			core.timer_tick();
			owed += rate / TIMER_HZ;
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
	std::vector<float> stereo(size_t(std::max(frames, 0)) * 2);
	produce(stereo.data(), frames);
	PackedVector2Array out;
	out.resize(frames);
	Vector2 *w = out.ptrw();
	for (int i = 0; i < frames; i++) {
		w[i] = Vector2(stereo[size_t(2 * i)], stereo[size_t(2 * i + 1)]);
	}
	return out;
}

int NativeSound::sample_rate() const {
	return synth ? MT32_RATE : opl->sample_rate();
}

Ref<AudioStream> NativeSound::stream() {
	Ref<NativeSoundStream> s;
	s.instantiate();
	s->sound = Ref<NativeSound>(this);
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
	ClassDB::bind_method(D_METHOD("set_card", "driver", "roms"), &NativeSound::set_card);
	ClassDB::bind_method(D_METHOD("set_memory", "bytes"), &NativeSound::set_memory);
	ClassDB::bind_method(D_METHOD("get_memory"), &NativeSound::get_memory);
	ClassDB::bind_method(D_METHOD("set_program", "program", "natives"), &NativeSound::set_program);
	ClassDB::bind_method(D_METHOD("set_tables", "tables", "driver_pairs"), &NativeSound::set_tables);
	ClassDB::bind_method(D_METHOD("set_helpers", "sintab", "atantable_at", "filetemp_at"), &NativeSound::set_helpers);
	ClassDB::bind_method(D_METHOD("set_file_loader", "loader"), &NativeSound::set_file_loader);
	ClassDB::bind_method(D_METHOD("call_proc", "entry", "args"), &NativeSound::call_proc);
	ClassDB::bind_method(D_METHOD("call_far_proc", "offset", "segment", "args"), &NativeSound::call_far_proc);
	ClassDB::bind_method(D_METHOD("run_from", "pc"), &NativeSound::run_from);
	ClassDB::bind_method(D_METHOD("reg", "i"), &NativeSound::reg);
	ClassDB::bind_method(D_METHOD("set_reg", "i", "value"), &NativeSound::set_reg);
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
	ClassDB::bind_method(D_METHOD("add_timer_callback", "offset", "segment"), &NativeSound::add_timer_callback);
	ClassDB::bind_method(D_METHOD("remove_timer_callback", "offset", "segment"), &NativeSound::remove_timer_callback);
	ClassDB::bind_method(D_METHOD("set_timer_symbols", "counter_at", "copy_at"), &NativeSound::set_timer_symbols);
	ClassDB::bind_method(D_METHOD("set_timer_waits", "on"), &NativeSound::set_timer_waits);
	ClassDB::bind_method(D_METHOD("is_waiting"), &NativeSound::is_waiting);
	ClassDB::bind_method(D_METHOD("finish_waits"), &NativeSound::finish_waits);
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
	sound->produce(buffer.data(), frames);
	for (int32_t i = 0; i < frames; i++) {
		dst[i] = {buffer[size_t(2 * i)], buffer[size_t(2 * i + 1)]};
	}
	return frames;
}

float NativeSoundPlayback::_get_stream_sampling_rate() const {
	return sound.is_valid() ? float(sound->sample_rate()) : 49716.0f;
}

Ref<AudioStreamPlayback> NativeSoundStream::_instantiate_playback() const {
	Ref<NativeSoundPlayback> p;
	p.instantiate();
	p->sound = sound;
	return p;
}
