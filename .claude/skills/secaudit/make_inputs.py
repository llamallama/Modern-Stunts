#!/usr/bin/env python3
"""make_inputs.py OUT MAIN_WORKTREE [GAME_DIR REPO REPLAYS_ZIP]

Builds OUT/inputs/ and OUT/inputs/manifest.json for diff_readers.gd: valid
files (the game, the repository, plugin archives, sampled Chocolate replays,
files main's own writers make) and fuzzed copies of each, every one tagged
with the reader that runs it. Standard library only; run with python3 -I.
"""
import json
import os
import random
import shutil
import subprocess
import sys
import zipfile

OUT = os.path.abspath(sys.argv[1])
MAIN = os.path.abspath(sys.argv[2])
HOME = os.path.expanduser("~")
GAME = sys.argv[3] if len(sys.argv) > 3 else HOME + "/Downloads/stunts"
REPO = sys.argv[4] if len(sys.argv) > 4 else os.path.abspath(
    os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
REPLAYS = sys.argv[5] if len(sys.argv) > 5 else (
    REPO + "/scratch/chocolate/repo/tools/scripts/rpls_golden/replays.zip")
IMAGE = "docker.io/barichello/godot-ci:4.7.2"

SEED = 20260101
REPLAY_COUNT = 300
# fuzzed variants per valid file, by reader family
FUZZ = {"trk": 40, "rpl": 8, "trx": 60, "rpx": 60, "hig": 30, "blob": 16,
        "font": 40, "sound": 20, "h3d": 6, "settings": 80, "plugin_cfg": 60,
        "archive": 24}

IN = os.path.join(OUT, "inputs")
entries = []  # {file, reader, kind, origin}
counter = [0]


def put(sub, name, data):
    path = os.path.join(IN, sub, name)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(data)
    return sub + "/" + name


def add(rel, readers, kind, origin):
    for r in readers:
        entries.append({"file": rel, "reader": r, "kind": kind, "origin": origin})


def uid():
    counter[0] += 1
    return "%05d" % counter[0]


# ---- mutations ----
CUTS = [0, 1, 2, 3, 4, 8, 16, 26]
C16 = [0xFFFF, 0x8000, 0x7FFF, 0x4000, 0x0100, 0x0000, 0xFFFE]
C32 = [0xFFFFFFFF, 0x7FFFFFFF, 0x80000000, 0x10000000, 0x00FFFFFF, 0x0000FFFF]
OFF16 = list(range(0, 28, 2))
OFF32 = list(range(0, 28, 4))
BIN_OPS = ["flip1", "flip8", "cut", "repeat", "swap", "cnt16", "cnt32"]
TXT_OPS = ["lndel", "lndup", "lnjunk", "lnhuge", "lncut", "lnquote", "lndeep"]
HUGE = [b"99999999999999999999", b"-1", b"1e999", b"4294967296", b"\"" + b"A" * 5000 + b"\"",
        b"[" * 300, b"{" * 300, b"Object(Node,\"x\":1)", b"nan", b"0x7FFFFFFFFFFFFFFF"]


def mutate(data, rng, op):
    d = bytearray(data)
    n = len(d)
    if op == "flip1" and n:
        i = rng.randrange(n)
        d[i] ^= 1 << rng.randrange(8)
    elif op == "flip8" and n:
        for _ in range(8):
            d[rng.randrange(n)] ^= 1 << rng.randrange(8)
    elif op == "cut":
        opts = [c for c in CUTS + [n // 4, n // 2, n - 1, n - 2] if 0 <= c < n]
        opts.append(rng.randrange(n) if n else 0)
        d = d[:rng.choice(opts)]
    elif op == "repeat" and n:
        a = rng.randrange(n)
        ln = rng.randrange(1, min(n - a, 4096) + 1)
        d[a:a] = d[a:a + ln] * rng.choice([2, 3, 9])
    elif op == "swap" and n > 8:
        ln = rng.randrange(1, min(n // 2, 512) + 1)
        a = rng.randrange(0, n - 2 * ln + 1)
        b = rng.randrange(a + ln, n - ln + 1)
        d[a:a + ln], d[b:b + ln] = d[b:b + ln], d[a:a + ln]
    elif op == "cnt16" and n >= 2:
        offs = [o for o in OFF16 + [n - 2, rng.randrange(max(n - 1, 1))] if o + 2 <= n]
        o = rng.choice(offs)
        d[o:o + 2] = rng.choice(C16).to_bytes(2, "little")
    elif op == "cnt32" and n >= 4:
        offs = [o for o in OFF32 + [n - 4, rng.randrange(max(n - 3, 1))] if o + 4 <= n]
        o = rng.choice(offs)
        d[o:o + 4] = rng.choice(C32).to_bytes(4, "little")
    elif op in TXT_OPS:
        lines = bytes(d).split(b"\n")
        k = rng.randrange(len(lines))
        if op == "lndel":
            del lines[k]
        elif op == "lndup":
            lines.insert(k, lines[k])
        elif op == "lnjunk":
            lines.insert(k, bytes(rng.randrange(256) for _ in range(rng.randrange(1, 40))))
        elif op == "lnhuge":
            ln = lines[k]
            if b"=" in ln:
                lines[k] = ln.split(b"=")[0] + b"=" + rng.choice(HUGE)
            else:
                lines[k] = rng.choice(HUGE)
        elif op == "lncut":
            lines[k] = lines[k][:rng.randrange(len(lines[k]) + 1)]
        elif op == "lnquote":
            ln = lines[k]
            lines[k] = ln.replace(b'"', b"", 1) if b'"' in ln else ln + b'"'
        elif op == "lndeep":
            lines.insert(k, b"x=" + b"[" * 80 + b"1" + b"]" * 80)
        d = bytearray(b"\n".join(lines))
    return bytes(d)


def fuzz(data, family, key, text=False):
    """Variants (name, bytes) of data, fixed by SEED and key."""
    rng = random.Random("%s:%s" % (SEED, key))
    ops = BIN_OPS + (TXT_OPS if text else [])
    out = []
    seen = {data}
    want = FUZZ[family]
    order = []
    tries = 0
    while len(out) < want and tries < want * 6:
        if not order:
            order = ops[:]
            rng.shuffle(order)
        op = order.pop()
        tries += 1
        m = mutate(data, rng, op)
        if m in seen:
            continue
        seen.add(m)
        out.append(("%s%d" % (op, len(out)), m))
    return out


# ---- sources ----
def read(path):
    with open(path, "rb") as f:
        return f.read()


def blob_readers(ext):
    e = ext.upper()
    if e in ("RES", "PRE", "PLB", "PES"):
        return ["res", "sprite", "pack"]
    if e in ("PVS", "VSH", "3SH", "P3S"):
        return ["res", "shape", "pack"]
    if e == "FNT":
        return ["font", "pack"]
    if e in ("KMS", "VCE", "SFX", "DRV"):
        return ["sound", "pack"]
    if e in ("CMN", "COD", "DIF", "HDR", "DAT", "ICO"):
        return ["pack"]
    return []


def family_of(readers):
    if "sound" in readers:
        return "sound"
    if "font" in readers:
        return "font"
    return "blob"


def add_car(data, kind, origin):
    rel = put("car", uid() + "/CARTST.RES", data)
    add(rel, ["car"], kind, origin)


def add_blob(name, data, origin, is_car=False):
    ext = name.rsplit(".", 1)[-1]
    readers = blob_readers(ext)
    if not readers:
        return
    car = is_car and ext.upper() == "RES" and name.upper().startswith("CAR")
    rel = put("blob", "v_" + origin + "_" + name, data)
    add(rel, readers, "valid", origin + "/" + name)
    if car:
        add_car(data, "valid", origin + "/" + name)
    for tag, m in fuzz(data, family_of(readers), origin + "/" + name):
        rel = put("blob", "f_%s_%s_%s" % (origin, tag, name), m)
        add(rel, readers, "fuzzed", "%s/%s %s" % (origin, name, tag))
        if car:
            add_car(m, "fuzzed", "%s/%s %s" % (origin, name, tag))


def add_simple(sub, reader, name, data, origin, text=False, own_dir=False):
    def place(nm, dt):
        if own_dir:
            return put(sub, uid() + "/" + nm, dt)
        return put(sub, nm, dt)
    add(place("v_%s_%s" % (origin, name), data), [reader], "valid", origin + "/" + name)
    for tag, m in fuzz(data, reader, origin + "/" + name, text):
        rel = place("f_%s_%s_%s" % (origin, tag, name), m)
        add(rel, [reader], "fuzzed", "%s/%s %s" % (origin, name, tag))


def add_edge(sub, reader, name, data, origin, own_dir=False, expected=""):
    nm = "e_%s_%s" % (origin, name)
    rel = put(sub, (uid() + "/" + nm) if own_dir else nm, data)
    e = {"file": rel, "reader": reader, "kind": "edge", "origin": origin + "/" + name}
    if expected:
        e["expected"] = expected
    entries.append(e)


def ext_of(name):
    return name.rsplit(".", 1)[-1] if "." in name else ""


def game_files():
    for name in sorted(os.listdir(GAME)):
        p = os.path.join(GAME, name)
        if not os.path.isfile(p):
            continue
        e = ext_of(name).upper()
        data = read(p)
        if e == "TRK":
            add_simple("trk", "trk", name, data, "game")
        elif e == "RPL":
            add_simple("rpl", "rpl", name, data, "game")
        elif e == "RPX":
            add_simple("rpx", "rpx", name, data, "game", text=True)
        elif e == "TRX":
            add_simple("trx", "trx", name, data, "game", text=True)
        elif e == "HIG":
            add_simple("hig", "hig", name, data, "game")
        else:
            add_blob(name, data, "game", is_car=True)


def repo_files():
    for name in sorted(os.listdir(REPO + "/tracks")):
        p = os.path.join(REPO, "tracks", name)
        if os.path.isfile(p) and ext_of(name).upper() == "TRK":
            add_simple("trk", "trk", name, read(p), "tracks")
    vdir = REPO + "/tracks/validation"
    for name in sorted(os.listdir(vdir)):
        if ext_of(name).upper() == "TRK":
            add_simple("trk", "trk", name, read(os.path.join(vdir, name)), "validation")
    cdir = REPO + "/cars"
    for name in sorted(os.listdir(cdir)):
        data = read(os.path.join(cdir, name))
        if ext_of(name).upper() == "H3D":
            add_simple("h3d", "h3d", name, data, "cars", own_dir=True)
        else:
            add_blob(name, data, "cars", is_car=True)


def replays():
    z = zipfile.ZipFile(REPLAYS)
    names = sorted(n for n in z.namelist() if n.lower().endswith(".rpl"))
    rng = random.Random("%s:replays" % SEED)
    for name in sorted(rng.sample(names, min(REPLAY_COUNT, len(names)))):
        add_simple("rpl", "rpl", os.path.basename(name), z.read(name), "choc")


def plugin_dirs():
    out = []
    for pat in ("game/plugins", "docs/plugin_examples"):
        base = os.path.join(REPO, pat)
        for d in sorted(os.listdir(base)):
            if os.path.isfile(os.path.join(base, d, "plugin.cfg")):
                out.append(os.path.join(base, d))
    out.append(REPO + "/docs/plugin_sample")
    return out


def podman(env, script):
    cmd = ["podman", "run", "--rm", "--network=none", "-e", "STUNTS_DIR=/data/"]
    for k, v in env.items():
        cmd += ["-e", "%s=%s" % (k, v)]
    cmd += ["-v", GAME + ":/data:ro,Z", "-v", MAIN + ":/work:Z", "-v", OUT + ":/out:Z",
            "-w", "/work/game", IMAGE, "timeout", "-k", "10", "900", "godot",
            "--headless", "--script", script]
    r = subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True)
    if r.returncode != 0:
        sys.stderr.write(r.stdout[-3000:] + r.stderr[-3000:])
        sys.exit("make_inputs: %s failed" % script)


def plugins():
    stage = os.path.join(OUT, "stage")
    if os.path.isdir(stage):
        shutil.rmtree(stage)
    for src in plugin_dirs():
        shutil.copytree(src, os.path.join(stage, "plugins", os.path.basename(src)))
    for src in plugin_dirs():
        data = read(os.path.join(src, "plugin.cfg"))
        add_simple("plugin_cfg", "plugin_cfg", "plugin.cfg", data,
                   "plugin_" + os.path.basename(src), text=True, own_dir=True)
    arch = os.path.join(IN, "archive")
    os.makedirs(arch, exist_ok=True)
    made = {}
    for src in plugin_dirs():
        folder = os.path.basename(src)
        rel = "plugins/" + folder
        for tag, cmd in (("zip_r", ["zip", "-q", "-r"]), ("zip_rD", ["zip", "-q", "-r", "-D"]),
                         ("7z", ["7z", "a", "-tzip", "-bso0", "-bsp0"])):
            target = os.path.join(arch, "%s_%s.zip" % (folder, tag))
            subprocess.run(cmd + [target, rel], cwd=stage, check=True,
                           stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL)
            made[os.path.basename(target)] = tag
        target = os.path.join(arch, "%s_py.zip" % folder)
        with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as z:
            for root, _dirs, files in sorted(os.walk(os.path.join(stage, rel))):
                for f in sorted(files):
                    full = os.path.join(root, f)
                    z.write(full, os.path.relpath(full, stage))
        made[os.path.basename(target)] = "py"
    podman({"SRC": "/out/stage/plugins", "OUT": "/out/inputs/archive"}, "/out/gen/make_pck.gd")
    for name in sorted(os.listdir(arch)):
        tag = "pck" if name.endswith(".pck") else made[name]
        data = read(os.path.join(arch, name))
        entries.append({"file": "archive/" + name, "reader": "archive", "kind": "valid",
                        "origin": "archive/" + tag})
        ext = "pck" if name.endswith(".pck") else "zip"
        for t, m in fuzz(data, "archive", "archive/" + name):
            rel = put("archive", "f_%s_%s.%s" % (t, name.rsplit(".", 1)[0], ext), m)
            entries.append({"file": rel, "reader": "archive", "kind": "fuzzed",
                            "origin": "archive/%s %s" % (name, t)})
    shutil.rmtree(stage)


def samples():
    raw = os.path.join(IN, "gen_raw")
    os.makedirs(raw, exist_ok=True)
    podman({"GEN_OUT": "/out/inputs/gen_raw"}, "/out/gen/gen_samples.gd")
    for name in sorted(os.listdir(raw)):
        data = read(os.path.join(raw, name))
        e = ext_of(name).upper()
        if name.startswith("edge_") or name == "edgeall.cfg":
            continue
        if name.startswith("settings"):
            add_simple("settings", "settings", name, data, "writer", text=True, own_dir=True)
        elif e == "TRX":
            add_simple("trx", "trx", name, data, "writer", text=True)
        elif e == "RPX":
            add_simple("rpx", "rpx", name, data, "writer", text=True)
        elif e == "HIG":
            add_simple("hig", "hig", name, data, "writer")
    for name in sorted(os.listdir(raw)):
        if name.startswith("edge_"):
            reader = "trx" if name.upper().endswith(".TRX") else "rpx"
            if reader in ("trx", "rpx") and ext_of(name).upper() in ("TRX", "RPX"):
                add_edge(reader, reader, name, read(os.path.join(raw, name)), "writer")
    edge_settings(raw)
    shutil.rmtree(raw)


CFG_BASE = [b"[plugin]", b'id="sample"', b'name="Sample"', b'version="1.0"', b"api=1",
            b'entry="main.gd"', b'layers=["menu"]', b'requires=["lifecycle"]',
            b'description="An edge case."']


def cfg(**swap):
    lines = list(CFG_BASE)
    for k, v in swap.items():
        for i, ln in enumerate(lines):
            if ln.startswith(k.encode() + b"="):
                lines[i] = v
    return lines


def edge_plugin_cfgs():
    j = lambda ls: b"\n".join(ls) + b"\n"
    cases = {
        "trailing_comma": j(cfg(layers=b'layers=["menu",]')),
        "multiline_array": j(cfg(layers=b'layers=[\n"menu",\n"sim"\n]')),
        "multiline_dict": j(cfg() + [b"[options]", b'strength={\n"type": "int",\n"min": 10,\n'
                                     b'"max": 100,\n"default": 25,\n}']),
        "semicolon_comments": j([b"; top"] + [ln + b" ; after" if b"=" in ln else ln
                                              for ln in cfg()]),
        "hash_comments": j([b"# top"] + [ln + b" # after" if b"=" in ln else ln
                                         for ln in cfg()]),
        "hash_in_string": j(cfg(description=b'description="a # b ; c"')),
        "crlf": b"\r\n".join(cfg()) + b"\r\n",
        "bom": b"\xef\xbb\xbf" + j(cfg()),
        "fffd": j(cfg(name='name="Sa�mple"'.encode())),
        "utf8": j(cfg(name='name="Café ☃ 日本"'.encode())),
        "latin1": (j(cfg(name=b'name="Caf\xe9"')), "refused"),
    }
    for k, v in cases.items():
        data, exp = v if isinstance(v, tuple) else (v, "")
        add_edge("plugin_cfg", "plugin_cfg", "plugin.cfg", data, "cfg_" + k,
                 own_dir=True, expected=exp)


def edge_settings(raw):
    base = read(os.path.join(raw, "settings_2.cfg"))
    extra = '\n[plugin.u]\nname="a�b"\n"k�"=1\n'.encode()
    cases = {"fffd": base + extra, "crlf": base.replace(b"\n", b"\r\n"),
             "bom": b"\xef\xbb\xbf" + base}
    for k, v in cases.items():
        add_edge("settings", "settings", "settings.cfg", v, "settings_" + k, own_dir=True)
    add_edge("settings", "settings", "settings.cfg", read(os.path.join(raw, "edgeall.cfg")),
             "settings_alltypes", own_dir=True)


def edge_files():
    for name in sorted(os.listdir(GAME)):
        if ext_of(name).upper() == "HIG":
            data = read(os.path.join(GAME, name))
            for n in (1, 16, 4000):
                add_edge("hig", "hig", name, data + bytes(range(n % 251, n % 251 + 1)) * n,
                         "trail%d" % n)
    rng = random.Random("%s:edge" % SEED)
    reps = []
    for name in sorted(os.listdir(GAME)):
        if ext_of(name).lower() == "rpl":
            reps.append((name, read(os.path.join(GAME, name)), "game"))
    z = zipfile.ZipFile(REPLAYS)
    names = sorted(n for n in z.namelist() if n.lower().endswith(".rpl"))
    for name in sorted(rng.sample(names, 12)):
        reps.append((os.path.basename(name), z.read(name), "choc"))
    for name, data, org in reps:
        for n in (1, 16, 4000):
            add_edge("rpl", "rpl", name, data + b"\x5a" * n, "%s_trail%d" % (org, n))


def stage_plugin(root, folder, src, extras):
    if os.path.isdir(root):
        shutil.rmtree(root)
    shutil.copytree(src, os.path.join(root, "plugins", folder))
    for rel, data in extras.items():
        path = os.path.join(root, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        if rel.endswith("/"):
            os.makedirs(path, exist_ok=True)
        else:
            with open(path, "wb") as f:
                f.write(data)


class Stream:
    """A write-only file: zipfile then writes data descriptors."""
    def __init__(self, f):
        self.f = f

    def write(self, b):
        return self.f.write(b)

    def flush(self):
        self.f.flush()


def zip_tree(root, target, mode, comment=b""):
    entries_ = []
    for base, dirs, files in sorted(os.walk(root)):
        for d in sorted(dirs):
            entries_.append(os.path.relpath(os.path.join(base, d), root) + "/")
        for f in sorted(files):
            entries_.append(os.path.relpath(os.path.join(base, f), root))
    if mode == "stream":
        with open(target, "wb") as raw:
            with zipfile.ZipFile(Stream(raw), "w", zipfile.ZIP_DEFLATED) as z:
                for e in entries_:
                    if not e.endswith("/"):
                        z.write(os.path.join(root, e), e)
        return
    with zipfile.ZipFile(target, "w", zipfile.ZIP_STORED if mode == "stored" else zipfile.ZIP_DEFLATED) as z:
        z.comment = comment
        for e in entries_:
            z.write(os.path.join(root, e), e)


def edge_archives():
    arch = os.path.join(IN, "archive")
    work = os.path.join(OUT, "edge_stage")
    cases = {
        "root_docs": {"README.md": b"# r\n", "README": b"r\n", "LICENSE": b"MIT\n",
                      "License.txt": b"MIT\n"},
        "macosx": {"__MACOSX/plugins/FOLDER/._plugin.cfg": b"\0\5\x16\7",
                   "__MACOSX/._plugins": b"\0\5\x16\7"},
        "ds_store": {".DS_Store": b"\0\0\0\1Bud1", "plugins/FOLDER/.DS_Store": b"\0\0\0\1Bud1"},
        "empty_dir": {"plugins/FOLDER/empty/": b""},
        "comment": {}, "stored": {}, "stream": {},
    }
    for folder, src in (("boost", REPO + "/game/plugins/boost"),
                        ("plugin_sample", REPO + "/docs/plugin_sample")):
        for case, extras in cases.items():
            ex = {k.replace("FOLDER", folder): v for k, v in extras.items()}
            stage_plugin(work, folder, src, ex)
            name = "%s_%s.zip" % (folder, case)
            target = os.path.join(arch, "e_" + name)
            if case == "empty_dir":
                subprocess.run(["zip", "-q", "-r", target, "."], cwd=work, check=True,
                               stdin=subprocess.DEVNULL)
            elif case == "stored":
                subprocess.run(["zip", "-q", "-r", "-0", target, "."], cwd=work, check=True,
                               stdin=subprocess.DEVNULL)
            else:
                zip_tree(work, target, case, b"a zip comment" if case == "comment" else b"")
            entries.append({"file": "archive/e_" + name, "reader": "archive", "kind": "edge",
                            "origin": "archive/" + name})
    shutil.rmtree(work)


GEN_SAMPLES = r'''extends HeadlessTool
## Files as main's own writers make them.


func _init() -> void:
	var out := OS.get_environment("GEN_OUT")
	DirAccess.make_dir_recursive_absolute(out)
	var data := OS.get_environment("STUNTS_DIR")
	var base := FileAccess.get_file_as_bytes(data.path_join("AP_24.TRK"))
	var t := Track.from_bytes(base)
	t.take_pieces({"track_pieces": "1.0"}, [{"plugin": "track_pieces", "piece": "ramp", "col": 3, "row": 4}])
	t.write_sidecar(out.path_join("s1.TRK"))
	t.take_pieces({"track_pieces": "1.2", "other": "2"}, [
		{"plugin": "track_pieces", "piece": "loop", "col": 0, "row": 29},
		{"plugin": "other", "piece": "", "col": 29, "row": 0}])
	t.options = {"track_pieces": {"speed": 5, "label": "x y", "on": true, "scale": 1.5}}
	t.write_sidecar(out.path_join("s2.TRK"))
	var many := []
	for i in 30:
		many.append({"plugin": "track_pieces", "piece": "p%d" % i, "col": i, "row": 29 - i})
	t.take_pieces({"track_pieces": "3"}, many)
	t.options = {}
	t.write_sidecar(out.path_join("s3.trk"))
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var bits := PackedInt64Array()
	for i in 500:
		bits.append(rng.randi() & 0xFFFF)
	ReplayFile.write_sidecar(out.path_join("r1.RPL"), {"boost": "1.0"}, PackedStringArray(["boost"]), bits, 100)
	ReplayFile.write_sidecar(out.path_join("r2.rpl"), {"boost": "1.0", "respawner": "2"},
			PackedStringArray(["boost", "respawn", "horn"]), bits, 500, t,
			{"boost": {"amount": 2, "mode": "fast"}}, true)
	t.take_pieces({"track_pieces": "1"}, [{"plugin": "track_pieces", "piece": "a", "col": 1, "row": 1}])
	ReplayFile.write_sidecar(out.path_join("r3.RPL"), {"track_pieces": "1"}, PackedStringArray(), bits, 300, t)
	var h := HighScores.new()
	h.write_empty(out.path_join("EMPTY.HIG"))
	var h2 := HighScores.new()
	h2.load(data.path_join("DEFAULT.HIG"))
	h2.path = out.path_join("NEW.HIG")
	var entry := PackedByteArray()
	entry.resize(HighScores.ENTRY_SIZE)
	for k in 0x28:
		entry[k] = 0x41 + k % 26
	entry.encode_u16(HighScores.TIME, 1234)
	h2.insert(1234, entry)
	h2.write()
	var s := GameSettings.new()
	s.path = out.path_join("settings_1.cfg")
	s.set_music(0)
	s.set_effects(1)
	s.set_sound_card("mt")
	s.set_window("windowed", Vector2i(1280, 720))
	s.set_input_bindings("accelerate", PackedStringArray(["Up", "W"]))
	s.set_controller_value("rumble", true)
	s.set_plugin_enabled("boost", false)
	s.set_plugin_option("boost", "amount", 3.5)
	s.set_plugin_option("x", "list", [1, 2, {"a": 1}])
	var s2 := GameSettings.new()
	s2.path = out.path_join("settings_2.cfg")
	s2.set_window("fullscreen", Vector2i.ZERO)
	s2.set_plugin_option("v", "pos", Vector2(1.5, 2))
	s2.set_plugin_option("v", "col", Color(0.1, 0.2, 0.3))
	s2.set_plugin_option("v", "bytes", PackedByteArray([1, 2, 255]))
	s2.set_plugin_option("v", "text", "line\nbreak \"quoted\" \\ back")
	s2.set_plugin_option("v", "big", 1 << 40)
	s2.set_plugin_option("v", "nested", {"a": [1, 2.5, "x"], "b": {"c": true, "d": null}})
	s2.set_plugin_option("v", "ints", PackedInt32Array([1, -2, 3]))
	s2.set_controller_value("bindings", {"pad": ["a", "b"]})
	var s3 := GameSettings.new()
	s3.path = out.path_join("settings_3.cfg")
	s3.set_plugin_option("p", "one", 1)
	var sa := GameSettings.new()
	sa.path = out.path_join("edgeall.cfg")
	sa.set_music(0)
	sa.set_effects(0)
	sa.set_sound_card("mt")
	sa.set_window("windowed", Vector2i(800, 600))
	sa.set_input_bindings("accelerate", PackedStringArray(["Up"]))
	sa.set_controller_value("rumble", true)
	sa.set_controller_value("rumble_off", false)
	sa.set_controller_value("lights", 0.5)
	sa.set_controller_value("bindings", {"a": ["x"]})
	sa.set_plugin_enabled("p", true)
	sa.set_plugin_option("p", "b", true)
	sa.set_plugin_option("p", "i", -5)
	sa.set_plugin_option("p", "f", 2.25)
	sa.set_plugin_option("p", "s", "text")
	sa.set_plugin_option("p", "v2", Vector2(1, 2))
	sa.set_plugin_option("p", "v2i", Vector2i(3, 4))
	sa.set_plugin_option("p", "c", Color(1, 0, 0.5, 1))
	sa.set_plugin_option("p", "a", [1, "two", 3.0])
	sa.set_plugin_option("p", "d", {"k": [1, 2]})
	sa.set_plugin_option("p", "psa", PackedStringArray(["a", "b"]))
	sa.set_plugin_option("p", "pba", PackedByteArray([0, 255]))
	sa.set_plugin_option("p", "nul", null)
	var long := Track.from_bytes(base)
	var pieces := []
	for row in 30:
		for col in 30:
			pieces.append({"plugin": "track_pieces", "piece": "piece%d" % (row * 30 + col), "col": col, "row": row})
	long.take_pieces({"track_pieces": "1.0"}, pieces)
	var opts := {}
	for p in 20:
		var one := {}
		for k in 20:
			one["key%d" % k] = k * p
		opts["plug%d" % p] = one
	long.options = opts
	long.write_sidecar(out.path_join("edge_long.TRK"))
	ReplayFile.write_sidecar(out.path_join("edge_long.RPL"), {"track_pieces": "1.0"}, PackedStringArray(["a", "b"]), bits, 500, long, opts, true)
	finish(0)
'''

MAKE_PCK = r'''extends SceneTree
## SRC (folder holding plugins/<folder>) -> OUT/<folder>.pck, each holding
## res://plugins/<folder>/..., as Godot's PCKPacker writes them.


func _init() -> void:
	var src := OS.get_environment("SRC")
	var out := OS.get_environment("OUT")
	for folder in DirAccess.get_directories_at(src):
		var p := PCKPacker.new()
		p.pck_start(out.path_join(folder + ".pck"))
		_add(p, src.path_join(folder), "res://plugins/" + folder)
		p.flush()
	quit(0)


func _add(p: PCKPacker, dir: String, to: String) -> void:
	for f in DirAccess.get_files_at(dir):
		p.add_file(to.path_join(f), dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		_add(p, dir.path_join(d), to.path_join(d))
'''


def main():
    if os.path.isdir(IN):
        shutil.rmtree(IN)  # a folder this script made
    os.makedirs(IN)
    gen = os.path.join(OUT, "gen")
    os.makedirs(gen, exist_ok=True)
    with open(gen + "/gen_samples.gd", "w") as f:
        f.write(GEN_SAMPLES)
    with open(gen + "/make_pck.gd", "w") as f:
        f.write(MAKE_PCK)
    game_files()
    repo_files()
    replays()
    samples()
    plugins()
    edge_plugin_cfgs()
    edge_files()
    edge_archives()
    for i, e in enumerate(entries):
        e["i"] = i
    with open(os.path.join(IN, "manifest.json"), "w") as f:
        json.dump(entries, f)
    counts = {}
    for e in entries:
        k = (e["reader"], e["kind"])
        counts[k] = counts.get(k, 0) + 1
    for k in sorted(counts):
        print("%-12s %-7s %d" % (k[0], k[1], counts[k]))
    print("total", len(entries))


main()
