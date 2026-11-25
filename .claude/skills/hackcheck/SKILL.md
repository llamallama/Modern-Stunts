---
name: hackcheck
description: "Review a branch, the staged changes or a plan for hacks, workarounds and unreadable code, against CLAUDE.md's rules. Only when the user types /hackcheck."
argument-hint: "[BRANCH | staged | PLAN_FILE] (default: the current branch against main)"
disable-model-invocation: true
---

# Hack check

`$ARGUMENTS` picks what to review:

- A branch name: `git diff main...BRANCH`. With no argument, the current branch.
- `staged`: `git diff --cached`.
- A file path: a plan for a code change, before any code is written.

Leave out prose, which the writing skills cover: `-- . ':(exclude)*.md'`.

## Run it

Give the review to one Opus agent that did not write the code, so that it
reads the code fresh. Hand it the diff or the plan, this file's rules, and
the repository path. Then report its findings to the user as it sorted them.
The review only reports. Fix nothing unless the user asks.

The agent judges only the lines that the diff adds or changes. It reads the
repository with Read, Grep and Glob to check each fact that a finding rests
on: callers, signatures, call order and values. For a branch, the files on
disk may be another checkout, so it judges the diff and uses the files for
the code around it. For a plan, it judges the approach: would the code that
the plan describes break the rules, and does the plan rest on an engine or
API fact that it has not checked? It doesn't reopen the user's decisions of
taste and scope. It does flag a decision that would break a rule, and it
judges a decision by what it does, not by its label.

## Rules

These come from CLAUDE.md:

- No hacks or workarounds. When an engine or API limit blocks the clean way,
  stop and name the limit and the clean options before building around it.
- Code a person can read: clear names, no dead or debug code, comments of at
  most two lines of at most 80 characters, and nothing that only makes sense
  with the conversation that wrote it.

Each of these is a hack or workaround:

- a special case, or two methods joined by a threshold, where one general
  method would do.
- a magic offset, box or number tuned to make something look right.
- behaviour faked around a missing engine or core capability.
- a test switch or debug code left in.
- plugin behaviour placed in core code, which may gain only general plugin
  API.
- a comment that admits a workaround.

Code that a real engine limit forces still counts. Name the limit.

These are not hacks:

- In view-only plugin code, where the plugin's `plugin.cfg` `layers` holds
  only `view`, a named constant for a matter of taste, such as a distance, an
  angle or an easing speed, whose comment says that it is a design choice.
- Sampling a query at a named spacing.

A number that hides a bug, or that is tuned to make a broken picture look
right, is still a hack, whatever its comment says.

## The answer

Sort each finding as must fix or advice:

- **Must fix.** A confirmed bug, such as wrong behaviour, a crash, or broken
  determinism or replays. Also a confirmed hack or workaround as defined
  above.
- **Advice.** Readability points, smaller design notes, and anything the
  agent could not confirm.

Each finding says where it is (file and line, or the plan's step), what is
wrong, and the clean way.
