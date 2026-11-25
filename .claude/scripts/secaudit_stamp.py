#!/usr/bin/env python3
"""The security audit stamp that main needs before it takes in code.

`secaudit_stamp.py --passed BRANCH` stamps BRANCH's tip commit; the secaudit
skill's diff mode runs it once its audit passes. `.githooks/reference-transaction`
runs `--hook` on every update of main, from a merge, fast-forward, pull,
commit or update-ref, and refuses it when it brings in code (any file but
`*.md`) and the commit brought in has no stamp. For a merge that is the merged
branch's tip, otherwise main's new tip. A new commit needs a new stamp, and
the stamp proves only that `--passed` ran on that commit. The hook works once
`core.hooksPath` points at the main checkout's `.githooks`; skip it once with
`git -c core.hooksPath=/dev/null COMMAND`."""

import os
import subprocess
import sys

ZERO = "0" * 40
PROSE = ":(exclude)*.md"


def git(*args):
	run = subprocess.run(["git", *args], capture_output=True, text=True)
	if run.returncode != 0:
		sys.exit("secaudit stamp: git %s failed: %s" % (" ".join(args), run.stderr.strip()))
	return run.stdout.strip()


def stamp_file(sha):
	return os.path.join(git("rev-parse", "--path-format=absolute", "--git-common-dir"), "secaudit", sha)


def unstamped(old, new):
	"""The commits that this update of main brings in without a stamp."""
	if old == ZERO:  # git leaves the old value out when the command gave none
		run = subprocess.run(["git", "rev-parse", "--verify", "--quiet", "refs/heads/main"],
			capture_output=True, text=True)
		old = run.stdout.strip() or ZERO
	if new == ZERO or old == ZERO or not git("rev-list", "-n", "1", new, "--not", old):
		return []
	if not git("diff", "--name-only", old, new, "--", ".", PROSE):
		return []
	parents = git("rev-list", "--parents", "-n", "1", new).split()[1:]
	tips = parents[1:] if len(parents) > 1 and parents[0] == old else [new]
	return [t for t in tips if not os.path.isfile(stamp_file(t))]


def main():
	if len(sys.argv) == 3 and sys.argv[1] == "--passed":
		sha = git("rev-parse", "--verify", sys.argv[2] + "^{commit}")
		os.makedirs(os.path.dirname(stamp_file(sha)), exist_ok=True)
		open(stamp_file(sha), "w").close()
		print("Security audit stamp written for %s at %s." % (sys.argv[2], sha))
		return
	if sys.argv[1:] != ["--hook"]:
		sys.exit("usage: secaudit_stamp.py --passed BRANCH | --hook")
	for line in sys.stdin.read().splitlines():
		old, new, ref = line.split(" ", 2)
		if ref != "refs/heads/main":
			continue
		missing = unstamped(old, new)
		if missing:
			sys.exit("main refused: %s has no security audit stamp. Run `/secaudit diff BRANCH`; "
				"it writes the stamp when the audit passes." % ", ".join(c[:10] for c in missing))


main()
