---
name: next-step
description: Read the project state and say what to do next, with the exact command to type. Use when the user asks "what now", "where are we", "continue", or opens a session without naming a task.
argument-hint: "[slug, optional]"
allowed-tools: Read, Glob, Grep, Bash(.claude/hooks/project-settings.sh), Bash(.claude/hooks/project-rules.sh *), Bash(git status*), Bash(git branch*), Bash(git log*), Bash(gh api *)
---

# Next step

Scope the user gave, if any: `$ARGUMENTS`

This skill reads and answers. It edits nothing and runs no stage.

1. Read [pipeline.md](pipeline.md) for the stages.
2. Read `product/STATE.md`. If it does not exist: say the project has not started and suggest `/verify-setup`, then `/spec <idea>`.
   The lines above its table are the project's settings. Run `.claude/hooks/project-settings.sh` for the folders that hold the specs and directions;
   if it exits non-zero, report its message under **Blocked**.
   Run `.claude/hooks/project-rules.sh always` too and follow the project's own rules it prints when you answer; a non-zero exit goes under **Blocked** with its message.
3. Compare it with reality, because STATE.md can be stale:
   - current branch, uncommitted changes, the last few commits;
   - open PRs for `feature/*` and `quality/*` branches (merged or not, checks green or red);
   - `reports/quality-review/STATUS.md` if a quality run is unfinished.
4. Answer briefly, in this order:
   - **Waiting on you**: things only the user can do (approve a spec, pick a direction, merge a PR), oldest first.
   - **Ready to run**: one line each, with the exact command, for example `/build otp-login`.
   - **Blocked**: what, why, and what would unblock it.
5. If STATE.md disagrees with reality (a PR is merged but the table still says "awaiting merge"), say where. The skill that runs the next stage will update it.

If several things are ready, recommend exactly one to do first and say why.
