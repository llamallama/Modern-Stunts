---
name: qualityaudit
description: "Code quality pass on Stunts Improved with a reviewer swarm, under a time and token limit: drifted copies, dead code, comments and docs that no longer match the code. Only when the user types /qualityaudit DURATION TOKENS."
argument-hint: "DURATION TOKENS (for example 4h 100M: run time, token cap with cache reads included)"
disable-model-invocation: true
---

# Quality audit

`$ARGUMENTS` is the run time, then the token cap. Ask for a missing one. Write
the start time, stop time and cap in the ledger first. Count tokens with
`python3 .claude/scripts/tokens.py START` (epoch seconds).

Keep behaviour identical. Report a change that would alter behaviour as a bug,
and don't make it here.

## Setup

Load the `stunts-plugins` skill before any other work, and tell every agent
to read `.claude/skills/stunts-plugins/SKILL.md`.

1. `git worktree add -b quality scratch/quality main`.
2. Ask the other sessions (`ListAgents`) which files they own, and skip them.
3. Keep the ledger in `scratch/quality-ledger/RUN.md`, with a checkpoint line.
4. Copy the main checkout's `cars/` and `roms/` into the worktree.

## What to look for

- **Copies of one rule.** Two places compute the same thing and can drift. The
  bug audit found the minimap's copy of the path indicator's lost rule, `Pack`
  and `PackLayout`, and the sound driver checks. Merge the copies, or add a test
  that fails when they disagree.
- **Twins that must stay apart.** Keep `bto_vm.gd` and `bto_core.cpp`, `Pack`
  and `PackLayout`, and two plugins that share a rule as separate code. Add a
  test that feeds both the same input. Never merge `TrackMesh` and `ShapeMesh`.
- **Dead code.** Constants, functions, flags and settings that nothing uses.
- **Comments that lie.** A doc comment describes old behaviour, or a new
  function sits between a doc comment and its function. Fix the wording. Don't
  shorten old comments.
- **Docs that lie.** Check `docs/`, `README.md`, `PROGRESS.md` and `CLAUDE.md`
  against the code. Regenerate `docs/plugins/` with `game/tools/plugin_docs.gd`.
- **Repeated work.** A value that rarely changes is recomputed every frame or tick.
- **Plugin code in core.** Core code that names a shipped plugin, branches on a
  plugin id, or holds behaviour only one plugin uses. Move it into the plugin,
  or report the missing plugin API as a design finding. Run
  `ONLY="^core_names$" tools/run_tests.sh` as well; it catches names only.
- **Weak tests.** A test cannot fail, or a code path has no test.

## Rules

- Reviewers and fixers: Sonnet. Skeptics, verifiers and the lead: Opus. At most
  12 agents per round.
- A finding names both places (file and line) or the dead symbol, and what
  breaks when they drift.
- Give each fix group its own worktree. Have a verifier who did not write a
  change check it. Redo a rejected change, and check it again.
- Keep plugin code in its plugin. Report a rule that two plugins share as a
  design finding for the user.
- Merge the fix branches into `quality` between rounds. Don't change the
  worktree while a full run reads it.
- Keep apostrophes out of single-quoted strings in workflow scripts.

## Checks

Run `check_scripts` and the default `run_tests.sh`. After a plugin change, run
`ONLY="^core_names$" tools/run_tests.sh`.

At the end, ask the user before the full runs. Run `replay_corpus.sh`, plain and
with `PLUGINS=path`, and the full `render_check` against main. Each must show no
difference. Launch the game for the user once.

## Limits

Check the clock and the token count after every round. At the stop time or the
cap, finish the round's commits, then report.

## Report

Report the copies merged or tied by a test, the dead code removed, the comments
and docs fixed, the design findings for the user, and the tokens and time used.
When the user asks for a full report, write a local HTML page in
`scratch/quality-ledger/` and run it through `/technical-writing`.
