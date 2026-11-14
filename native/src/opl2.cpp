#include "opl2.h"

#include <godot_cpp/core/class_db.hpp>

using namespace godot;

Opl2::Opl2() : chip(*this) {
	chip.reset();
}

void Opl2::reset() {
	timer_left[0] = timer_left[1] = -1;
	pending_clocks = 0;
	chip.reset();
}

void Opl2::write(int reg, int value) {
	chip.write_address(uint8_t(reg));
	chip.write_data(uint8_t(value));
}

int Opl2::status() {
	return chip.read_status();
}

void Opl2::advance(int clocks) {
	run_timers(clocks);
}

void Opl2::ymfm_set_timer(uint32_t tnum, int32_t duration_in_clocks) {
	timer_left[tnum & 1] = duration_in_clocks;
}

void Opl2::run_timers(int64_t clocks) {
	for (int t = 0; t < 2; t++) {
		if (timer_left[t] < 0) {
			continue;
		}
		timer_left[t] -= clocks;
		if (timer_left[t] <= 0) {
			timer_left[t] = -1;
			m_engine->engine_timer_expired(t);  // reloads it through ymfm_set_timer while enabled
		}
	}
}

void Opl2::generate_into(float *out, int frames) {
	ymfm::ym3812::output_data data;
	for (int i = 0; i < frames; i++) {
		chip.generate(&data, 1);
		run_timers(72);
		out[i] = float(data.data[0]) / 32768.0f;
	}
}

PackedVector2Array Opl2::generate(int frames) {
	PackedVector2Array out;
	out.resize(frames);
	Vector2 *w = out.ptrw();
	ymfm::ym3812::output_data data;
	for (int i = 0; i < frames; i++) {
		chip.generate(&data, 1);
		run_timers(72);
		float s = float(data.data[0]) / 32768.0f;
		w[i] = Vector2(s, s);
	}
	return out;
}

int Opl2::sample_rate() const {
	return int(chip.sample_rate(CLOCK));
}

void Opl2::_bind_methods() {
	ClassDB::bind_method(D_METHOD("reset"), &Opl2::reset);
	ClassDB::bind_method(D_METHOD("write", "reg", "value"), &Opl2::write);
	ClassDB::bind_method(D_METHOD("status"), &Opl2::status);
	ClassDB::bind_method(D_METHOD("advance", "clocks"), &Opl2::advance);
	ClassDB::bind_method(D_METHOD("generate", "frames"), &Opl2::generate);
	ClassDB::bind_method(D_METHOD("sample_rate"), &Opl2::sample_rate);
}
