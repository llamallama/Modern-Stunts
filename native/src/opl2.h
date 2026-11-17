// The AdLib card's YM3812 (OPL2), emulated by ymfm. The sound driver's port
// writes arrive through write(); generate() makes the samples and runs the
// chip's two timers, which the driver's detection reads back through status().
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>

#include "ymfm_opl.h"

namespace godot {

class Opl2 : public RefCounted, public ymfm::ymfm_interface {
	GDCLASS(Opl2, RefCounted)

public:
	// The AdLib card's crystal; the chip makes one sample every 72 clocks.
	static constexpr uint32_t CLOCK = 3579545;

	Opl2();
	void write(int reg, int value);
	int status();
	// Runs the chip for count clocks without making samples (time the driver spends between port accesses).
	void advance(int clocks);
	PackedVector2Array generate(int frames);
	// the same samples as generate(), mono, into out (NativeSound)
	void generate_into(float *out, int frames);
	int sample_rate() const;

	void ymfm_set_timer(uint32_t tnum, int32_t duration_in_clocks) override;

protected:
	static void _bind_methods();

private:
	void run_timers(int64_t clocks);

	ymfm::ym3812 chip;
	int64_t timer_left[2] = {-1, -1};
};

// mono samples as stereo frames, the same value on both sides (generate(), NativeSound::render)
PackedVector2Array stereo(const float *mono, int frames);

} // namespace godot
