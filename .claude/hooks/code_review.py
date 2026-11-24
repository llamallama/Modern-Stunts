#!/usr/bin/env python3
"""Code review by a separate Claude model, against CLAUDE.md's rules: no hacks
or workarounds, and code a person can read.

As a PreToolUse hook on Bash it reviews what a command is about to record:
`git commit` the staged changes, `git merge BRANCH` into main the branch's
diff against main. A finding denies the command, with a file:line list.
A branch whose merge was denied needs a playtest by the user before its next
merge: `code_review.py --playtested BRANCH`, once the user says they played it.

`code_review.py --design PLAN` reviews a plan before any code is written; it
prints OK, or BLOCK and the findings, and exits 1 on BLOCK."""

import json
import os
import shlex
import subprocess
import sys
import tempfile

# options of `git merge` and `git commit` that take the next word as their value
VALUED = {"-m", "-F", "-s", "-X", "-c", "-C", "--file", "--strategy", "--strategy-option",
	"--into-name", "--author", "--date", "--fixup", "--squash", "--reuse-message", "--reedit-message"}
SEPARATORS = {"&&", "||", ";", "|", "&"}
STOPS = {"--abort", "--continue", "--quit", "-h", "--help"}
# prose is reviewed by the writing skills, not here
NOT_CODE = [":(exclude)*.md", ":(exclude)*.txt"]

RULES = """The project's rules (CLAUDE.md):
- No hacks or workarounds. When an engine or API limit blocks the clean way, stop and name the \
limit and the clean options before building around it.
- Code a person can read: clear names, no dead or debug code, comments of at most two lines of \
at most 80 characters, and nothing that only makes sense with the conversation that wrote it.

A hack or workaround is: a special case, or two methods joined by a threshold, where one general \
method would do; a magic offset, box or number tuned to make something look right; behaviour faked \
around a missing engine or core capability; a test switch or debug code left in; plugin behaviour \
placed in core code (core may gain general plugin API); a comment that admits a workaround. Code \
forced by a real engine limit still counts: name the limit."""

ANSWER = """Answer with OK alone on the first line if there are no findings. Otherwise put BLOCK \
on the first line, then one line per finding: where (file:line, or the plan's step), what is \
wrong, and the clean way."""

INTRO = {
	"merge": "You review a git branch before it merges into main. Its diff against main is on \
standard input. Judge only the lines it adds or changes.",
	"commit": "You review a git commit before it is made. Its staged diff is on standard input. \
Judge only the lines it adds or changes.",
	"design": "You review a plan for a code change before any code is written. The plan is on \
standard input. Judge the approach: would the code it describes break the rules below, and does \
it rest on an engine or API fact it has not checked?",
}

PROJECT = "Stunts Improved is a Godot 4.7 reimplementation of the game Stunts. You have no tools: \
judge from the text you are given."
REVIEW_SECONDS = 300


def git(cwd, *args):
	return subprocess.run(["git", "-C", cwd, *args], capture_output=True, text=True).stdout.strip()


def review(mode, text):
	"""(ok, findings) from a headless Claude model; denied when it cannot run."""
	prompt = "\n\n".join([INTRO[mode], PROJECT, RULES, ANSWER])
	env = {k: v for k, v in os.environ.items() if k != "CLAUDECODE"}
	# outside the project, so the reviewer gets no project instructions or
	# servers, only the prompt and the text
	try:
		run = subprocess.run(
			["claude", "-p", prompt, "--model", "claude-opus-5-5", "--tools", "", "--strict-mcp-config"],
			input=text, capture_output=True, text=True, env=env, timeout=REVIEW_SECONDS,
			cwd=tempfile.gettempdir())
	except subprocess.TimeoutExpired:
		return False, "The review gave no answer within %d seconds." % REVIEW_SECONDS
	answer = run.stdout.strip()
	if run.returncode != 0 or not answer:
		return False, "The review could not run: " + (run.stderr.strip() or "no answer")
	lines = answer.splitlines()
	return lines[0].strip() == "OK", "\n".join(lines[1:]) or answer


def commands(command, cwd):
	"""(folder, verb, branch, flags) for each `git merge` and `git commit` in
	the command line; branch is the merge's, flags the options given."""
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
		while i + 1 < len(words) and words[i] == "-C":
			folder = os.path.join(folder, words[i + 1])
			i += 2
		if i >= len(words) or words[i] not in ("merge", "commit"):
			continue
		verb = words[i]
		i += 1
		branch = None
		flags = set()
		while i < len(words) and words[i] not in SEPARATORS:
			word = words[i]
			if word.startswith("--"):
				flags.add(word)
				i += 2 if word in VALUED else 1
				continue
			if word.startswith("-"):
				# short flags may share one dash, as -am does; a valued one ends it
				short = ["-" + c for c in word[1:]]
				flags.update(short)
				i += 2 if short[-1] in VALUED else 1
				continue
			if branch is None:
				branch = word
			i += 1
		if flags & STOPS:
			continue
		out.append((folder, verb, branch, flags))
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


def check_merge(folder, branch):
	if not branch or git(folder, "branch", "--show-current") != "main":
		return
	mark = owed(folder, branch)
	if os.path.exists(mark):
		deny(("The last review of %s needed a fix pass, so the user must playtest it before this "
			"merge. Ask them to play it. Once they say they have, run "
			"`python3 .claude/hooks/code_review.py --playtested %s` and merge again.") % (branch, branch))
	diff = git(folder, "diff", "main..." + branch, "--", ".", *NOT_CODE)
	if not diff:
		return
	ok, findings = review("merge", diff)
	if not ok:
		os.makedirs(os.path.dirname(mark), exist_ok=True)
		with open(mark, "w") as f:
			f.write(findings + "\n")
		deny("Review of %s before its merge:\n%s\nFix them; the user then playtests before the next merge." % (branch, findings))


def check_commit(folder, flags):
	# -a and --all commit every tracked change, staged or not
	base = ["diff", "HEAD"] if flags & {"-a", "--all"} else ["diff", "--cached"]
	diff = git(folder, *base, "--", ".", *NOT_CODE)
	if not diff:
		return
	ok, findings = review("commit", diff)
	if not ok:
		deny("Review of this commit:\n%s\nFix them before committing." % findings)


def main():
	if len(sys.argv) == 3 and sys.argv[1] == "--playtested":
		mark = owed(os.getcwd(), sys.argv[2])
		if os.path.exists(mark):
			os.remove(mark)
		print("Playtest recorded for %s; its next merge gets a fresh review." % sys.argv[2])
		return
	if len(sys.argv) == 3 and sys.argv[1] == "--design":
		with open(sys.argv[2]) as f:
			ok, findings = review("design", f.read())
		print("OK" if ok else "BLOCK\n" + findings)
		sys.exit(0 if ok else 1)
	data = json.load(sys.stdin)
	command = data.get("tool_input", {}).get("command", "")
	for folder, verb, branch, flags in commands(command, data.get("cwd") or os.getcwd()):
		if verb == "merge":
			check_merge(folder, branch)
		else:
			check_commit(folder, flags)


main()
