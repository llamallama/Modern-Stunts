// Platform workaround for a rumble motor that only switches on and off, as on
// handhelds: pulsed on a thread so the share of time it runs sets its strength
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>

#include <memory>

namespace godot {

class NativeMotor : public RefCounted {
	GDCLASS(NativeMotor, RefCounted)

public:
	NativeMotor();
	~NativeMotor();
	// takes over `fd`, an open Linux input device whose driver plays
	// FF_RUMBLE, to close it in close(); false, leaving `fd`, when it cannot
	bool open(int fd);
	// runs the motor for `duty` (0 to 1) of every `period` seconds, for
	// `seconds`; a new call replaces the last, one not finite is dropped
	void pulse(double period, double duty, double seconds);
	void stop();
	// stops the thread and lets go of the device
	void close();

protected:
	static void _bind_methods();

private:
	struct Worker;
	std::unique_ptr<Worker> worker;
};

} // namespace godot
