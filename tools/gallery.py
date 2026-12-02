#!/usr/bin/env python3
"""Builds the review gallery: ./build/linux/modern-stunts is run for the assets, tracks and
sequences, then DIR/index.html lists every picture with the view it shows.
Usage: python3 tools/gallery.py [--index-only] [DIR]   (default: gallery/). Needs ./build.sh Linux
first. --index-only rewrites DIR/index.html from the pictures already there.
Folders: shapes/NAME/VIEW.png, cars/ID/VIEW.png, tracks/NAME/VIEW.png, sequences/NAME/NN.png.
Deterministic: the same cameras for every asset, so a re-run shows only what changed."""
import glob, html, math, os, re, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "gallery"))
EXE = os.path.join(ROOT, "build/linux/modern-stunts")

# the limit comes from tools/headroom.sh, the one rule for every tool
LOAD_MAX = int(subprocess.run(["bash", os.path.join(ROOT, "tools", "headroom.sh")], capture_output=True, text=True, check=True).stdout.split()[0])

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


def run(args, **kw):
    print(" ".join(args), flush=True)
    done = subprocess.run([EXE, "--"] + args, cwd=ROOT, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3600, **kw)
    if done.returncode != 0:
        sys.exit(f"the game exited with {done.returncode}: {' '.join(args)}")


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
    """Deletes pictures where almost nothing but ground or sky is visible."""
    from concurrent.futures import ThreadPoolExecutor
    background = background_colours()

    def content(path):
        done = subprocess.run(["ffmpeg", "-loglevel", "error", "-i", path, "-vf", "scale=160:90:flags=neighbor,format=rgb24", "-f", "rawvideo", "-"], capture_output=True)
        raw = done.stdout
        if done.returncode != 0 or not raw:
            print(f"cannot read {path}, kept", file=sys.stderr)
            return path, 1.0
        n = len(raw) // 3
        other = sum(1 for k in range(0, len(raw), 3) if (raw[k], raw[k + 1], raw[k + 2]) not in background)
        return path, other / max(n, 1)

    files = glob.glob(os.path.join(OUT, "shapes", "*", "*.png")) + glob.glob(os.path.join(OUT, "tracks", "*", "*.png"))
    with ThreadPoolExecutor(LOAD_MAX) as ex:
        for path, frac in ex.map(content, files):
            limit = SPARSE_SHAPE if "/shapes/" in path else SPARSE_TRACK
            if frac < limit:
                os.remove(path)


def main():
    os.makedirs(OUT, exist_ok=True)
    # 1. shapes and cars (in-engine)
    run([f"--gallery={OUT}", "--track=tracks/gallery_empty.trk"])
    # 2. tracks
    tracks = sorted(glob.glob(os.path.join(ROOT, "tracks/validation/*.TRK")))
    cams = track_cams()
    for t in tracks:
        name = os.path.splitext(os.path.basename(t))[0]
        tmp = os.path.join(OUT, "tracks", name)
        run([f"--track={t}", "--cams=" + ";".join(c[1] for c in cams), f"--out={tmp}"])
        for i, (cname, _) in enumerate(cams):
            src = os.path.join(tmp, "cam_%02d.png" % i)
            if os.path.exists(src):
                os.replace(src, os.path.join(tmp, cname + ".png"))
        # the chase view at the start line
        run([f"--track={t}", "--no-intro", "--camera=2", "--drive-shots=3", f"--out={tmp}/drive"])
        src = os.path.join(tmp, "drive", "drive_00.png")
        if os.path.exists(src):
            os.replace(src, os.path.join(tmp, "start_line_chase.png"))
        try:
            os.rmdir(os.path.join(tmp, "drive"))
        except OSError:
            pass
    drop_sparse()
    # 3. start sequence and crash frames on the default track, Indy car
    seq = os.path.join(OUT, "sequences", "start_truck")
    run(["--car=PMIN", "--camera=2", "--drive-shots=1,15,30,45,56,70,90,120,149,170", f"--out={seq}"])
    crash = os.path.join(OUT, "sequences", "crash_explosion")
    run(["--car=PMIN", "--place=7,8,0", "--input=1", "--crash-at=20", "--camera=2", "--drive-shots=20,22,24,26,28,30,34,40,50,60", f"--out={crash}"])
    water = os.path.join(OUT, "sequences", "crash_water")
    run(["--car=PMIN", "--place=7,8,0", "--input=1", "--crash-at=20", "--crash-kind=2", "--camera=2", "--drive-shots=20,24,30,40,60", f"--out={water}"])
    index()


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


def describe(stem):
    return stem.replace("_", " ")


def index():
    body = f"<h1>Modern Stunts review gallery</h1><p>Generated by tools/gallery.py. Shapes and cars: {gallery_size()}, camera relative to the asset's bounding sphere, same set for every asset. Tracks: full window size.</p>"
    legend = "<h2>Legend</h2><ul>" + "".join(f"<li><b>{html.escape(k.replace('_', ' '))}</b>: {html.escape(v)}</li>" for k, v in SHAPE_VIEWS.items())
    legend += "<li><b>straight / lock right / lock left</b>: wheels straight or at full steering lock; <b>brake</b>: brake lights on; <b>paintN</b>: paint job N.</li>"
    legend += "<li><b>top cNN rNN</b> (tracks): straight down over tile column NN, row NN (item file row), 70 units up, about 16 x 9 tiles; <b>oblique from X</b>: the whole map from that side, 100 units up.</li>"
    legend += "<li><b>start line chase</b>: chase camera at the start line, 260 back, 110 up. Sequences are numbered frames.</li></ul>"
    body += legend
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
