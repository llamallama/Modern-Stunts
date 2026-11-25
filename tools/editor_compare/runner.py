#!/usr/bin/env python3
"""The track editor's scenarios (scenarios.txt) in the original under DOSBox and in ours, each side
many at once on its own Xvfb displays, on the same schedule; compare.py then sets the pictures side by
side.

  runner.py calibrate                                   save the screen signatures (once, or after DOSBox changes)
  runner.py dosbox [--workers N] [--run NAME] [ID ...]  the scenarios (default: all) in the original
                                                        (--workers: default 8, at most LOAD_MAX below)
  runner.py godot  [--workers N] [--run NAME] [ID ...]  the same in ours (GODOT_BUILD, default build/linux/stunts)

Needs Xvfb, xdotool, xwd, ImageMagick, the DOSBox Staging Flatpak (io.github.dosbox-staging) and the game
folder (STUNTS_DIR, default ~/Downloads/stunts; never written: each scenario runs on a fresh copy).
Output: scratch/editor_compare/out/<run>/<side>/<id>/NN.png (a shot's burst: NN.png, NN_1.png ...) and
results.json (shots, files noted, errors, the pointer's place per shot); running some scenarios again
replaces just theirs. DOSBox's pictures are its own raw captures (Ctrl+F5, the exact 320x200 frame);
ours are the window's, 640x480, sampled back to 320x200.

scenarios.txt: "== ID title" starts a scenario; one step per line; "#" starts a comment.
  edit i|t ROW COL VALUE   change DEFAULT.TRK (items / terrain, file order) before the game starts
  prep SHELL               a shell command in the game folder's copy before the game starts ({tracks}:
                           the folder of gen_tracks.py's tracks)
  menu | editor            start the game and go to the main menu / into the track editor
  key NAME ...             press keys, each held KEY_HOLD (xdotool names: Return Escape Up space F1 shift+F1)
  type TEXT                type characters, one a frame
  click X Y | rclick X Y   the pointer there, then 0.15 s later the left / right button
  move X Y                 the pointer there
  down | up                hold / release the left button
  wait S                   let S seconds pass
  settle                   SHOT_WAIT seconds
  shot [N]                 SHOT_WAIT, then N shots SHOT_GAP apart, each a burst of BURST frames BURST_GAP
                           apart (a blinking cursor caught in both phases)
  file NAME                note the game folder's file NAME (size, first bytes)
  keep pointer             compare.py compares the mouse pointer too (otherwise it is blanked)
"""
import json, os, select, shutil, struct, subprocess, sys, threading, time
from contextlib import contextmanager
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
GAME = os.environ.get("STUNTS_DIR", os.path.expanduser("~/Downloads/stunts"))
SCRATCH = os.path.join(ROOT, "scratch", "editor_compare")
SIG_DIR = os.path.join(SCRATCH, "signatures")
TRACKS = os.path.join(SCRATCH, "tracks")
GODOT_BUILD = os.environ.get("GODOT_BUILD", os.path.join(ROOT, "build", "linux", "stunts"))

# tools/headroom.sh's limits in Python (HEADROOM, SETTLE, LOAD_MAX)
NPROC = len(os.sched_getaffinity(0))
LOAD_MAX = max(1, NPROC - int(os.environ.get("HEADROOM", max(2, NPROC // 4))))
SETTLE = float(os.environ.get("SETTLE", 3))
XVFB_TIMEOUT = 10  # seconds until Xvfb serves the display
DOSBOX_TIMEOUT = 30  # seconds until its window is up
_running, _last_start, _slots = 0, 0.0, threading.Lock()


def busy():
    with open("/proc/stat") as f:
        now = next(int(l.split()[1]) for l in f if l.startswith("procs_running")) - 1
    return max(int(os.getloadavg()[0]), now)


@contextmanager
def slot():
    global _running, _last_start
    while True:
        with _slots:
            if _running == 0 or (time.time() - _last_start >= SETTLE and busy() < LOAD_MAX):
                _running += 1
                _last_start = time.time()
                break
        time.sleep(1)
    try:
        yield
    finally:
        with _slots:
            _running -= 1

SCALE = 2            # DOSBox's window: 320x200 at 2x
STABLE_DIFF = 1500   # pixels two frames may differ by and count as still (a blinking cursor)
BURST = 4
BURST_GAP = 0.06     # the editor's cursor blinks every 0.16 s
SHOT_WAIT = 0.5
SHOT_GAP = 0.2
KEY_HOLD = 0.1       # input_script.gd's key and click hold
# the signatures: a crop of each screen (x, y, w, h)
SIGNATURES = {"main_menu": (55, 75, 50, 40), "track_menu": (0, 172, 320, 26), "editor": (215, 2, 105, 28)}
KEYS = {"Return": "Enter", "space": "Space", "a": "A"}  # xdotool names that differ from Godot's


def parse_scenarios():
    scenarios, cur = [], None
    for raw in open(os.path.join(HERE, "scenarios.txt")):
        line = raw.split("#", 1)[0].strip()
        if not line:
            continue
        if line.startswith("=="):
            ident, _, title = line[2:].strip().partition(" ")
            cur = {"id": ident, "title": title.strip(), "steps": []}
            scenarios.append(cur)
        elif cur is not None:
            cur["steps"].append(line)
    return scenarios


def fresh_game(work, steps):
    """A copy of the game folder with the scenario's edits and preps."""
    game = os.path.join(work, "stunts")
    shutil.rmtree(game, ignore_errors=True)
    shutil.copytree(GAME, game)
    for step in steps:
        op, _, rest = step.partition(" ")
        a = rest.split()
        if op == "edit":
            p = os.path.join(game, "DEFAULT.TRK")
            d = bytearray(open(p, "rb").read())
            d[(0 if a[0] == "i" else 0x385) + int(a[1]) * 30 + int(a[2])] = int(a[3], 0)
            open(p, "wb").write(d)
        elif op == "prep":
            subprocess.run(rest.replace("{tracks}", TRACKS), shell=True, cwd=game)
    return game


def note_files(res, game, steps):
    for step in steps:
        op, _, rest = step.partition(" ")
        if op == "file":
            name = rest.split()[0]
            p = os.path.join(game, name)
            res["files"][name] = {"size": os.path.getsize(p), "head": open(p, "rb").read(16).hex()} if os.path.exists(p) else None


def xvfb(num, size):
    # Xvfb writes to -displayfd only once it serves the display, so a stale
    # server holding :num ends the pipe unwritten and fails the start.
    r, w = os.pipe()
    p = subprocess.Popen(["Xvfb", f":{num}", "-screen", "0", f"{size}x24", "-nolisten", "tcp",
                          "-displayfd", str(w)], pass_fds=[w],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    os.close(w)
    ready = select.select([r], [], [], XVFB_TIMEOUT)[0] and os.read(r, 16)
    os.close(r)
    if not ready:
        p.kill()
        raise SystemExit(f"Xvfb :{num} did not start (a stale server holds the display?)")
    return p


# --------------------------------------------------------------------- DOSBox

class DosBox:
    """One DOSBox on its own Xvfb display."""

    def __init__(self, num, work):
        self.num, self.work = num, work
        self.env = dict(os.environ, DISPLAY=f":{num}")
        self.display = xvfb(num, "640x400")
        self.proc = self.win = None
        self.pending = []
        self.conf = os.path.join(work, "dosbox.conf")

    def x(self, *args):
        return subprocess.run(["xdotool", *map(str, args)], env=self.env, capture_output=True, text=True).stdout

    def start(self):
        cap = os.path.join(self.work, "capture")
        shutil.rmtree(cap, ignore_errors=True)
        os.makedirs(cap)
        with open(self.conf, "w") as f:
            f.write(open(os.path.join(HERE, "dosbox.conf")).read())
            f.write(f"\n[capture]\ncapture_dir = {cap}\ndefault_image_capture_formats = raw\n")
            f.write(f"\n[autoexec]\nmount c {self.work}\nc:\ncd stunts\nSTUNTS_K.EXE\n")
        self.proc = subprocess.Popen(
            ["flatpak", "run", "--socket=x11", "--nosocket=wayland", "--env=SDL_VIDEODRIVER=x11",
             "io.github.dosbox-staging", "-conf", self.conf],
            env=self.env, stdout=open(os.path.join(self.work, "dosbox.log"), "w"), stderr=subprocess.STDOUT)
        deadline = time.time() + DOSBOX_TIMEOUT
        while not self.win and time.time() < deadline:
            self.refresh_win()
            time.sleep(0.1)
        if not self.win:
            self.stop()
            raise RuntimeError(f"no DOSBox window after {DOSBOX_TIMEOUT} s (see {self.work}/dosbox.log)")
        time.sleep(0.3)
        self.x("windowfocus", self.win)
        self.pending = []

    def stop(self):
        if self.proc:
            subprocess.run(["pkill", "-f", f"dosbox -conf {self.conf}"])
            try:
                self.proc.wait(5)
            except subprocess.TimeoutExpired:
                self.proc.kill()
        self.proc = self.win = None

    def close(self):
        self.stop()
        self.display.terminate()

    def refresh_win(self):
        """The DOSBox window: the visible one with the largest picture (SDL can make helpers)."""
        best, area = None, 0
        for w in self.x("search", "--onlyvisible", "--class", "dosbox").split():
            g = self.x("getwindowgeometry", w)
            try:
                wh = g.split("Geometry:")[1].split()[0].split("x")
                a = int(wh[0]) * int(wh[1])
            except (IndexError, ValueError):
                continue
            if a > area:
                best, area = w, a
        self.win = best

    def frame(self):
        """The window's picture sampled to 320x200, rows of 4-byte pixels (xwd; for waiting only)."""
        data = b""
        for _ in range(2):  # SDL makes a new window when the game changes the video mode
            data = subprocess.run(["xwd", "-id", str(self.win), "-silent"], env=self.env, capture_output=True).stdout
            if len(data) >= 100:
                break
            self.refresh_win()
        if len(data) < 100:
            return None
        hsize, = struct.unpack(">I", data[0:4])
        width, height = struct.unpack(">II", data[16:24])
        bpl, = struct.unpack(">I", data[48:52])
        ncolors, = struct.unpack(">I", data[76:80])
        off = hsize + ncolors * 12
        rows = []
        for y in range(0, min(height, 200 * SCALE), SCALE):
            row = data[off + y * bpl: off + y * bpl + width * 4]
            rows.append(b"".join(row[x * 4:x * 4 + 4] for x in range(0, min(width, 320 * SCALE), SCALE)))
        return rows if len(rows) == 200 else None

    def matches(self, name):
        sig = json.load(open(os.path.join(SIG_DIR, name + ".json")))
        x0, y0, w, h = sig["crop"]
        f = self.frame()
        if f is None:
            return False
        bad = 0
        for j in range(h):
            row = f[y0 + j][x0 * 4:(x0 + w) * 4]
            want = bytes.fromhex(sig["rows"][j])
            bad += sum(1 for i in range(0, len(row), 4) if row[i:i + 4] != want[i:i + 4])
        return bad < w * h // 20

    def wait_for(self, name, poke=None, timeout=20):
        end, n = time.time() + timeout, 0
        while time.time() < end:
            if self.matches(name):
                return True
            n += 1
            if n % 5 == 0:
                self.refresh_win()
                self.x("windowfocus", self.win)
            if poke:
                self.x("key", poke)
            time.sleep(0.3)
        return False

    def settle(self, max_wait=5.0):
        time.sleep(0.3)
        end, prev, still = time.time() + max_wait, self.frame(), 0
        while time.time() < end:
            time.sleep(0.08)
            cur = self.frame()
            same = prev is not None and cur is not None and sum(
                1 for ra, rb in zip(prev, cur) if ra != rb for i in range(0, len(ra), 4) if ra[i:i + 4] != rb[i:i + 4]) < STABLE_DIFF
            still = still + 1 if same else 0
            if still >= 2:
                return
            prev = cur

    def to_menu(self, where):
        self.start()
        if not self.wait_for("main_menu", poke="a", timeout=30):  # "a" skips the intro; the menu ignores it
            raise RuntimeError("no main menu")
        if where == "editor":
            self.x("key", "Right"); time.sleep(0.2); self.x("key", "Return")
            if not self.wait_for("track_menu"):
                raise RuntimeError("no track menu")
            self.settle()
            self.x("key", "Right"); time.sleep(0.2); self.x("key", "Return")
            if not self.wait_for("editor"):
                raise RuntimeError("no editor")
            self.settle()

    def trigger(self, dest):
        """Ctrl+F5 now; collect() moves the files to their names, in order."""
        self.x("key", "ctrl+F5")
        self.pending.append(dest)

    def collect(self):
        cap = os.path.join(self.work, "capture")
        end = time.time() + 10
        while time.time() < end and len([f for f in os.listdir(cap) if f.endswith(".png")]) < len(self.pending):
            time.sleep(0.05)
        time.sleep(0.1)
        done = sorted(f for f in os.listdir(cap) if f.endswith(".png"))
        moved = []
        for f, dest in zip(done, self.pending):
            shutil.move(os.path.join(cap, f), dest)
            moved.append(dest)
        self.pending = []
        return moved


def run_dosbox(box, sc, outdir):
    t0 = time.time()
    res = {"id": sc["id"], "title": sc["title"], "shots": [], "files": {}, "errors": [], "mouse": {}}
    sdir = os.path.join(outdir, sc["id"])
    shutil.rmtree(sdir, ignore_errors=True)
    os.makedirs(sdir)
    try:
        game = fresh_game(box.work, sc["steps"])
    except Exception as e:
        res["errors"].append(f"setup: {e!r}")
        res["seconds"] = round(time.time() - t0, 1)
        return res
    clock, mouse = [0.0], [None]

    def at(dt):  # a fixed schedule, as Godot's frame time
        clock[0] += dt
        delay = clock[0] - time.time()
        if delay > 0:
            time.sleep(delay)
        else:
            clock[0] = time.time()

    def wait(dt):
        clock[0] = time.time()
        at(dt)

    def shot(n):
        wait(SHOT_WAIT)
        for _ in range(n):
            base = f"{len(res['shots']):02d}"
            box.trigger(os.path.join(sdir, base + ".png"))
            res["shots"].append(base + ".png")
            res["mouse"][base] = mouse[0]
            for j in range(1, BURST):
                at(BURST_GAP)
                box.trigger(os.path.join(sdir, f"{base}_{j}.png"))
            at(SHOT_GAP)

    try:
        for step in sc["steps"]:
            op, _, rest = step.partition(" ")
            a = rest.split()
            if op in ("menu", "editor"):
                box.to_menu(op)
            elif op == "key":
                for k in a:
                    box.x("keydown", k); wait(KEY_HOLD); box.x("keyup", k)
            elif op == "type":
                for ch in rest:
                    box.x("type", ch); wait(1 / 60)
            elif op in ("click", "rclick", "move"):
                mouse[0] = [int(a[0]), int(a[1])]
                box.x("mousemove", int(a[0]) * SCALE + 1, int(a[1]) * SCALE + 1); wait(0.15)
                if op != "move":
                    b = "1" if op == "click" else "3"
                    box.x("mousedown", b); wait(KEY_HOLD); box.x("mouseup", b); wait(0.1)
            elif op in ("down", "up"):
                box.x("mousedown" if op == "down" else "mouseup", "1"); wait(0.12)
            elif op == "wait":
                wait(float(a[0]))
            elif op == "settle":
                wait(SHOT_WAIT)
            elif op == "shot":
                shot(int(a[0]) if a else 1)
            elif op not in ("edit", "prep", "file", "keep"):
                res["errors"].append(f"unknown step: {step}")
    except Exception as e:
        res["errors"].append(str(e))
    if box.win:
        got = set(box.collect())
        for name in res["shots"]:
            if os.path.join(sdir, name) not in got:
                res["errors"].append(f"no {name}")
    box.stop()
    note_files(res, game, sc["steps"])
    res["seconds"] = round(time.time() - t0, 1)
    return res


def dosbox_worker(num, scenarios, outdir):
    work = os.path.join(SCRATCH, "work", f"d{num}")
    os.makedirs(work, exist_ok=True)
    box = DosBox(num, work)
    results = []
    try:
        for sc in scenarios:
            with slot():
                results.append(report(num, run_dosbox(box, sc, outdir)))
    finally:
        box.close()
    return results


def calibrate():
    """The signatures: start DOSBox, skip the intro, and save a crop of the main menu, the track menu
    and the editor (fixed waits: the signatures do not exist yet)."""
    os.makedirs(SIG_DIR, exist_ok=True)
    work = os.path.join(SCRATCH, "work", "cal")
    os.makedirs(work, exist_ok=True)
    fresh_game(work, [])
    box = DosBox(140, work)

    def save(name):
        x0, y0, w, h = SIGNATURES[name]
        f = None
        for _ in range(20):  # the window can still be at the text mode's size
            f = box.frame()
            if f:
                break
            time.sleep(0.5)
        json.dump({"crop": [x0, y0, w, h], "rows": [f[y0 + j][x0 * 4:(x0 + w) * 4].hex() for j in range(h)]},
                  open(os.path.join(SIG_DIR, name + ".json"), "w"))
        print("saved", name)

    try:
        box.start()
        for _ in range(10):
            box.x("key", "a"); time.sleep(0.5)
        time.sleep(1)
        save("main_menu")
        box.x("key", "Right"); time.sleep(0.2); box.x("key", "Return"); time.sleep(4)
        save("track_menu")
        box.x("key", "Right"); time.sleep(0.2); box.x("key", "Return"); time.sleep(4)
        save("editor")
    finally:
        box.close()
        shutil.rmtree(work, ignore_errors=True)


# --------------------------------------------------------------------- Godot

def godot_lines(sc, sdir):
    """The scenario as input_script.gd commands (frame time, --fixed-fps 60), its shots and the
    pointer's place at each."""
    lines, shots, mouse_at, mouse = [], [], {}, [None]
    ms = lambda s: f"wait {int(round(s * 1000))}"

    for step in sc["steps"]:
        op, _, rest = step.partition(" ")
        a = rest.split()
        if op in ("click", "rclick", "move"):
            mouse[0] = [int(a[0]), int(a[1])]
        if op in ("menu", "editor"):
            lines += ["wait 2000", "key A", "wait 1500", "key A", "wait 1500"]
            if op == "editor":
                lines += ["key Right", "key Enter", "wait 2500", "key Right", "key Enter", "wait 2500"]
        elif op == "key":
            for k in a:
                if "+" in k:
                    mod, key = k.split("+")
                    lines += [f"down {mod.capitalize()}", f"key {KEYS.get(key, key)}", f"up {mod.capitalize()}"]
                else:
                    lines.append(f"key {KEYS.get(k, k)}")
        elif op == "type":
            lines.append(f"type {rest}")
        elif op in ("click", "rclick"):
            lines += [f"mouse {a[0]} {a[1]}", ms(0.15), f"click {'left' if op == 'click' else 'right'} {a[0]} {a[1]}", ms(0.1)]
        elif op == "move":
            lines += [f"mouse {a[0]} {a[1]}", ms(0.15)]
        elif op in ("down", "up"):
            lines += [f"mouse_{op} left", ms(0.12)]
        elif op == "wait":
            lines.append(ms(float(a[0])))
        elif op == "settle":
            lines.append(ms(SHOT_WAIT))
        elif op == "shot":
            lines.append(ms(SHOT_WAIT))
            for _ in range(int(a[0]) if a else 1):
                base = f"{len(shots):02d}"
                shots.append(base + ".png")
                mouse_at[base] = mouse[0]
                lines.append(f"shot {os.path.join(sdir, 'raw_' + base + '.png')}")
                for j in range(1, BURST):
                    lines += [ms(BURST_GAP), f"shot {os.path.join(sdir, f'raw_{base}_{j}.png')}"]
                lines.append(ms(SHOT_GAP))
    lines.append("quit")
    return lines, shots, mouse_at


def run_godot(num, sc, outdir):
    t0 = time.time()
    res = {"id": sc["id"], "title": sc["title"], "shots": [], "files": {}, "errors": []}
    sdir = os.path.join(outdir, sc["id"])
    shutil.rmtree(sdir, ignore_errors=True)
    os.makedirs(sdir)
    work = os.path.join(SCRATCH, "work", f"g{num}")
    os.makedirs(work, exist_ok=True)
    try:
        game = fresh_game(work, sc["steps"])
    except Exception as e:
        res["errors"].append(f"setup: {e!r}")
        res["seconds"] = round(time.time() - t0, 1)
        return res
    lines, shots, res["mouse"] = godot_lines(sc, sdir)
    cmds = os.path.join(work, "cmds.txt")
    for f in (cmds + ".ack", cmds + ".log"):
        if os.path.exists(f):
            os.remove(f)
    open(cmds, "w").write("\n".join(lines) + "\n")
    env = dict(os.environ, DISPLAY=f":{num}")
    try:
        p = subprocess.run([GODOT_BUILD, "--audio-driver", "Dummy", "--rendering-driver", "opengl3", "--fixed-fps", "60", "--disable-vsync", "--",
                            f"--data-dir={game}", "--window=640x480", f"--input-script={cmds}"],
                           env=env, capture_output=True, text=True, timeout=300)
        log = p.stdout + p.stderr
        open(os.path.join(sdir, "game.log"), "w").write(log)
        res["errors"] += [l.strip() for l in log.splitlines() if "SCRIPT ERROR" in l]
    except subprocess.TimeoutExpired:
        res["errors"].append("timeout")
    # 640x480 window: 2 x 2.4 pixels per 320x200 pixel; -sample takes centres
    for f in sorted(os.listdir(sdir)):
        if f.startswith("raw_"):
            subprocess.run(["convert", os.path.join(sdir, f), "-sample", "320x200!", os.path.join(sdir, f[4:])])
            os.remove(os.path.join(sdir, f))
    for name in shots:
        if os.path.exists(os.path.join(sdir, name)):
            res["shots"].append(name)
        else:
            res["errors"].append(f"no {name}")
    note_files(res, game, sc["steps"])
    res["seconds"] = round(time.time() - t0, 1)
    return res


def godot_worker(num, scenarios, outdir):
    display = xvfb(num, "640x480")
    results = []
    try:
        for sc in scenarios:
            with slot():
                results.append(report(num, run_godot(num, sc, outdir)))
    finally:
        display.terminate()
    return results


# --------------------------------------------------------------------- main

def report(num, r):
    print(f"[:{num}] {r['id']} {r['seconds']}s {len(r['shots'])} shots" + (f" ERRORS {r['errors'][:3]}" if r["errors"] else ""), flush=True)
    return r


def main():
    args = sys.argv[1:]
    if not args or args[0] not in ("dosbox", "godot", "calibrate"):
        print(__doc__)
        sys.exit(1)
    subprocess.run([sys.executable, "-I", os.path.join(HERE, "gen_tracks.py"), TRACKS], check=True)
    if args[0] == "calibrate":
        calibrate()
        return
    side = args[0]
    if side == "dosbox" and not os.path.exists(os.path.join(SIG_DIR, "editor.json")):
        sys.exit("no signatures: run `runner.py calibrate` first")
    if side == "godot" and not os.path.exists(GODOT_BUILD):
        sys.exit(f"no build at {GODOT_BUILD} (GODOT_BUILD)")
    workers, run, ids, i = min(8, LOAD_MAX), "latest", [], 1
    while i < len(args):
        if args[i] == "--workers":
            workers = int(args[i + 1]); i += 2
        elif args[i] == "--run":
            run = args[i + 1]; i += 2
        else:
            ids.append(args[i]); i += 1
    scenarios = [s for s in parse_scenarios() if not ids or s["id"] in ids]
    outdir = os.path.join(SCRATCH, "out", run, side)
    os.makedirs(outdir, exist_ok=True)
    workers = max(1, min(workers, len(scenarios), LOAD_MAX))
    os.environ["LP_NUM_THREADS"] = str(max(1, LOAD_MAX // workers))  # each game window's rendering threads
    t0 = time.time()
    shares = [scenarios[k::workers] for k in range(workers)]
    fn, base = (dosbox_worker, 91) if side == "dosbox" else (godot_worker, 121)
    with ThreadPoolExecutor(workers) as ex:
        futs = [ex.submit(fn, base + k, shares[k], outdir) for k in range(workers)]
        new = [r for f in futs for r in f.result()]
    shutil.rmtree(os.path.join(SCRATCH, "work"), ignore_errors=True)
    # this run's scenarios replace their earlier results; the rest are kept
    path = os.path.join(outdir, "results.json")
    old = json.load(open(path)) if os.path.exists(path) else []
    done = {r["id"] for r in new}
    results = [r for r in old if r["id"] not in done] + new
    results.sort(key=lambda r: int(r["id"]) if r["id"].isdigit() else 1 << 30)
    json.dump(results, open(path, "w"), indent=1)
    print(f"{len(new)} scenarios in {time.time() - t0:.0f}s with {workers} workers; "
          f"{sum(1 for r in new if r['errors'])} with errors")


if __name__ == "__main__":
    main()
