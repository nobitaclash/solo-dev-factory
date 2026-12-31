---
name: quality-loop
description: Run rounds of testing and improvement on a web product's UX/UI and functionality, desktop and mobile - three independent testers, one separate fixing agent, re-verification, then a PR per round. Stage 4 (quality) of the pipeline, web pack.
argument-hint: "[max rounds, default 5] [focus or scope, optional]"
disable-model-invocation: true
---

# Quality improvement rounds

What the user typed: `$ARGUMENTS`
- The first number, if any, is the maximum number of rounds. Otherwise 5.
- Any remaining text is the scope or focus, for example "checkout screens only".

You coordinate the sub-agents, hold the quality bar, and carry the work through. Do not wait for confirmation between rounds.

## Three rules

1. **One branch and one PR per round.** Work on `quality/round-NN`, push it, open or update the PR. The user merges.
2. **A fixed P0/P1 issue comes with a test that reproduces it.** Without the test its status is `Fixed`, not `Verified`.
3. **Stop early.** When a round finds no valid P0-P2 issue, finish. Do not run rounds to reach the count, and do not make changes to have something to show.

## Preparation (once, before round 1)

- If `reports/quality-review/STATUS.md` exists: continue from it and `ISSUE-TRACKER.md`. Do not start over.
- Read AGENTS.md, CLAUDE.md, the product docs, business rules, UX philosophy and design system.
- If `.claude/skills/verify-app/SKILL.md` exists, use it to launch and drive the app. If not, read `.claude/skills/verify-setup/SKILL.md` and follow it first.
- Run build, lint and tests and record pre-existing failures before changing anything.
- Run `.claude/hooks/project-settings.sh` to get `check_command`. If it exits non-zero, stop and show its message.
- Run `.claude/hooks/project-rules.sh quality` and follow what it prints, the project's own rules: they win over this skill, except over the kit's locks, guards and the user's approvals (pipeline.md). If it exits non-zero, stop and show its message.
- If the running environment is connected to real data: do not test writes or deletes, and record a blocker.
- Create the report folder described in [report-format.md](report-format.md).

Without design docs, rely on common UX conventions and the product's own consistency. Do not invent business requirements.

## Each round

Focus per round: see [rounds.md](rounds.md).

**A. Test.** First switch the tester write lock on: run `.claude/hooks/tester-lock.sh on <round>`. It creates the round folder with its
`work/` subfolder, makes sure Git ignores the working files, and creates the marker file `reports/quality-review/TESTING-LOCK`.
While the marker exists, a project hook refuses every file edit outside `reports/quality-review/`, for every agent in this repo,
so the testers cannot touch source. If the command exits non-zero, stop and show its message.
Then call three sub-agents with fresh context: `desktop-reviewer`, `mobile-reviewer`, `functional-qa`.
Give each one: the running app's address, test accounts, the round's focus, the user's scope, the absolute path of its report file,
and the absolute path of the round's `work/` folder, where its scripts, data, logs and screenshots go.
Do not give them earlier rounds' conclusions at this point; once they have explored, send the list of issues to regression-check.
When the testers have returned, run `.claude/hooks/tester-lock.sh off` before step B; it removes the marker `reports/quality-review/TESTING-LOCK` and nothing else.
Run it also when a tester fails or the round is interrupted, and on resuming a run that left the lock on
(`.claude/hooks/tester-lock.sh status` tells): until the marker is gone nobody, the fixer included, can edit source.

**B. Consolidate.** Merge the three reports and the still-open issues, remove duplicates, compare with the docs, find root causes, prioritize,
update `ISSUE-TRACKER.md`, write `consolidated-report.md`. No valid P0-P2 issue left: apply rule 3.

**C. Fix.** Call the `quality-fixer` sub-agent (one code-writing agent at a time) with the confirmed issues and the branch name.

**D. Verify.** Check it yourself, not from the fixer's report: read the diff; run build, lint, type check and tests;
drive each fixed issue again on desktop and mobile; regression-check related areas; read the console and network output.
When `check_command` is set, run it after each fixing round and record its real exit code; a non-zero exit means the round is not done.
Run the commands the project's rules list for this stage the same way: a failing one means the round is not done.
Anything still broken goes back to step C within the same round (it does not count as a new round).

**E. Integrate.** Commit: only the deliverables of the round are committed (the reports; see [report-format.md](report-format.md));
the round's `work/` folder and the lock marker are ignored by Git, so do not force-add them. Sync with the latest main, rerun the checks, push the branch, open or update the PR,
and record the commit hash and PR link in the report. If `product/STATE.md` exists, update the related feature's row
(stage `quality`, status `awaiting merge`, PR number). Stop the browsers, dev servers and temporary worktrees you started; touch nothing outside this task.

**F. Short report** to the user (issues found, valid, duplicate, fixed, verified, remaining; build and test results; commit and PR),
update `STATUS.md`, then start the next round.

## Machine resources

Check memory before calling testers. Under 70% used: up to three testers in parallel. 70-85%: reduce toward running them one at a time. Above 85%: free resources first.
Share one dev server; give each tester its own browser context.

## Finishing

Finish when the rounds run out or under rule 3. Write `FINAL-REPORT.md` as described in [report-format.md](report-format.md).
If the same class of issue appeared in two or more rounds, say so in the final report and suggest `/correct` for it.
If something needs the user's decision: record a blocker and continue with whatever does not depend on it.
