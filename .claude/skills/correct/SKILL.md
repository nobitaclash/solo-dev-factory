---
name: correct
description: Turn a mistake agents keep repeating into something a machine catches (code structure, types, lint, tests, hooks) instead of adding more instructions. Use when the user has to say the same thing a second time, or types /correct with a description of the mistake.
argument-hint: "[the mistake you just had to repeat; leave empty to scan history]"
---

# Fix repeated mistakes with structure

The mistake the user named: `$ARGUMENTS`

Assume the next contributor is an agent that sees only the files it opened, copies the nearest example, and takes the shortest path that runs.
The goal is to change the repo so that agent cannot make this mistake, not to tell it not to.
Run `.claude/hooks/project-rules.sh always` and follow what it prints, the project's own rules: they win over this skill, except over the kit's locks, guards and the user's approvals (pipeline.md). If it exits non-zero, stop and show its message.

## 1. Identify the class of mistake

- With a description: find evidence for it in the repo (commits, reverts, PR review comments, `reports/quality-review/ISSUE-TRACKER.md`).
- Without one: read those sources and group mistakes into classes. A class counts once it has happened twice.

State each class in one sentence, with two pieces of evidence.

## 2. Fix at the highest level that works

Try in this order, and go down a level only when you can say why the level above does not work:

1. **Structure.** One owner per piece of state, one supported way per task. Hide internals so the wrong import fails. Delete the old way and any dead code an agent would copy.
2. **Types, lint, CI checks, hooks.** The bad state cannot be written; or a check fails and its message names what to use instead. If the bad pattern is already common in the repo, fail only when a change adds more of it.
3. **Behavior tests.** Fix or delete any test that still passes when the behavior it checks is broken, or fails when only internals change.
4. **Instructions for agents, last**, and only for judgment that cannot be encoded. Nothing fails when an agent skips an instruction.

If levels 1 to 3 fixed it, delete the matching instruction. Never leave an instruction sitting next to the check that replaced it.

## 3. Prove it

One commit per class. For every new check: run it against the original mistake (recreate the bad change) and see it fail; then run it on the correct code and see it pass.
The same command runs locally and in CI. An exception lives on the offending line with a reason and an expiry date, and needs the user's agreement.

## 4. Keep the rule table

In the repo's `CLAUDE.md` (create it if missing), keep a table:

| Rule | What enforces it | Added |
|---|---|---|

- Add a row for each rule you just encoded. A rule that is still only an instruction says "instruction" in the middle column.
- If the user repeats a rule whose row says "instruction", that is a repeat: raise it a level in this same change.
- Remove a row once its mistake can no longer happen.

Commit on a working branch and open a PR.

**Reply to the user:** each class with its evidence, the level you chose, why a higher level did not work, and the result of running the new check.
