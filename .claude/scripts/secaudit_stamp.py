#!/usr/bin/env python3
"""`secaudit_stamp.py --passed BRANCH` stamps BRANCH's tip commit once the
secaudit skill's diff mode passes, so the next diff audit starts there."""

import os
import subprocess
import sys


def git(*args):
	run = subprocess.run(["git", *args], capture_output=True, text=True)
	if run.returncode != 0:
		sys.exit("secaudit stamp: git %s failed: %s" % (" ".join(args), run.stderr.strip()))
	return run.stdout.strip()


def stamp_file(sha):
	return os.path.join(git("rev-parse", "--path-format=absolute", "--git-common-dir"), "secaudit", sha)


def main():
	if len(sys.argv) != 3 or sys.argv[1] != "--passed":
		sys.exit("usage: secaudit_stamp.py --passed BRANCH")
	sha = git("rev-parse", "--verify", sys.argv[2] + "^{commit}")
	os.makedirs(os.path.dirname(stamp_file(sha)), exist_ok=True)
	open(stamp_file(sha), "w").close()
	print("Security audit stamp written for %s at %s." % (sys.argv[2], sha))


main()
