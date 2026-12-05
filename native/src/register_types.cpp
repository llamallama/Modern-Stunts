#include <gdextension_interface.h>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>

#include "app_location.h"
#include "native_bitmap.h"
#include "native_motor.h"
#include "native_pack.h"
#include "native_sound.h"
#include "native_track.h"
#include "opl2.h"

using namespace godot;

static void initialize(ModuleInitializationLevel level) {
	if (level == MODULE_INITIALIZATION_LEVEL_SCENE) {
		GDREGISTER_CLASS(AppLocation);
		GDREGISTER_CLASS(Opl2);
		GDREGISTER_CLASS(NativeSound);
		GDREGISTER_CLASS(NativeSoundPlayback);
		GDREGISTER_CLASS(NativeSoundStream);
		GDREGISTER_CLASS(NativeTrack);
		GDREGISTER_CLASS(NativePack);
		GDREGISTER_CLASS(NativeBitmap);
		GDREGISTER_CLASS(NativeMotor);
	}
}

static void uninitialize(ModuleInitializationLevel) {}

extern "C" GDExtensionBool GDE_EXPORT stunts_native_init(GDExtensionInterfaceGetProcAddress get_proc_address,
		GDExtensionClassLibraryPtr library, GDExtensionInitialization *init) {
	GDExtensionBinding::InitObject init_obj(get_proc_address, library, init);
	init_obj.register_initializer(initialize);
	init_obj.register_terminator(uninitialize);
	init_obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
	return init_obj.init();
}
