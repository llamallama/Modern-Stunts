#!/usr/bin/env python3
"""The original's and our pictures of a run (runner.py) compared: a checklist page with every picture
side by side and its differing pixels in red, and a text report.

  compare.py [RUN]   (default "latest") -> scratch/editor_compare/out/<RUN>/index.html and report.txt;
                     the page opens in the web browser (xdg-open) unless NO_OPEN is set

A pair of pictures matches when no pixel differs. Each shot is a burst of frames and the closest pair
is compared, so a blinking cursor is not a difference; the mouse pointer's rectangle is blanked on both
sides unless the scenario says "keep pointer". A scenario passes when both sides have its
pictures, every pair matches and the files it notes are the same.
"""
import html, json, os, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(os.path.dirname(os.path.dirname(HERE)), "scratch", "editor_compare", "out")
POINTER = (-1, -1, 17, 20)  # the pointer's rectangle around its hot spot (x, y, w, h)
MAGICK_TIMEOUT = 30  # seconds for one convert or compare call


def masked(path, mouse, tmp):
    if not mouse:
        return path
    x, y = mouse[0] + POINTER[0], mouse[1] + POINTER[1]
    subprocess.run(["convert", path, "-fill", "black", "-draw", f"rectangle {x},{y} {x + POINTER[2]},{y + POINTER[3]}", tmp],
                   check=True, timeout=MAGICK_TIMEOUT)
    return tmp


def diff(a, b, out, mouse, tmpdir):
    a = masked(a, mouse, os.path.join(tmpdir, "mask_a.png"))
    b = masked(b, mouse, os.path.join(tmpdir, "mask_b.png"))
    p = subprocess.run(["compare", "-metric", "AE", "-highlight-color", "red", "-lowlight-color", "#202020",
                        a, b, out], capture_output=True, text=True, timeout=MAGICK_TIMEOUT)
    try:
        return int(float(p.stderr.split()[0]))
    except (ValueError, IndexError):
        return -1


def scenario_notes():
    """Titles and the scenarios that keep the pointer, from scenarios.txt."""
    titles, keep, cur = {}, set(), None
    for line in open(os.path.join(HERE, "scenarios.txt")):
        line = line.split("#", 1)[0].strip()
        if line.startswith("=="):
            cur, _, t = line[2:].strip().partition(" ")
            titles[cur] = t
        elif cur and line == "keep pointer":
            keep.add(cur)
    return titles, keep


def main():
    run = sys.argv[1] if len(sys.argv) > 1 else "latest"
    base = os.path.join(OUT, run)
    dos = {r["id"]: r for r in json.load(open(os.path.join(base, "dosbox", "results.json")))}
    god = {r["id"]: r for r in json.load(open(os.path.join(base, "godot", "results.json")))}
    titles, keep = scenario_notes()
    ddir = os.path.join(base, "diff")
    os.makedirs(ddir, exist_ok=True)
    rows, passed = [], 0
    for sid, d in dos.items():
        g = god.get(sid, {"shots": [], "files": {}, "errors": ["not run"], "mouse": {}})
        notes, pairs = [], []
        if len(d["shots"]) != len(g["shots"]):
            notes.append(f"{len(d['shots'])} pictures in the original, {len(g['shots'])} in ours")
        for k in range(max(len(d["shots"]), len(g["shots"]))):
            ds = d["shots"][k] if k < len(d["shots"]) else None
            gs = g["shots"][k] if k < len(g["shots"]) else None
            n, dpath = None, f"diff/{sid}_{k:02d}.png"
            if ds and gs:
                mouse = None if sid in keep else (d.get("mouse") or {}).get(ds[:-4])
                burst = lambda side, name: [os.path.join(base, side, sid, f) for f in sorted(os.listdir(os.path.join(base, side, sid)))
                                            if f == name or (f.startswith(name[:-4] + "_") and f.endswith(".png"))]
                best = None
                for x in burst("dosbox", ds):
                    for y in burst("godot", gs):
                        m = diff(x, y, os.path.join(ddir, "tmp.png"), mouse, ddir)
                        if best is None or (m >= 0 and (best[0] < 0 or m < best[0])):
                            best = (m, x, y)
                if best is None:
                    notes.append(f"picture {k + 1}: no file to compare")
                    pairs.append((ds and f"dosbox/{sid}/{ds}", gs and f"godot/{sid}/{gs}", None, None))
                    continue
                n = diff(best[1], best[2], os.path.join(base, dpath), mouse, ddir)
                ds, gs = os.path.basename(best[1]), os.path.basename(best[2])
                if n != 0:
                    notes.append(f"picture {k + 1}: {n} pixels differ")
            pairs.append((ds and f"dosbox/{sid}/{ds}", gs and f"godot/{sid}/{gs}", dpath if ds and gs else None, n))
        if d.get("files") != g.get("files"):
            notes.append(f"files: original {json.dumps(d.get('files'))}, ours {json.dumps(g.get('files'))}")
        notes += ["ours: " + e for e in g.get("errors", [])] + ["original: " + e for e in d.get("errors", [])]
        if not pairs:
            notes.append("nothing to compare")
        ok = not notes
        passed += ok
        rows.append((sid, titles.get(sid, d["title"]), ok, notes, pairs))
    for f in ("tmp.png", "mask_a.png", "mask_b.png"):
        if os.path.exists(os.path.join(ddir, f)):
            os.remove(os.path.join(ddir, f))
    summary = f"{passed} of {len(rows)} scenarios pass"
    open(os.path.join(base, "report.txt"), "w").write(summary + "\n\n" + "\n".join(
        f"{'PASS' if ok else 'FAIL'} {sid}. {t}" + "".join(f"\n    - {x}" for x in notes) for sid, t, ok, notes, _ in rows) + "\n")

    h = ['<!doctype html><meta charset="utf-8"><title>Track editor: original and ours</title>',
         '<style>body{background:#111;color:#ddd;font:14px sans-serif;margin:16px}a{color:#9cf}'
         'table.c{border-collapse:collapse}table.c td{padding:2px 8px;border-bottom:1px solid #222;vertical-align:top}'
         '.p{color:#6d6;font-weight:bold}.f{color:#f66;font-weight:bold}.n{color:#aaa;font-size:12px}'
         'h2{font-size:15px;margin:28px 0 6px}.pair{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:6px;margin:6px 0}'
         '.pair img{width:100%;image-rendering:pixelated;border:1px solid #333}.lbl{font-size:12px;color:#aaa}</style>',
         f'<h1>Track editor: the original (DOSBox) and ours (Godot)</h1><p>{summary}. Each picture: the original, '
         f'ours, and the pixels that differ (red; a pair matches when none differ).</p><table class="c">']
    for sid, title, ok, notes, _ in rows:
        h.append(f'<tr><td class="{"p" if ok else "f"}">{"PASS" if ok else "FAIL"}</td><td><a href="#s{sid}">{sid}. {html.escape(title)}</a>'
                 + "".join(f'<div class="n">{html.escape(x)}</div>' for x in notes) + '</td></tr>')
    h.append('</table>')
    for sid, title, ok, notes, pairs in rows:
        h.append(f'<h2 id="s{sid}"><span class="{"p" if ok else "f"}">{"PASS" if ok else "FAIL"}</span> {sid}. {html.escape(title)}</h2>')
        for k, (a, b, c, n) in enumerate(pairs):
            bad = n is not None and n != 0
            h.append(f'<div class="lbl">picture {k + 1}' + (f': {n} pixels differ' if n is not None else '')
                     + (' <span class="f">FAIL</span>' if bad else '') + '</div><div class="pair">'
                     + "".join(f'<img src="{x}">' if x else '<div class="n">missing</div>' for x in (a, b, c)) + '</div>')
    page = os.path.join(base, "index.html")
    open(page, "w").write("\n".join(h))
    print(summary)
    if not os.environ.get("NO_OPEN"):
        subprocess.Popen(["xdg-open", page], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


if __name__ == "__main__":
    main()
