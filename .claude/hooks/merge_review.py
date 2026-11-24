#!/usr/bin/env python3
"""PreToolUse hook on `git merge`: before a branch merges into main, Claude
reads the branch's diff against main and denies the merge if the changed code
holds hacks or workarounds (CLAUDE.md's rule). Other commands pass.

A denied branch then needs a playtest by the user before its next merge:
`merge_review.py --playtested BRANCH`, run once the user says they played it."""

import json
import os
import shlex
import subprocess
import sys

# options of `git merge` that take the next word as their value
VALUED = {"-m", "-F", "-s", "-X", "--file", "--strategy", "--strategy-option", "--into-name"}
SEPARATORS = {"&&", "||", ";", "|", "&"}
STOPS = {"--abort", "--continue", "--quit", "-h", "--help"}

PROMPT = """You review a git branch before it merges into main in Stunts Improved, a Godot \
reimplementation of the game Stunts. Its diff against main is on standard input.

The project's rule (CLAUDE.md): "No hacks or workarounds. When an engine or API limit blocks \
the clean way, stop and name the limit and the clean options before building around it."

Look only at the lines the branch adds or changes. A hack or workaround is: a special case, or \
two methods joined by a threshold, where one general method would do; a magic offset, box or \
number tuned to make something look right; behaviour faked around a missing engine or core \
capability; a test switch or debug code left in; plugin behaviour placed in core code (core may \
gain general plugin API); a comment that admits a workaround. Code forced by a real engine \
limit still counts: name the limit.

Answer with OK alone on the first line if there are none. Otherwise put BLOCK on the first line, \
then one line per finding: file:line, what it works around, and the clean way."""


def git(cwd, *args):
	return subprocess.run(["git", "-C", cwd, *args], capture_output=True, text=True).stdout.strip()


def merges(command, cwd):
	"""(folder, branch) for each `git merge BRANCH` in the command line."""
	try:
		words = shlex.split(command)
	except ValueError:
		return []
	out = []
	i = 0
	while i < len(words):
		word = words[i]
		if word == "cd" and i + 1 < len(words):
			cwd = os.path.join(cwd, os.path.expanduser(words[i + 1]))
			i += 2
			continue
		if word != "git":
			i += 1
			continue
		folder = cwd
		i += 1
		while i < len(words) and words[i] == "-C" and i + 1 < len(words):
			folder = os.path.join(folder, words[i + 1])
			i += 2
		if i >= len(words) or words[i] != "merge":
			continue
		i += 1
		branch = None
		while i < len(words) and words[i] not in SEPARATORS:
			word = words[i]
			if word in STOPS:
				branch = None
				break
			if word in VALUED:
				i += 2
				continue
			if not word.startswith("-") and branch is None:
				branch = word
			i += 1
		if branch:
			out.append((folder, branch))
	return out


def owed(folder, branch):
	"""The file that marks a playtest owed for `branch`, in the git folder."""
	common = git(folder, "rev-parse", "--path-format=absolute", "--git-common-dir")
	return os.path.join(common, "merge-review", branch.replace("/", "__"))


def deny(reason):
	print(json.dumps({"hookSpecificOutput": {
		"hookEventName": "PreToolUse",
		"permissionDecision": "deny",
		"permissionDecisionReason": reason,
	}}))
	sys.exit(0)


def main():
	if len(sys.argv) == 3 and sys.argv[1] == "--playtested":
		mark = owed(os.getcwd(), sys.argv[2])
		if os.path.exists(mark):
			os.remove(mark)
		print("Playtest recorded for %s; its next merge gets a fresh review." % sys.argv[2])
		return
	data = json.load(sys.stdin)
	command = data.get("tool_input", {}).get("command", "")
	for folder, branch in merges(command, data.get("cwd") or os.getcwd()):
		if git(folder, "branch", "--show-current") != "main":
			continue
		mark = owed(folder, branch)
		if os.path.exists(mark):
			deny(("The last review of %s needed a fix pass, so the user must playtest it before this "
				"merge. Ask them to play it. Once they say they have, run "
				"`python3 .claude/hooks/merge_review.py --playtested %s` and merge again.") % (branch, branch))
		diff = git(folder, "diff", "main..." + branch)
		if not diff:
			continue
		env = {k: v for k, v in os.environ.items() if k != "CLAUDECODE"}
		review = subprocess.run(
			["claude", "-p", PROMPT, "--model", "claude-opus-5-5", "--tools", ""],
			input=diff, capture_output=True, text=True, env=env, timeout=840)
		answer = review.stdout.strip()
		if review.returncode != 0 or not answer:
			deny("The merge review could not run: " + (review.stderr.strip() or "no answer"))
		lines = answer.splitlines()
		if lines[0].strip() != "OK":
			os.makedirs(os.path.dirname(mark), exist_ok=True)
			with open(mark, "w") as f:
				f.write(answer + "\n")
			deny("Merge review of %s found hacks or workarounds:\n%s\nFix them; the user then playtests before the next merge." % (branch, "\n".join(lines[1:]) or answer))


main()
