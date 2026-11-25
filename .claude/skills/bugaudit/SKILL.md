---
name: bugaudit
description: "Audit-and-fix pass on Stunts Improved with a reviewer swarm, under a time and token limit. Only when the user types /bugaudit DURATION TOKENS."
argument-hint: "DURATION TOKENS (e.g. 4h 80M: run time, token cap with cache reads included)"
disable-model-invocation: true
---

# Bug audit

Arguments: `$ARGUMENTS`, the run time first (e.g. `4h`, `90m`), then the token
cap. Note the start time and the stop time it gives in the ledger before anything
else. The cap counts every token of the session and its agents, cache reads
included. If either is missing, ask for it first.

The 2026-11-18 run used about 108M tokens (96% cache reads; about 18M priced
as full-price input) and 6.5 hours, 3 of them to a tested branch. Count tokens
with `python3 .claude/scripts/tokens.py START`, where `START` is the start time
in epoch seconds. Its ledger, findings and coverage gaps are in
`scratch/audit-ledger/`.

## Setup
- Load the `stunts-plugins` skill before any other work, and tell every agent
  to read `.claude/skills/stunts-plugins/SKILL.md`.
- Read the playbooks with `gh api repos/erikabarker/agent-playbooks/contents/<path>
  -H "Accept: application/vnd.github.raw"`: "Project improvement", "AI
  simplification", `protocols/core.md`, `hierarchical-swarm.md`.
- Work in `git worktree add -b audit scratch/audit main`. Never merge to main.
- Ask the other sessions (ListAgents) which files their branches own; skip those.
- Read `scratch/audit-ledger/RUN.md` and `AUDIT.json` first. Don't re-report their
  findings; start with their coverage gaps and partial or skipped items.
- Keep the ledger current in `scratch/audit-ledger/RUN.md`, with a checkpoint line.

## Limits
- Check the clock and the token count (`.claude/scripts/tokens.py`) after
  every round.
- At the stop time or the cap, stop starting work, finish the round's commits
  and report what is done, partial and left.

## Models
- Reviewers and fixers: Sonnet. Skeptics, fix verifiers and the lead: Opus.
- At most 12 agents per round.

## Audit
- One reviewer per area (sim core, VM/sound/native, rendering, plugins,
  menus/shell/tools), each paired with a skeptic who confirms or refutes every
  finding against the code.
- Look for antipatterns, Godot 4.7 misuses, leaks, untrusted-input risks and
  tests that can hang or pass falsely.
- Every reviewer reports the files it read and the files it didn't.

## Fix
- One worktree per area. A verifier who didn't write the fix checks every one; a
  rejected fix is reverted and redone.
- Keep the asm's exact numbers. Keep `bto_vm.gd` and `bto_core.cpp` in step.
  Never mix TrackMesh and ShapeMesh.
- A GDScript packed array assigned to a variable shares later element writes:
  copy it with `duplicate()` before comparing against it later.

## Checks
- The core check first, then `check_scripts`, the default `run_tests.sh`,
  `tools/screen_check.sh` on a fresh build, `ONLY="^core_names$"` after any
  plugin change, `test_leaks`, `test_bad_files`.
- Every Xvfb run uses `--audio-driver Dummy`.
- Ask the user before the full runs: `run_tests.sh full`, `replay_corpus.sh`,
  the full `render_check` against the base.
- Look at every changed screenshot side by side and explain it.
- Launch the game for the user once before calling it done.

## Report
At most three sentences: fixed, partial, skipped, regressions found, tokens and
time used, and what is left.
