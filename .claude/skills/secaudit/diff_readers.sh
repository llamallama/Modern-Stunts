#!/bin/bash
# diff_readers.sh MAIN_WORKTREE AUDIT_WORKTREE OUT
# Runs diff_readers.gd on the same inputs in both worktrees (podman) and writes
# OUT/report.txt. Exit 0 when no valid input differs, else 1.
set -u
[ $# -eq 3 ] || { echo "usage: $0 MAIN_WORKTREE AUDIT_WORKTREE OUT" >&2; exit 2; }
HERE=$(dirname "$(readlink -f "$0")")
MAIN=$(readlink -f "$1")
AUDIT=$(readlink -f "$2")
mkdir -p "$3"
OUT=$(readlink -f "$3")
GAME=${GAME_DIR:-$HOME/Downloads/stunts}
CHECKOUT=$(dirname "$(git -C "$HERE" rev-parse --path-format=absolute --git-common-dir)")
BIN_SOURCE=${BIN_SOURCE:-$CHECKOUT/game/bin}  # the main checkout's native library
LIMIT=${LIMIT:-3300}   # seconds for one container run
STALL=${STALL:-90}    # seconds without a log line before the run is killed

for w in "$MAIN" "$AUDIT"; do
  if ! ls "$w"/game/bin/*.so >/dev/null 2>&1; then
    echo "copying game/bin into $w from $BIN_SOURCE"
    mkdir -p "$w/game/bin" && cp -a "$BIN_SOURCE"/. "$w/game/bin/" || exit 2
  fi
done

podman build -q -t localhost/stunts-godot "$(git -C "$HERE" rev-parse --show-toplevel)/export" \
  >/dev/null || exit 2

if [ ! -f "$OUT/inputs/manifest.json" ]; then
  python3 -I "$HERE/make_inputs.py" "$OUT" "$MAIN" "$GAME" || exit 2
fi

export HERE MAIN AUDIT OUT GAME LIMIT STALL
python3 -I - <<'PY'
import json, os, subprocess, sys, time

HERE, OUT, GAME = os.environ["HERE"], os.environ["OUT"], os.environ["GAME"]
LIMIT, STALL = int(os.environ["LIMIT"]), int(os.environ["STALL"])
manifest = json.load(open(OUT + "/inputs/manifest.json"))
total = len(manifest)


def parse(log):
    results, started, done = {}, None, False
    for line in open(log, errors="replace") if os.path.exists(log) else []:
        line = line.rstrip("\n")
        if line.startswith("{"):
            try:
                r = json.loads(line)
            except ValueError:
                continue
            results[r["i"]] = r
            started = None
        elif line.startswith("S "):
            started = int(line[2:])
        elif line == "DONE":
            done = True
    return results, started, done


def run_side(side, tree):
    d = OUT + "/" + side
    os.makedirs(d, exist_ok=True)
    log = d + "/probe.log"
    if os.path.exists(log):
        os.remove(log)  # a file this script made
    t0, name, start, fails = time.time(), "diffprobe_%s_%d" % (side, os.getpid()), 0, 0
    while True:
        cmd = ["podman", "run", "--rm", "--network=none", "--memory=6g", "--memory-swap=6g", "--name", name,
               "-e", "STUNTS_DIR=/data/", "-e", "INPUTS=/out/inputs",
               "-e", "RESULTS=/out/%s/probe.log" % side, "-e", "START=%d" % start,
               "-v", GAME + ":/data:ro,Z", "-v", tree + ":/work:Z",
               "-v", HERE + ":/probe:ro,Z", "-v", OUT + ":/out:Z", "-w", "/work/game",
               "localhost/stunts-godot", "timeout", "-k", "10", str(LIMIT),
               "godot", "--headless", "--script", "/probe/diff_readers.gd", "."]
        # cwd: conmon drops an empty "oom" file there when a probe hits --memory
        proc = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, cwd=d,
                                stdout=open(d + "/stdout.log", "ab"), stderr=subprocess.STDOUT)
        began = time.time()
        while proc.poll() is None:
            time.sleep(2)
            last = max(began, os.path.getmtime(log) if os.path.exists(log) else 0)
            if time.time() - last > STALL:
                subprocess.run(["podman", "kill", name], stdout=subprocess.DEVNULL,
                               stderr=subprocess.DEVNULL)
                proc.wait()
                break
        results, started, done = parse(log)
        print("%s: %d of %d done" % (side, len(results), total), flush=True)
        if done:
            break
        if started is not None:
            e = manifest[started]
            r = {"i": started, "reader": e["reader"], "file": e["file"], "status": "timeout",
                 "hash": "", "ms": int((time.time() - began) * 1000), "errors": 0}
            with open(log, "a") as f:
                f.write(json.dumps(r) + "\n")
            start = started + 1
            fails = 0
        else:
            nxt = max(results) + 1 if results else 0
            fails = fails + 1 if nxt <= start else 0
            start = max(start, nxt)
            if fails >= 2:
                sys.exit("%s: the probe does not start; see %s/stdout.log" % (side, d))
        if start >= total:
            break
    secs = int(time.time() - t0)
    open(d + "/seconds.txt", "w").write("%d\n" % secs)
    return parse(log)[0], secs


mt, ms = run_side("main", os.environ["MAIN"])
at, as_ = run_side("audit", os.environ["AUDIT"])

RANK = {"ok": 0, "refused": 1, "error": 2, "timeout": 3}
groups = {"audit_worse": [], "different": [], "main_worse": []}
counts = {}
for e in manifest:
    i = e["i"]
    a, b = mt.get(i), at.get(i)
    key = (e["reader"], e["kind"])
    counts[key] = counts.get(key, 0) + 1
    if a is None or b is None:
        a = a or {"status": "timeout", "hash": "", "errors": 0, "ms": 0}
        b = b or {"status": "timeout", "hash": "", "errors": 0, "ms": 0}
    ra, rb = RANK[a["status"]], RANK[b["status"]]
    if rb > ra:
        g = "audit_worse"
    elif ra > rb:
        g = "main_worse"
    elif a["hash"] != b["hash"] and a["status"] != "timeout":
        g = "different"
    else:
        continue
    groups[g].append((e, a, b))

titles = {"audit_worse": "Refused, error or timeout only on the audit side",
          "different": "Reads differently (different hash)",
          "main_worse": "Refused, error or timeout only on main"}
L = ["Differential reader check", "main:  %s (%ds)" % (os.environ["MAIN"], ms),
     "audit: %s (%ds)" % (os.environ["AUDIT"], as_), "inputs: %d" % total, ""]
L.append("Inputs per reader: valid / edge / fuzzed")
for r in sorted({k[0] for k in counts}):
    L.append("  %-11s %5d / %4d / %5d" % (r, counts.get((r, "valid"), 0),
             counts.get((r, "edge"), 0), counts.get((r, "fuzzed"), 0)))
L.append("")
for g in ("audit_worse", "different", "main_worse"):
    L.append("== %s ==" % titles[g])
    for kind in ("valid", "edge", "fuzzed"):
        rows = [x for x in groups[g] if x[0]["kind"] == kind]
        L.append("-- %s inputs --" % kind)
        for e, a, b in rows:
            L.append("%s  [%s]%s  main=%s%s hash=%s  audit=%s%s hash=%s" % (
                e["file"], e["reader"], "  (expected %s)" % e["expected"] if e.get("expected") else "",
                a["status"], "/%derr" % a["errors"] if a["errors"] else "",
                a["hash"] or "-", b["status"], "/%derr" % b["errors"] if b["errors"] else "",
                b["hash"] or "-"))
        L.append("count: %d" % len(rows))
    L.append("")
def counts_for_exit(x):  # an edge input marked expected-refused may be refused
    e, _a, b = x
    return e["kind"] == "valid" or (e["kind"] == "edge" and not (
        e.get("expected") == "refused" and b["status"] == "refused"))


nvalid = sum(1 for g in groups.values() for x in g if counts_for_exit(x))
L.append("SUMMARY " + " | ".join("%s valid=%d edge=%d fuzzed=%d" % ((g,) + tuple(
    sum(1 for x in groups[g] if x[0]["kind"] == k) for k in ("valid", "edge", "fuzzed")))
    for g in ("audit_worse", "different", "main_worse")))
open(OUT + "/report.txt", "w").write("\n".join(L) + "\n")
print("\n".join(L[-1:]))
sys.exit(1 if nvalid else 0)
PY
