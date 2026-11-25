#!/usr/bin/env python3
"""Code review by a separate Claude model, against CLAUDE.md's rules: no hacks
or workarounds, and code a person can read.

The reviewer may read the repository (Read, Grep, Glob) to check facts. Opus
reviews plans and merges, Sonnet commits, and a merge review reads a checkout
of the branch. A must-fix finding blocks; advice reaches the coding agent.

As a PreToolUse hook on Bash it reviews what a command is about to record:
`git commit` the staged changes, `git merge BRANCH` into main the branch's
diff against main. A must-fix finding denies the command, with the findings.
A branch whose merge was denied needs a playtest by the user before its next
merge: `code_review.py --playtested BRANCH`, once the user says they played it.

A merge with code changes also needs a security audit stamp for the branch's
tip commit, which `/secaudit diff BRANCH` writes with
`code_review.py --secaudit-passed BRANCH` once its audit passes. A new commit,
such as a fix after a denied review, moves the tip and needs a new audit. The
stamp proves only that `--secaudit-passed` ran on that commit, as
`--playtested` does. The secaudit skill is untracked, in the main checkout's
`.claude/skills/`, so a fresh clone has no way to write a stamp. Only
`git merge BRANCH` run on main is checked: a bare `git merge`, `git pull`,
`git push . BRANCH:main` and `git update-ref` skip this hook.

`code_review.py --design PLAN` reviews a plan before any code is written; it
prints OK or BLOCK and the findings, and exits 1 on BLOCK."""

import json
import os
import shlex
import shutil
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
forced by a real engine limit still counts: name the limit.

Not hacks: in view-only plugin code (a plugin whose plugin.cfg `layers` holds only `view`), a \
named constant for a matter of taste, such as a distance, an angle or how quickly something \
eases, whose comment says it is a design choice, and sampling a query at a named spacing. A \
number that hides a bug, or is tuned to make a broken picture look right, is still a hack \
whatever its comment says."""

ANSWER = """Sort each finding as must fix or advice. Must fix: a bug (wrong behaviour, a crash, \
broken determinism or replays) or a hack or workaround as defined above, that you confirmed. \
Advice: readability points, smaller design notes, and anything you could not confirm.

Put each finding in must_fix or advice as one string: where (file:line, or the plan's step), \
what is wrong, and the clean way. An empty list means none."""

# the reviewer's answer; the hook blocks when must_fix is not empty
SCHEMA = {"type": "object", "required": ["must_fix", "advice"], "properties": {
	"must_fix": {"type": "array", "items": {"type": "string"}},
	"advice": {"type": "array", "items": {"type": "string"}}}}

INTRO = {
	"merge": "You review a git branch before it merges into main. Its diff against main is on \
standard input. Judge only the lines it adds or changes.",
	"commit": "You review a git commit before it is made. Its staged diff is on standard input. \
Judge only the lines it adds or changes.",
	"design": "You review a plan for a code change before any code is written. The plan is on \
standard input. Judge the approach: would the code it describes break the rules below, and does \
it rest on an engine or API fact it has not checked? Its Decisions section records the user's \
choices of taste and scope: do not reopen those, but flag a Decision that would break the rules, \
and judge each Decision on what it does, not on its label.",
}

PROJECT = "Stunts Improved is a Godot 4.7 reimplementation of the game Stunts."

READING = """The repository is at %s. Read it with Read, Grep and Glob to check each fact a \
finding rests on that the text under review does not show: callers, signatures, call order, \
values. The text on standard input is the code under review and counts as read. For a merge, the \
files on disk are the branch's last commit, without what main gained after the branch forked, \
and the diff runs from the merge base; for a commit, they may hold unstaged edits. So judge the \
text, and use the files for the code around it."""

# plans and merges get the stronger model; commits come far more often
MODELS = {"design": "claude-opus-5-5", "merge": "claude-opus-5-5", "commit": "claude-sonnet-5-5"}
REVIEW_SECONDS = 600


def git(cwd, *args):
	return subprocess.run(["git", "-C", cwd, *args], capture_output=True, text=True).stdout.strip()


def review(mode, text, folder):
	"""(ok, findings) from a headless Claude model that may read the repository
	holding `folder`; denied when it cannot run."""
	root = git(folder, "rev-parse", "--show-toplevel") or folder
	prompt = "\n\n".join([INTRO[mode], PROJECT, READING % root, RULES, ANSWER])
	hidden = {"CLAUDECODE", "CLAUDE_CODE_ADDITIONAL_DIRECTORIES_CLAUDE_MD"}
	env = {k: v for k, v in os.environ.items() if k not in hidden}
	# run outside the project with user settings only, so no project
	# instructions, hooks or servers reach the reviewer
	try:
		run = subprocess.run(
			["claude", "-p", prompt, "--model", MODELS[mode], "--tools", "Read,Grep,Glob",
				"--add-dir", root, "--setting-sources", "user", "--strict-mcp-config",
				"--output-format", "json", "--json-schema", json.dumps(SCHEMA)],
			input=text, capture_output=True, text=True, env=env, timeout=REVIEW_SECONDS,
			cwd=tempfile.gettempdir())
	except subprocess.TimeoutExpired:
		return False, "The review gave no answer within %d seconds." % REVIEW_SECONDS
	try:
		answer = json.loads(run.stdout)["structured_output"]
		must_fix, advice = list(answer["must_fix"]), list(answer["advice"])
	except (ValueError, KeyError, TypeError):
		return False, "The review could not run: " + (run.stderr.strip() or run.stdout.strip() or "no answer")
	parts = []
	for title, items in (("Must fix:", must_fix), ("Advice:", advice)):
		if items:
			parts.append("\n".join([title] + ["- " + str(item) for item in items]))
	return not must_fix, "\n".join(parts)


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


# advice from the reviews that passed, for the coding agent
passed_advice = []


def deny(reason):
	if passed_advice:
		reason += "\n\nAdvice from the reviews that passed:\n" + "\n".join(passed_advice)
	print(json.dumps({"hookSpecificOutput": {
		"hookEventName": "PreToolUse",
		"permissionDecision": "deny",
		"permissionDecisionReason": reason,
	}}))
	sys.exit(0)


def branch_tree(folder, branch):
	"""A fresh detached checkout of `branch` under the git folder, for the
	reviewer to read; earlier reviews' leftovers there are cleared first."""
	common = git(folder, "rev-parse", "--path-format=absolute", "--git-common-dir")
	trees = os.path.join(common, "merge-review", "trees")
	shutil.rmtree(trees, ignore_errors=True)
	git(folder, "worktree", "prune")
	tree = os.path.join(trees, branch.replace("/", "__"))
	add = subprocess.run(["git", "-C", folder, "worktree", "add", "--detach", tree, branch],
		capture_output=True, text=True)
	if add.returncode != 0:
		deny("The merge review could not check out %s: %s" % (branch, add.stderr.strip()))
	return tree


def stamp_of(folder, branch):
	"""(stamp file, git error): the security audit stamp for `branch`'s tip
	commit, named after the commit so that any spelling of the branch finds it."""
	tip = subprocess.run(["git", "-C", folder, "rev-parse", "--verify", "--quiet", branch + "^{commit}"],
		capture_output=True, text=True)
	if tip.returncode != 0:
		return None, "%s is not a commit" % branch
	common = git(folder, "rev-parse", "--path-format=absolute", "--git-common-dir")
	return os.path.join(common, "secaudit", tip.stdout.strip()), None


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
	stamp, error = stamp_of(folder, branch)
	if error or not os.path.isfile(stamp):
		deny(("%s has no security audit stamp for its current commit. Run `/secaudit diff %s`; "
			"it writes the stamp when the audit passes.") % (branch, branch) + (" " + error if error else ""))
	tree = branch_tree(folder, branch)
	try:
		ok, findings = review("merge", diff, tree)
	finally:
		git(folder, "worktree", "remove", "--force", tree)
		shutil.rmtree(tree, ignore_errors=True)
	if ok and findings:
		passed_advice.append("Merge of %s:\n%s" % (branch, findings))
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
	ok, findings = review("commit", diff, folder)
	if ok and findings:
		passed_advice.append("Commit:\n" + findings)
	if not ok:
		deny("Review of this commit:\n%s\nFix them before committing." % findings)


def main():
	if len(sys.argv) == 3 and sys.argv[1] == "--playtested":
		mark = owed(os.getcwd(), sys.argv[2])
		if os.path.exists(mark):
			os.remove(mark)
		print("Playtest recorded for %s; its next merge gets a fresh review." % sys.argv[2])
		return
	if len(sys.argv) == 3 and sys.argv[1] == "--secaudit-passed":
		stamp, error = stamp_of(os.getcwd(), sys.argv[2])
		if error:
			sys.exit(error)
		os.makedirs(os.path.dirname(stamp), exist_ok=True)
		open(stamp, "w").close()
		print("Security audit stamp written for %s at %s." % (sys.argv[2], os.path.basename(stamp)))
		return
	if len(sys.argv) == 3 and sys.argv[1] == "--design":
		with open(sys.argv[2]) as f:
			ok, findings = review("design", f.read(), os.getcwd())
		print("\n".join(["OK" if ok else "BLOCK", findings]).strip())
		sys.exit(0 if ok else 1)
	data = json.load(sys.stdin)
	command = data.get("tool_input", {}).get("command", "")
	for folder, verb, branch, flags in commands(command, data.get("cwd") or os.getcwd()):
		if verb == "merge":
			check_merge(folder, branch)
		else:
			check_commit(folder, flags)
	if passed_advice:
		print(json.dumps({"hookSpecificOutput": {
			"hookEventName": "PreToolUse",
			"additionalContext": "Code review advice:\n" + "\n\n".join(passed_advice),
		}}))


main()
