// Where the game's app bundle really sits, past macOS App Translocation
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/string.hpp>

namespace godot {

class AppLocation : public RefCounted {
	GDCLASS(AppLocation, RefCounted)

public:
	// the untranslocated path of `path`; "" when it is not translocated, when
	// macOS lacks the calls, and off macOS
	static String original_path(const String &path);

protected:
	static void _bind_methods();
};

} // namespace godot
