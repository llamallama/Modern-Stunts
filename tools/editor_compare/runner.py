#!/usr/bin/env python3
"""The track editor's scenarios (scenarios.txt) in the original under DOSBox and in ours, each side
many at once on its own Xvfb displays; compare.py then sets the pictures side by side.

  runner.py calibrate                                   save the screen signatures (once, or after DOSBox changes)
  runner.py dosbox [--workers N] [--run NAME] [ID ...]  the scenarios (default: all) in the original
                                                        (--workers: default 8, at most LOAD_MAX below)
  runner.py godot  [--workers N] [--run NAME] [ID ...]  the same in ours (GODOT_BUILD, default build/linux/modern-stunts)

Needs Xvfb, xdotool, xwd, ImageMagick, the DOSBox Staging Flatpak (io.github.dosbox-staging) and the game
folder (STUNTS_DIR, default ~/Downloads/stunts; never written: each scenario runs on a fresh copy).
Output: scratch/editor_compare/out/<run>/<side>/<id>/NN.png (a shot's burst: NN.png, NN_1.png ...) and
results.json (shots, files noted, errors, the pointer's place per shot); running some scenarios again
replaces just theirs. DOSBox's pictures are its own raw captures (Ctrl+F5, the exact 320x200 frame);
ours are the game's own raw 320x200 frame (the input script's menu_shot). Ours gets its input script one
step at a time, so the runner can look at its pictures between steps.

Every wait is for an event and fails at its timeout. The picture is still when for STILL_SPAN it shows
at most two pictures (a blinking cursor or button frame).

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
  screen NAME              until screen NAME waits for input: main_menu, track_menu or editor
  settle                   until the picture is still
  changed                  until a picture shows that the last settle did not see
  shot [N]                 settle, then N shots SHOT_GAP apart, each a burst of BURST frames BURST_GAP
                           apart (a blinking cursor caught in both phases)
  file NAME                note the game folder's file NAME (size, first bytes)
  keep pointer             compare.py compares the mouse pointer too (otherwise it is blanked)
"""
import json, os, select, shlex, shutil, struct, subprocess, sys, threading, time
from contextlib import contextmanager
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
GAME = os.environ.get("STUNTS_DIR", os.path.expanduser("~/Downloads/stunts"))
SCRATCH = os.path.join(ROOT, "scratch", "editor_compare")
SIG_DIR = os.path.join(SCRATCH, "signatures")
TRACKS = os.path.join(SCRATCH, "tracks")
GODOT_BUILD = os.environ.get("GODOT_BUILD", os.path.join(ROOT, "build", "linux", "modern-stunts"))

# LOAD_MAX comes from tools/headroom.sh, the one rule for every tool
LOAD_MAX = int(subprocess.run(["bash", os.path.join(ROOT, "tools", "headroom.sh")], capture_output=True,
                              text=True, check=True, timeout=10).stdout.split()[0])
X_TIMEOUT = 10        # seconds for one xdotool, xwd or pkill call
PREP_TIMEOUT = 60     # seconds for a prep step's shell command
GEN_TIMEOUT = 60      # seconds for gen_tracks.py
XVFB_TIMEOUT = 10     # seconds until Xvfb serves the display
DOSBOX_TIMEOUT = 30   # seconds until its window is up
FOCUS_TIMEOUT = 10    # seconds until the DOSBox window has the keyboard
SCREEN_TIMEOUT = 30   # seconds until a screen's signature shows (DOSBox)
CAPTURE_TIMEOUT = 10  # seconds until DOSBox has written every capture
STILL_TIMEOUT = 60    # seconds until the picture is still (a long path walk)
CHANGE_TIMEOUT = 60   # seconds until a new picture (the pointer hides after 5)
# seconds until ours has run the commands sent; its own screen waits fail
# at 60 (input_script.gd TIMEOUT_MS)
SYNC_TIMEOUT = 90
QUIT_TIMEOUT = 30     # seconds until ours ends after quit
START_TIMEOUT = PREP_TIMEOUT + SYNC_TIMEOUT + 30  # the job before runs
POLL = 0.02           # seconds between looks at a file or window state
_running, _slots, _starting = 0, threading.Lock(), threading.Lock()


def busy():
    with open("/proc/stat") as f:
        now = next(int(l.split()[1]) for l in f if l.startswith("procs_running")) - 1
    return max(int(os.getloadavg()[0]), now)


@contextmanager
def slot():
    """A job's turn, once the job started before it runs and the system is less busy than LOAD_MAX
    (or none of ours runs). The job calls the started() it is given once its game runs."""
    global _running
    if not _starting.acquire(timeout=START_TIMEOUT):
        raise RuntimeError(f"the job before did not start within {START_TIMEOUT} s")
    held = [True]

    def started():
        if held[0]:
            held[0] = False
            _starting.release()

    try:
        while True:  # ends at the latest when our running jobs end
            with _slots:
                if _running == 0 or busy() < LOAD_MAX:
                    _running += 1
                    break
            time.sleep(1)
        try:
            yield started
        finally:
            with _slots:
                _running -= 1
    finally:
        started()

SCALE = 2            # DOSBox's window: 320x200 at 2x
ROW = 320 * 4        # a 320x200 picture's row, 4-byte pixels
# Waiting for a screen: it is found when under 1 pixel in SIGNATURE_BAD_ONE_IN
# of its crop differs. compare.py, which judges pictures, is exact.
SIGNATURE_BAD_ONE_IN = 20
BURST = 4
BURST_GAP = 0.06     # the editor's cursor blinks every 0.16 s
SHOT_GAP = 0.2
KEY_HOLD = 0.1       # input_script.gd's key and click hold
# longer than the slowest blink's cycle (a button frame's, 0.6 s), so a
# settle sees both of its pictures
STILL_SPAN = 0.7
STILL_GAP = 0.05     # between two looks at the picture, under a blink's phase
# the signatures: a crop of each screen (x, y, w, h)
SIGNATURES = {"main_menu": (55, 75, 50, 40), "track_menu": (0, 172, 320, 26), "editor": (215, 2, 105, 28)}
SCREENS = {"main_menu": "main_menu", "track_menu": "track", "editor": "track_editor"}  # ours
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
            subprocess.run(rest.replace("{tracks}", shlex.quote(TRACKS)), shell=True, cwd=game, check=True,
                           timeout=PREP_TIMEOUT)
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


def ms(s):
    return f"wait {int(round(s * 1000))}"


def png_complete(path):
    """The file ends with a PNG's last chunk (IEND)."""
    with open(path, "rb") as f:
        f.seek(0, os.SEEK_END)
        if f.tell() < 12:
            return False
        f.seek(-12, os.SEEK_END)
        return f.read() == b"\x00\x00\x00\x00IEND\xaeB`\x82"


# --------------------------------------------------------------------- DOSBox

class DosBox:
    """One DOSBox on its own Xvfb display."""

    def __init__(self, num, work):
        self.num, self.work = num, work
        self.env = dict(os.environ, DISPLAY=f":{num}")
        self.display = xvfb(num, "640x400")
        self.proc = self.win = None
        self.pending = []
        self.still = self.last_look = None
        self.conf = os.path.join(work, "dosbox.conf")

    def x(self, *args):
        return subprocess.run(["xdotool", *map(str, args)], env=self.env, capture_output=True, text=True,
                              timeout=X_TIMEOUT).stdout

    def start(self, on_running=None):
        cap = os.path.join(self.work, "capture")
        shutil.rmtree(cap, ignore_errors=True)
        os.makedirs(cap)
        with open(self.conf, "w") as f:
            f.write(open(os.path.join(HERE, "dosbox.conf")).read())
            f.write(f"\n[capture]\ncapture_dir = {cap}\ndefault_image_capture_formats = raw\n")
            f.write(f"\n[autoexec]\nmount c \"{self.work}\"\nc:\ncd stunts\nSTUNTS_K.EXE\n")
        self.proc = subprocess.Popen(
            ["flatpak", "run", "--socket=x11", "--nosocket=wayland", "--env=SDL_VIDEODRIVER=x11",
             "io.github.dosbox-staging", "-conf", self.conf],
            env=self.env, stdout=open(os.path.join(self.work, "dosbox.log"), "w"), stderr=subprocess.STDOUT)
        deadline = time.time() + DOSBOX_TIMEOUT
        while not self.win and time.time() < deadline:
            self.refresh_win()
            time.sleep(POLL)
        if not self.win:
            self.stop()
            raise RuntimeError(f"no DOSBox window after {DOSBOX_TIMEOUT} s (see {self.work}/dosbox.log)")
        self.focus()
        self.pending = []
        self.still = None
        if on_running:
            on_running()

    def focus(self):
        """Until the window has the keyboard (SDL can replace its first window)."""
        end = time.time() + FOCUS_TIMEOUT
        while True:
            self.refresh_win()
            if self.win and self.x("getwindowfocus").strip() == self.win:
                return
            if time.time() >= end:
                raise RuntimeError(f"the DOSBox window did not take the keyboard within {FOCUS_TIMEOUT} s")
            if self.win:
                self.x("windowfocus", self.win)
            time.sleep(POLL)

    def stop(self):
        if self.proc:
            subprocess.run(["pkill", "-f", f"dosbox -conf {self.conf}"], timeout=X_TIMEOUT)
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
        """The window's picture sampled to 320x200, rows of 4-byte pixels in one bytes (xwd; for
        waiting only), or None while the window is not at the game's size."""
        data = b""
        for _ in range(2):  # SDL makes a new window when the game changes the video mode
            data = subprocess.run(["xwd", "-id", str(self.win), "-silent"], env=self.env, capture_output=True,
                                  timeout=X_TIMEOUT).stdout
            if len(data) >= 100:
                break
            self.refresh_win()
        if len(data) < 100:
            return None
        hsize, = struct.unpack(">I", data[0:4])
        width, height = struct.unpack(">II", data[16:24])
        bpl, = struct.unpack(">I", data[48:52])
        ncolors, = struct.unpack(">I", data[76:80])
        if width < 320 * SCALE or height < 200 * SCALE:
            return None
        off = hsize + ncolors * 12
        rows = []
        for y in range(0, 200 * SCALE, SCALE):
            row = data[off + y * bpl: off + y * bpl + width * 4]
            rows.append(b"".join(row[x * 4:x * 4 + 4] for x in range(0, 320 * SCALE, SCALE)))
        return b"".join(rows)

    def matches(self, name):
        sig = json.load(open(os.path.join(SIG_DIR, name + ".json")))
        x0, y0, w, h = sig["crop"]
        f = self.frame()
        if f is None:
            return False
        bad = 0
        for j in range(h):
            row = f[(y0 + j) * ROW + x0 * 4:(y0 + j) * ROW + (x0 + w) * 4]
            want = bytes.fromhex(sig["rows"][j])
            bad += sum(1 for i in range(0, len(row), 4) if row[i:i + 4] != want[i:i + 4])
        return bad < w * h // SIGNATURE_BAD_ONE_IN

    def wait_for(self, name, poke=None, timeout=SCREEN_TIMEOUT):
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
            time.sleep(0.3)  # between pokes: each "a" skips one intro picture
        return False

    def settle(self):
        """Until the picture is still; returns its pictures, kept for changed()."""
        end, looks = time.time() + STILL_TIMEOUT, []
        while time.time() < end:
            f = self.frame()
            now = time.time()
            if f is None:
                looks = []
            else:
                self.last_look = f
                looks = [(t, g) for t, g in looks if t >= now - STILL_SPAN] + [(now, f)]
                seen = {g for _, g in looks}
                if now - looks[0][0] >= STILL_SPAN - STILL_GAP and len(seen) <= 2:
                    self.still = seen
                    return seen
            time.sleep(max(0.0, STILL_GAP - (time.time() - now)))
        raise RuntimeError(f"the picture did not hold still within {STILL_TIMEOUT} s")

    def changed(self):
        """Until a picture shows that the last settle did not see."""
        if self.still is None:
            raise RuntimeError("changed before any settle")
        end = time.time() + CHANGE_TIMEOUT
        while time.time() < end:
            f = self.frame()
            if f is not None and f not in self.still:
                return
            time.sleep(STILL_GAP)
        raise RuntimeError(f"the picture did not change within {CHANGE_TIMEOUT} s")

    def steady(self, poke=None):
        """Settles until two settles in a row see the same pictures, pressing poke before each (a
        screen that ignores it); returns the last picture."""
        end, last = time.time() + STILL_TIMEOUT, None
        while time.time() < end:
            if poke:
                self.x("key", poke)
            seen = self.settle()
            if seen == last:
                return self.last_look
            last = seen
        raise RuntimeError(f"no steady screen within {STILL_TIMEOUT} s")

    def next_button(self):
        """Right, once the picture is still, until the picked button's frame has moved."""
        self.settle()
        self.x("key", "Right")
        self.changed()

    def to_menu(self, where, on_running):
        self.start(on_running)
        if not self.wait_for("main_menu", poke="a"):  # "a" skips the intro; the menu ignores it
            raise RuntimeError("no main menu")
        if where == "editor":
            for name in ("track_menu", "editor"):
                self.next_button()
                self.x("key", "Return")
                if not self.wait_for(name):
                    raise RuntimeError(f"no {name}")
            self.settle()

    def trigger(self, dest):
        """Ctrl+F5 now; collect() moves the files to their names, in order."""
        self.x("key", "ctrl+F5")
        self.pending.append(dest)

    def collect(self):
        """Until DOSBox has written every capture; then moves them to their names, in order."""
        cap = os.path.join(self.work, "capture")
        end = time.time() + CAPTURE_TIMEOUT
        while True:
            done = sorted(f for f in os.listdir(cap) if f.endswith(".png"))
            if len(done) >= len(self.pending) and all(png_complete(os.path.join(cap, f)) for f in done):
                break
            if time.time() >= end:
                raise RuntimeError(f"DOSBox wrote {len(done)} of {len(self.pending)} captures in {CAPTURE_TIMEOUT} s")
            time.sleep(POLL)
        moved = []
        for f, dest in zip(done, self.pending):
            shutil.move(os.path.join(cap, f), dest)
            moved.append(dest)
        self.pending = []
        return moved


def run_dosbox(box, sc, outdir, started):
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
        box.settle()
        clock[0] = time.time()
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
                box.to_menu(op, started)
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
            elif op == "screen" and a and a[0] in SIGNATURES:
                if not box.wait_for(a[0]):
                    raise RuntimeError(f"no {a[0]}")
            elif op == "settle":
                box.settle()
            elif op == "changed":
                box.changed()
            elif op == "shot":
                shot(int(a[0]) if a else 1)
            elif op not in ("edit", "prep", "file", "keep"):
                raise RuntimeError(f"unknown step: {step}")
    except Exception as e:
        res["errors"].append(str(e))
    if box.win:
        try:
            got = set(box.collect())
        except Exception as e:
            res["errors"].append(str(e))
            got = set()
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
            with slot() as started:
                results.append(report(num, run_dosbox(box, sc, outdir, started)))
    finally:
        box.close()
    return results


def calibrate():
    """The signatures: start DOSBox, press "a" until the screen ignores it (the intro skipped, the
    main menu up), then go into the track menu and the editor; each crop is saved once steady."""
    os.makedirs(SIG_DIR, exist_ok=True)
    work = os.path.join(SCRATCH, "work", "cal")
    os.makedirs(work, exist_ok=True)
    fresh_game(work, [])
    box = DosBox(140, work)

    def save(name, f):
        x0, y0, w, h = SIGNATURES[name]
        rows = [f[(y0 + j) * ROW + x0 * 4:(y0 + j) * ROW + (x0 + w) * 4].hex() for j in range(h)]
        json.dump({"crop": [x0, y0, w, h], "rows": rows}, open(os.path.join(SIG_DIR, name + ".json"), "w"))
        print("saved", name)

    try:
        box.start()
        save("main_menu", box.steady(poke="a"))
        for name in ("track_menu", "editor"):
            box.next_button()
            box.settle()
            box.x("key", "Return")
            box.changed()
            save(name, box.steady())
    except RuntimeError as e:
        sys.exit(f"calibrate: {e}")
    finally:
        box.close()
        shutil.rmtree(work, ignore_errors=True)


# --------------------------------------------------------------------- Godot

class Game:
    """Ours on display :num, given its input script one step at a time. At --max-fps 60 the game's
    clock keeps to real time while the runner looks at its pictures, as DOSBox's does."""

    def __init__(self, num, work, game, sdir):
        self.sent, self.still = 0, None
        self.cmds = os.path.join(work, "cmds.txt")
        for f in (self.cmds + ".ack", self.cmds + ".log"):
            if os.path.exists(f):
                os.remove(f)
        open(self.cmds, "w").close()
        self.looks = os.path.join(work, "looks")
        os.makedirs(self.looks, exist_ok=True)
        self.log = os.path.join(sdir, "game.log")
        self.proc = subprocess.Popen(
            [GODOT_BUILD, "--display-driver", "x11", "--audio-driver", "Dummy", "--rendering-driver", "opengl3", "--fixed-fps", "60",
             "--max-fps", "60", "--disable-vsync", "--",
             f"--data-dir={game}", "--window=640x480", f"--input-script={self.cmds}"],
            env=dict(os.environ, DISPLAY=f":{num}"), stdout=open(self.log, "w"), stderr=subprocess.STDOUT)

    def send(self, *lines):
        with open(self.cmds, "a") as f:
            f.write("".join(line + "\n" for line in lines))
        self.sent += len(lines)

    def acked(self):
        try:
            return int(open(self.cmds + ".ack").read())
        except (OSError, ValueError):  # not written yet, or being written
            return 0

    def sync(self):
        """Until the game has run every command sent."""
        end = time.time() + SYNC_TIMEOUT
        while self.acked() < self.sent:
            if self.proc.poll() is not None:
                raise RuntimeError(f"ours quit with {self.proc.returncode} after {self.acked()} of {self.sent} commands")
            if time.time() >= end:
                raise RuntimeError(f"ours ran {self.acked()} of {self.sent} commands in {SYNC_TIMEOUT} s")
            time.sleep(POLL)

    def look(self, n):
        """n pictures STILL_GAP apart (menu_shot), each as its PNG's bytes."""
        paths = [os.path.join(self.looks, f"{i:02d}.png") for i in range(n)]
        lines = []
        for p in paths:
            if os.path.exists(p):
                os.remove(p)
            lines += [f"menu_shot {p}", ms(STILL_GAP)]
        self.send(*lines)
        self.sync()
        return [open(p, "rb").read() for p in paths]

    def settle(self):
        """Until the picture is still; keeps its pictures for changed()."""
        end = time.time() + STILL_TIMEOUT
        while time.time() < end:
            seen = set(self.look(int(STILL_SPAN / STILL_GAP) + 1))
            if len(seen) <= 2:
                self.still = seen
                return
        raise RuntimeError(f"the picture did not hold still within {STILL_TIMEOUT} s")

    def changed(self):
        """Until a picture shows that the last settle did not see."""
        if self.still is None:
            raise RuntimeError("changed before any settle")
        end = time.time() + CHANGE_TIMEOUT
        while time.time() < end:
            if self.look(1)[0] not in self.still:
                return
        raise RuntimeError(f"the picture did not change within {CHANGE_TIMEOUT} s")

    def quit(self):
        self.send("quit")
        try:
            self.proc.wait(QUIT_TIMEOUT)
        except subprocess.TimeoutExpired:
            raise RuntimeError(f"ours did not end within {QUIT_TIMEOUT} s of quit")

    def stop(self):
        if self.proc.poll() is None:
            self.proc.kill()
            self.proc.wait(QUIT_TIMEOUT)


def run_godot(num, sc, outdir, started):
    t0 = time.time()
    res = {"id": sc["id"], "title": sc["title"], "shots": [], "files": {}, "errors": [], "mouse": {}}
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
    g = Game(num, work, game, sdir)
    shots, mouse = [], None
    try:
        for step in sc["steps"]:
            op, _, rest = step.partition(" ")
            a = rest.split()
            if op in ("click", "rclick", "move"):
                mouse = [int(a[0]), int(a[1])]
            if op in ("menu", "editor"):
                g.send("screen prod")
                g.sync()
                started()
                g.send("key A", "screen main_menu")
                if op == "editor":
                    g.send("key Right", "key Enter", "screen track", "key Right", "key Enter", "screen track_editor")
                g.sync()
            elif op == "key":
                for k in a:
                    if "+" in k:
                        mod, key = k.split("+")
                        g.send(f"down {mod.capitalize()}", f"key {KEYS.get(key, key)}", f"up {mod.capitalize()}")
                    else:
                        g.send(f"key {KEYS.get(k, k)}")
            elif op == "type":
                g.send(f"type {rest}")
            elif op in ("click", "rclick"):
                g.send(f"mouse {a[0]} {a[1]}", ms(0.15), f"click {'left' if op == 'click' else 'right'} {a[0]} {a[1]}", ms(0.1))
            elif op == "move":
                g.send(f"mouse {a[0]} {a[1]}", ms(0.15))
            elif op in ("down", "up"):
                g.send(f"mouse_{op} left", ms(0.12))
            elif op == "screen" and a and a[0] in SCREENS:
                g.send(f"screen {SCREENS[a[0]]}")
                g.sync()
            elif op == "settle":
                g.settle()
            elif op == "changed":
                g.changed()
            elif op == "shot":
                g.settle()
                for _ in range(int(a[0]) if a else 1):
                    base = f"{len(shots):02d}"
                    shots.append(base + ".png")
                    res["mouse"][base] = mouse
                    g.send(f"menu_shot {os.path.join(sdir, base + '.png')}")
                    for j in range(1, BURST):
                        g.send(ms(BURST_GAP), f"menu_shot {os.path.join(sdir, f'{base}_{j}.png')}")
                    g.send(ms(SHOT_GAP))
            elif op not in ("edit", "prep", "file", "keep"):
                raise RuntimeError(f"unknown step: {step}")
        g.sync()
        g.quit()
    except Exception as e:
        res["errors"].append(str(e))
    finally:
        g.stop()
    log = open(g.log).read()
    res["errors"] += [l.strip() for l in log.splitlines() if "SCRIPT ERROR" in l or "input-script:" in l]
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
            with slot() as started:
                results.append(report(num, run_godot(num, sc, outdir, started)))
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
    subprocess.run([sys.executable, "-I", os.path.join(HERE, "gen_tracks.py"), TRACKS], check=True,
                   timeout=GEN_TIMEOUT)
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
