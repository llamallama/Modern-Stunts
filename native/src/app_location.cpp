#include "app_location.h"

#include <godot_cpp/core/class_db.hpp>

#ifdef __APPLE__
#include <dlfcn.h>
#include <limits.h>
#include <stdint.h>
#endif

using namespace godot;

#ifdef __APPLE__
// CoreFoundation and Security types, as plain pointers and their C sizes, so
// the library needs neither framework's headers nor a link to it
using CreateUrl = const void *(*)(const void *, const uint8_t *, long, unsigned char);
using UrlPath = unsigned char (*)(const void *, unsigned char, uint8_t *, long);
using Release = void (*)(const void *);
using IsTranslocated = unsigned char (*)(const void *, bool *, void **);
using OriginalUrl = const void *(*)(const void *, void **);

String AppLocation::original_path(const String &path) {
	void *cf = dlopen("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", RTLD_LAZY);
	void *sec = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY);
	if (cf == nullptr || sec == nullptr) {
		return String();
	}
	auto create_url = reinterpret_cast<CreateUrl>(dlsym(cf, "CFURLCreateFromFileSystemRepresentation"));
	auto url_path = reinterpret_cast<UrlPath>(dlsym(cf, "CFURLGetFileSystemRepresentation"));
	auto release = reinterpret_cast<Release>(dlsym(cf, "CFRelease"));
	auto is_translocated = reinterpret_cast<IsTranslocated>(dlsym(sec, "SecTranslocateIsTranslocatedURL"));
	auto original_url = reinterpret_cast<OriginalUrl>(dlsym(sec, "SecTranslocateCreateOriginalPathForURL"));
	if (!create_url || !url_path || !release || !is_translocated || !original_url) {
		return String();
	}
	CharString utf8 = path.utf8();
	const void *url = create_url(nullptr, reinterpret_cast<const uint8_t *>(utf8.get_data()), utf8.length(), true);
	if (url == nullptr) {
		return String();
	}
	String out;
	bool translocated = false;
	if (is_translocated(url, &translocated, nullptr) && translocated) {
		const void *real = original_url(url, nullptr);
		if (real != nullptr) {
			uint8_t buffer[PATH_MAX];
			if (url_path(real, true, buffer, sizeof(buffer))) {
				out = String::utf8(reinterpret_cast<const char *>(buffer));
			}
			release(real);
		}
	}
	release(url);
	return out;
}
#else
String AppLocation::original_path(const String &) {
	return String();
}
#endif

void AppLocation::_bind_methods() {
	ClassDB::bind_static_method("AppLocation", D_METHOD("original_path", "path"), &AppLocation::original_path);
}
