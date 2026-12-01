#include "app_location.h"

#include <godot_cpp/core/class_db.hpp>

#ifdef __APPLE__
#include <dlfcn.h>
#include <limits.h>
#include <stdint.h>
#endif

using namespace godot;

#ifdef __APPLE__
// Apple documents no App Translocation API: SecTranslocate* are Security
// calls without an SDK header, so dlsym finds them, and CoreFoundation's too.
using CreateUrl = const void *(*)(const void *, const uint8_t *, long, unsigned char);
using UrlPath = unsigned char (*)(const void *, unsigned char, uint8_t *, long);
using Release = void (*)(const void *);
using IsTranslocated = unsigned char (*)(const void *, bool *, void **);
using OriginalUrl = const void *(*)(const void *, void **);

struct TranslocateCalls {
	CreateUrl create_url = nullptr;
	UrlPath url_path = nullptr;
	Release release = nullptr;
	IsTranslocated is_translocated = nullptr;
	OriginalUrl original_url = nullptr;
	bool ok = false;
};

// looked up once; the frameworks stay loaded for the game's lifetime
static const TranslocateCalls &calls() {
	static const TranslocateCalls found = [] {
		TranslocateCalls c;
		void *cf = dlopen("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", RTLD_LAZY);
		void *sec = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY);
		if (cf == nullptr || sec == nullptr) {
			return c;
		}
		c.create_url = reinterpret_cast<CreateUrl>(dlsym(cf, "CFURLCreateFromFileSystemRepresentation"));
		c.url_path = reinterpret_cast<UrlPath>(dlsym(cf, "CFURLGetFileSystemRepresentation"));
		c.release = reinterpret_cast<Release>(dlsym(cf, "CFRelease"));
		c.is_translocated = reinterpret_cast<IsTranslocated>(dlsym(sec, "SecTranslocateIsTranslocatedURL"));
		c.original_url = reinterpret_cast<OriginalUrl>(dlsym(sec, "SecTranslocateCreateOriginalPathForURL"));
		c.ok = c.create_url && c.url_path && c.release && c.is_translocated && c.original_url;
		return c;
	}();
	return found;
}

bool AppLocation::can_resolve() {
	return calls().ok;
}

String AppLocation::original_path(const String &path) {
	const TranslocateCalls &c = calls();
	if (!c.ok) {
		return String();
	}
	CharString utf8 = path.utf8();
	const void *url = c.create_url(nullptr, reinterpret_cast<const uint8_t *>(utf8.get_data()), utf8.length(), true);
	if (url == nullptr) {
		return String();
	}
	String out;
	bool translocated = false;
	if (c.is_translocated(url, &translocated, nullptr) && translocated) {
		const void *real = c.original_url(url, nullptr);
		if (real != nullptr) {
			uint8_t buffer[PATH_MAX];
			if (c.url_path(real, true, buffer, sizeof(buffer))) {
				out = String::utf8(reinterpret_cast<const char *>(buffer));
			}
			c.release(real);
		}
	}
	c.release(url);
	return out;
}
#else
bool AppLocation::can_resolve() {
	return false;
}

String AppLocation::original_path(const String &) {
	return String();
}
#endif

void AppLocation::_bind_methods() {
	ClassDB::bind_static_method("AppLocation", D_METHOD("can_resolve"), &AppLocation::can_resolve);
	ClassDB::bind_static_method("AppLocation", D_METHOD("original_path", "path"), &AppLocation::original_path);
}
