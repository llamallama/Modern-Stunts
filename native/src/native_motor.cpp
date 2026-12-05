#include "native_motor.h"

#include <godot_cpp/core/class_db.hpp>

#ifdef __linux__
#include <linux/input.h>
#include <sys/ioctl.h>
#include <unistd.h>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <condition_variable>
#include <mutex>
#include <thread>
#endif

using namespace godot;

#ifdef __linux__
using Clock = std::chrono::steady_clock;
using Seconds = std::chrono::duration<double>;
// longer than any beat; each beat plays the effect anew
constexpr uint16_t EFFECT_MS = 1000;
// the beats and lengths pulse() takes; a shorter beat would only spin the CPU
constexpr double MIN_PERIOD = 0.001;
constexpr double MAX_PERIOD = 0.5;
constexpr double MAX_SECONDS = 60.0;

// One full-strength rumble effect, played and stopped for each pulse
struct NativeMotor::Worker {
	int fd = -1;
	int effect = -1;
	std::mutex lock;
	std::condition_variable wake;
	double period = 0.0;
	double duty = 0.0;
	Clock::time_point until;
	bool quit = false;
	std::thread thread;

	void play(bool on) {
		input_event ev{};
		ev.type = EV_FF;
		ev.code = effect;
		ev.value = on ? 1 : 0;
		// a lost write only drops one pulse
		(void)!write(fd, &ev, sizeof(ev));
	}

	// waits out one phase of a beat; only close() cuts it short
	void wait(std::unique_lock<std::mutex> &held, double seconds) {
		wake.wait_for(held, Seconds(seconds), [this] { return quit; });
	}

	void run() {
		std::unique_lock<std::mutex> held(lock);
		while (!quit) {
			if (duty <= 0.0 || Clock::now() >= until) {
				play(false);
				wake.wait(held);
				continue;
			}
			const double p = period;
			const double d = duty;
			play(true);
			wait(held, p * d);
			if (d < 1.0) {
				play(false);
				wait(held, p * (1.0 - d));
			}
		}
		play(false);
	}
};
#else
struct NativeMotor::Worker {};
#endif

NativeMotor::NativeMotor() = default;

NativeMotor::~NativeMotor() {
	close();
}

bool NativeMotor::open(int fd) {
	close();
#ifdef __linux__
	ff_effect rumble{};
	rumble.type = FF_RUMBLE;
	rumble.id = -1;
	rumble.replay.length = EFFECT_MS;
	rumble.u.rumble.strong_magnitude = 0xFFFF;
	rumble.u.rumble.weak_magnitude = 0xFFFF;
	if (fd < 0 || ioctl(fd, EVIOCSFF, &rumble) < 0) {
		return false;
	}
	worker = std::make_unique<Worker>();
	worker->fd = fd;
	worker->effect = rumble.id;
	worker->thread = std::thread(&Worker::run, worker.get());
	return true;
#else
	return false;
#endif
}

void NativeMotor::pulse(double period, double duty, double seconds) {
#ifdef __linux__
	if (!worker || !std::isfinite(period) || !std::isfinite(duty) || !std::isfinite(seconds)) {
		return;
	}
	{
		std::lock_guard<std::mutex> held(worker->lock);
		worker->period = std::clamp(period, MIN_PERIOD, MAX_PERIOD);
		worker->duty = std::clamp(duty, 0.0, 1.0);
		const Seconds length(std::clamp(seconds, 0.0, MAX_SECONDS));
		worker->until = Clock::now() + std::chrono::duration_cast<Clock::duration>(length);
	}
	worker->wake.notify_one();
#endif
}

void NativeMotor::stop() {
	pulse(1.0, 0.0, 0.0);
}

void NativeMotor::close() {
#ifdef __linux__
	if (!worker) {
		return;
	}
	{
		std::lock_guard<std::mutex> held(worker->lock);
		worker->quit = true;
	}
	worker->wake.notify_one();
	worker->thread.join();
	ioctl(worker->fd, EVIOCRMFF, worker->effect);
	::close(worker->fd);
#endif
	worker.reset();
}

void NativeMotor::_bind_methods() {
	ClassDB::bind_method(D_METHOD("open", "fd"), &NativeMotor::open);
	ClassDB::bind_method(D_METHOD("pulse", "period", "duty", "seconds"), &NativeMotor::pulse);
	ClassDB::bind_method(D_METHOD("stop"), &NativeMotor::stop);
	ClassDB::bind_method(D_METHOD("close"), &NativeMotor::close);
}
