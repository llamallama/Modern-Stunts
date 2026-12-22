#!/usr/bin/env python3
"""Builds the review gallery: ./build/linux/modern-stunts is run for the assets, tracks and
sequences, then DIR/index.html lists every picture with the view it shows.
Usage: python3 tools/gallery.py [--index-only] [DIR]   (default: gallery/). Needs ./build.sh Linux
first. --index-only rewrites DIR/index.html from the pictures already there.
Folders: shapes/NAME/VIEW.png, cars/ID/VIEW.png, tracks/NAME/VIEW.png, sequences/NAME/NN.png.
Deterministic: the same cameras for every asset, so a re-run shows only what changed."""
import glob, html, math, os, re, select, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "gallery"))
EXE = os.path.join(ROOT, "build/linux/modern-stunts")

# the limit is the first number tools/headroom.sh prints, the rule for every tool
LOAD_MAX = int(subprocess.run(["bash", os.path.join(ROOT, "tools", "headroom.sh")], capture_output=True, text=True, check=True, timeout=60).stdout.split()[0])
GAME_TIMEOUT = 3600  # seconds for one run of the game
FFMPEG_TIMEOUT = 60  # seconds to read one picture
XVFB_TIMEOUT = 30  # seconds for Xvfb to report its display
XVFB_SCREEN = "1920x1440x24"  # project.godot's window size override
GAME_ENV = None  # the environment of every game run, set by main()

SHAPE_VIEWS = {
    "near_south": "camera south of the asset, level-ish (15 deg up), 1.8 radii away",
    "near_east": "camera east, 15 deg, 1.8 radii", "near_north": "camera north, 15 deg, 1.8 radii",
    "near_west": "camera west, 15 deg, 1.8 radii",
    "near_3q_high_se": "south-east three-quarter from 40 deg above, 1.8 radii",
    "near_3q_high_nw": "north-west three-quarter from 40 deg above, 1.8 radii",
    "top": "straight down, 2.4 radii",
    "under_3q_sw": "south-west three-quarter from 30 deg below (cars are lifted off the ground), 1.8 radii",
    "far_3q_se": "south-east three-quarter from 25 deg, 5 radii (silhouette)",
    "far_3q_nw": "north-west three-quarter from 25 deg, 5 radii (silhouette)",
}


def gallery_size():
    """Gallery.SIZE, the size of the shape and car pictures."""
    code = open(os.path.join(ROOT, "game", "gallery.gd")).read()
    return "x".join(re.search(r"const SIZE := Vector2i\((\d+), (\d+)\)", code).groups())


def start_xvfb():
    """Its own Xvfb display, so window sizes never depend on the desktop."""
    read_end, write_end = os.pipe()
    xvfb = subprocess.Popen(["Xvfb", "-displayfd", str(write_end), "-screen", "0", XVFB_SCREEN, "-nolisten", "tcp", "-noreset"],
                            pass_fds=(write_end,), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    os.close(write_end)
    ready, _, _ = select.select([read_end], [], [], XVFB_TIMEOUT)
    number = os.read(read_end, 64).decode().strip() if ready else ""
    os.close(read_end)
    if not number:
        xvfb.kill()
        xvfb.wait()
        sys.exit(f"Xvfb reported no display within {XVFB_TIMEOUT} s")
    return xvfb, ":" + number


def run(name, args):
    """Runs the game, its output in OUT/logs/NAME.log; any failure ends the tool."""
    print(" ".join(args), flush=True)
    log = os.path.join(OUT, "logs", name + ".log")
    os.makedirs(os.path.dirname(log), exist_ok=True)
    with open(log, "w") as f:
        try:
            done = subprocess.run([EXE, "--display-driver", "x11", "--audio-driver", "Dummy", "--"] + args, cwd=ROOT, env=GAME_ENV,
                                  stdout=f, stderr=subprocess.STDOUT, timeout=GAME_TIMEOUT)
        except subprocess.TimeoutExpired:
            sys.exit(f"the game ran past {GAME_TIMEOUT} s, log in {log}")
    if done.returncode != 0:
        sys.exit(f"the game exited with {done.returncode}, log in {log}")
    with open(log, errors="replace") as f:
        error = next((line.strip() for line in f if "SCRIPT ERROR" in line or "Parse Error" in line), None)
    if error:
        sys.exit(f"{error}\nscript error, log in {log}")


def take(src, dst):
    """Renames a picture the game had to write; a missing one ends the tool."""
    if not os.path.exists(src):
        sys.exit(f"the game wrote no {src}")
    os.replace(src, dst)


def track_cams():
    """8 top-down tiles (70 units up, about 16 x 9 tiles each) and 4 oblique views of the whole map."""
    cams = []
    for r in (3.5, 10.5, 17.5, 24.5):
        for c in (7.5, 22.5):
            cams.append((f"top_c{int(c):02d}_r{int(r):02d}", f"{c},70,{r},0,-1.5708"))
    for name, yaw in (("oblique_from_south", 0.0), ("oblique_from_east", -math.pi / 2), ("oblique_from_north", math.pi), ("oblique_from_west", math.pi / 2)):
        d = 24.0
        cams.append((name, f"{15 + math.sin(yaw) * d:.2f},100,{15 - math.cos(yaw) * d:.2f},{yaw:.4f},-0.5"))
    return cams


# Design choice: a picture with less than this share of pixels other than ground
# and sky is dropped from the review gallery.
SPARSE_SHAPE = 0.005
SPARSE_TRACK = 0.012


def background_colours():
    """The ground and sky colours the game wrote (palette entries 108 and 116)."""
    with open(os.path.join(OUT, "ground_sky.txt")) as f:
        return [tuple(bytes.fromhex(hexcode)) for hexcode in f.read().split()]


def drop_sparse():
    """Deletes pictures where almost nothing but ground or sky is visible, and
    lists each one on the console and in OUT/dropped.txt for the index."""
    from concurrent.futures import ThreadPoolExecutor
    background = background_colours()

    def content(path):
        """The share of non-background pixels, or an error message."""
        cmd = ["ffmpeg", "-loglevel", "error", "-i", path, "-vf", "scale=160:90:flags=neighbor,format=rgb24", "-f", "rawvideo", "-"]
        try:
            done = subprocess.run(cmd, capture_output=True, timeout=FFMPEG_TIMEOUT)
        except subprocess.TimeoutExpired:
            return path, None, f"ffmpeg ran past {FFMPEG_TIMEOUT} s on {path}"
        raw = done.stdout
        if done.returncode != 0 or not raw:
            return path, None, f"ffmpeg cannot read {path}: {done.stderr.decode(errors='replace').strip()}"
        n = len(raw) // 3
        other = sum(1 for k in range(0, len(raw), 3) if (raw[k], raw[k + 1], raw[k + 2]) not in background)
        return path, other / max(n, 1), None

    files = sorted(glob.glob(os.path.join(OUT, "shapes", "*", "*.png")) + glob.glob(os.path.join(OUT, "tracks", "*", "*.png")))
    dropped = []
    with ThreadPoolExecutor(LOAD_MAX) as ex:
        for path, frac, error in ex.map(content, files):
            if error:
                ex.shutdown(cancel_futures=True)
                sys.exit(error)
            limit = SPARSE_SHAPE if "/shapes/" in path else SPARSE_TRACK
            if frac < limit:
                os.remove(path)
                rel = os.path.relpath(path, OUT)
                print(f"dropped {rel}: {frac:.2%} not ground or sky")
                dropped.append(f"{rel} {frac:.6f}\n")
    with open(os.path.join(OUT, "dropped.txt"), "w") as f:
        f.writelines(dropped)


def main():
    global GAME_ENV
    os.makedirs(OUT, exist_ok=True)
    xvfb, display = start_xvfb()
    GAME_ENV = {k: v for k, v in os.environ.items() if k != "WAYLAND_DISPLAY"}
    GAME_ENV.update(DISPLAY=display, LP_NUM_THREADS=str(LOAD_MAX))
    try:
        make()
    finally:
        xvfb.terminate()
        xvfb.wait(timeout=XVFB_TIMEOUT)


def make():
    """Runs the game for every picture, then writes the index."""
    # 1. shapes and cars (in-engine)
    run("shapes_and_cars", [f"--gallery={OUT}", "--track=tracks/gallery_empty.trk"])
    # 2. tracks
    tracks = sorted(glob.glob(os.path.join(ROOT, "tracks/validation/*.TRK")))
    cams = track_cams()
    for t in tracks:
        name = os.path.splitext(os.path.basename(t))[0]
        tmp = os.path.join(OUT, "tracks", name)
        run(f"track_{name}", [f"--track={t}", "--cams=" + ";".join(c[1] for c in cams), f"--out={tmp}"])
        for i, (cname, _) in enumerate(cams):
            take(os.path.join(tmp, "cam_%02d.png" % i), os.path.join(tmp, cname + ".png"))
        # the chase view at the start line
        run(f"chase_{name}", [f"--track={t}", "--no-intro", "--camera=2", "--drive-shots=3", f"--out={tmp}/drive"])
        take(os.path.join(tmp, "drive", "drive_00.png"), os.path.join(tmp, "start_line_chase.png"))
        os.rmdir(os.path.join(tmp, "drive"))
    drop_sparse()
    # 3. start sequence and crash frames on the default track, Indy car
    sequence("start_truck", "1,15,30,45,56,70,90,120,149,170", ["--car=PMIN", "--camera=2"])
    crash = ["--car=PMIN", "--place=7,8,0", "--input=1", "--crash-at=20", "--camera=2"]
    sequence("crash_explosion", "20,22,24,26,28,30,34,40,50,60", crash)
    sequence("crash_water", "20,24,30,40,60", crash + ["--crash-kind=2"])
    index()


def sequence(name, ticks, args):
    """Numbered frames at the given ticks; a missing frame ends the tool."""
    out = os.path.join(OUT, "sequences", name)
    run(f"sequence_{name}", args + [f"--drive-shots={ticks}", f"--out={out}"])
    for i in range(len(ticks.split(","))):
        frame = os.path.join(out, "drive_%02d.png" % i)
        if not os.path.exists(frame):
            sys.exit(f"the game wrote no {frame}")


def section(title, items, note=""):
    s = f"<h2>{html.escape(title)}</h2>{note}"
    for name, imgs in items:
        s += f"<h3>{html.escape(name)}</h3><div class=g>"
        for path, label in imgs:
            rel = os.path.relpath(path, OUT)
            s += f"<figure><a href='{rel}'><img loading=lazy src='{rel}'></a><figcaption>{html.escape(label)}</figcaption></figure>"
        s += "</div>"
    return s


def listing(base, describe):
    items = []
    for d in sorted(glob.glob(os.path.join(OUT, base, "*"))):
        imgs = sorted(glob.glob(os.path.join(d, "*.png")))
        items.append((os.path.basename(d), [(p, describe(os.path.basename(p)[:-4])) for p in imgs]))
    return items


def dropped_section():
    """The pictures drop_sparse deleted, from OUT/dropped.txt."""
    path = os.path.join(OUT, "dropped.txt")
    if not os.path.exists(path):
        return ""
    rows = [line.split() for line in open(path) if line.strip()]
    s = f"<h2>Dropped as almost all ground or sky ({len(rows)})</h2><ul>"
    s += "".join(f"<li>{html.escape(rel)}: {float(frac):.2%} not ground or sky</li>" for rel, frac in rows)
    return s + "</ul>"


def describe(stem):
    return stem.replace("_", " ")


def index():
    body = f"<h1>Modern Stunts review gallery</h1><p>Generated by tools/gallery.py. Shapes and cars: {gallery_size()}, camera relative to the asset's bounding sphere, same set for every asset. Tracks: full window size.</p>"
    legend = "<h2>Legend</h2><ul>" + "".join(f"<li><b>{html.escape(k.replace('_', ' '))}</b>: {html.escape(v)}</li>" for k, v in SHAPE_VIEWS.items())
    legend += "<li><b>straight / lock right / lock left</b>: wheels straight or at full steering lock; <b>brake</b>: brake lights on; <b>paintN</b>: paint job N.</li>"
    legend += "<li><b>top cNN rNN</b> (tracks): straight down over tile column NN, row NN (item file row), 70 units up, about 16 x 9 tiles; <b>oblique from X</b>: the whole map from that side, 100 units up.</li>"
    legend += "<li><b>start line chase</b>: chase camera at the start line, 260 back, 110 up. Sequences are numbered frames.</li></ul>"
    body += legend
    body += dropped_section()
    body += section("Cars (every ST*.P3S)", listing("cars", describe))
    body += section("Shapes (every shape of GAME1/GAME2)", listing("shapes", describe))
    body += section("Tracks (validation V01-V19)", listing("tracks", describe))
    def seq_label(stem):
        return "frame " + stem.split("_")[-1]
    body += section("Sequences", listing("sequences", seq_label))
    css = "body{font-family:sans-serif;background:#222;color:#ddd;margin:16px}.g{display:flex;flex-wrap:wrap;gap:8px}figure{margin:0;width:320px}img{width:320px;display:block}figcaption{font-size:12px}a{color:#8cf}"
    open(os.path.join(OUT, "index.html"), "w").write(f"<!doctype html><meta charset=utf-8><title>Stunts gallery</title><style>{css}</style>{body}")


if __name__ == "__main__":
    if "--index-only" in sys.argv:
        sys.argv.remove("--index-only")
        OUT = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "gallery"))
        index()
    else:
        main()
