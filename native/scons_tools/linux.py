# godot-cpp's Linux platform tool, replaced through its custom_tools option:
# arm64 (the PortMaster build) is compiled with Zig, the rest by godot-cpp's.
import importlib.util
import os

import common_compiler_flags

# loaded under its own name: SCons keys tool modules by name, and both are linux
GODOT_CPP_TOOL = os.path.join(os.path.dirname(__file__), "..", "third_party", "godot-cpp", "tools", "linux.py")
spec = importlib.util.spec_from_file_location("godot_cpp_linux", GODOT_CPP_TOOL)
godot_cpp_linux = importlib.util.module_from_spec(spec)
spec.loader.exec_module(godot_cpp_linux)

# Godot's own Linux templates need glibc 2.28, so the library needs no newer
ARM64_TARGET = ["-target", "aarch64-linux-gnu.2.28"]


def options(opts):
    godot_cpp_linux.options(opts)


def exists(env):
    return env["arch"] != "arm64" or env.Detect("zig") is not None


def generate(env):
    if env["arch"] != "arm64":
        godot_cpp_linux.generate(env)
        return
    # godot-cpp's generate adds -march=armv8-a, which Zig rejects as a CPU name
    env["CC"] = "zig cc"
    env["CXX"] = "zig c++"
    env["AR"] = "zig ar"
    env["RANLIB"] = "zig ranlib"
    # Zig's linker takes each input's type from its extension and rejects .os
    env["SHOBJSUFFIX"] = ".o"
    # SCons runs tools without HOME, where Zig keeps its cache by default
    env["ENV"]["ZIG_GLOBAL_CACHE_DIR"] = env.Dir("#.zig-cache").abspath
    env.Append(CCFLAGS=ARM64_TARGET + ["-fPIC", "-Wwrite-strings"])
    env.Append(LINKFLAGS=ARM64_TARGET + ["-Wl,-rpath,$$ORIGIN"])
    env.Append(CPPDEFINES=["LINUX_ENABLED", "UNIX_ENABLED"])
    common_compiler_flags.generate(env)
