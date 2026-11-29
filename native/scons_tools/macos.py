# godot-cpp's macOS platform tool, replaced through its custom_tools option:
# Zig has its own macOS headers and libSystem stub, so it needs no Xcode SDK.
import common_compiler_flags

# One architecture per run (Zig has no universal builds); native/build.sh joins
# them. The versions are Godot's own minimums (platform/macos/detect.py).
TARGETS = {"arm64": "aarch64-macos.11.0", "x86_64": "x86_64-macos.10.13"}


def exists(env):
    return env.Detect("zig") is not None


def generate(env):
    if env["arch"] not in TARGETS:
        print("macOS builds take arch=arm64 or arch=x86_64.")
        env.Exit(1)

    env["CC"] = "zig cc"
    env["CXX"] = "zig c++"
    env["AR"] = "zig ar"
    env["RANLIB"] = "zig ranlib"
    env["SHLIBSUFFIX"] = ".dylib"
    # Zig's linker takes each input's type from its extension and rejects .os
    env["SHOBJSUFFIX"] = ".o"
    # SCons runs tools without HOME, where Zig keeps its cache by default
    env["ENV"]["ZIG_GLOBAL_CACHE_DIR"] = env.Dir("#.zig-cache").abspath
    target = ["-target", TARGETS[env["arch"]]]
    env.Append(CCFLAGS=target, LINKFLAGS=target)
    env.Append(CPPDEFINES=["MACOS_ENABLED", "UNIX_ENABLED"])

    if env["lto"] == "auto":
        env["lto"] = "none"

    common_compiler_flags.generate(env)
