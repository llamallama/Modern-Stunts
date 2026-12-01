// Where the game's app bundle really sits, past macOS App Translocation
#pragma once

#include <godot_cpp/classes/object.hpp>
#include <godot_cpp/variant/string.hpp>

namespace godot {

class AppLocation : public Object {
	GDCLASS(AppLocation, Object)

public:
	// true on macOS while its translocation calls exist
	static bool can_resolve();
	// the untranslocated path of `path`; "" when it is not translocated or
	// can_resolve is false
	static String original_path(const String &path);

protected:
	static void _bind_methods();
};

} // namespace godot
