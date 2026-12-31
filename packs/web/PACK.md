# Web pack

Adds the two stages that depend on the kind of product, for web apps.

| Stage | Command | What it does |
|---|---|---|
| 2. Direction | `/mockup <slug>` | Two runnable mockups, screenshots at desktop and mobile sizes, you pick one |
| 4. Quality | `/quality-loop [rounds] [scope]` | Up to five rounds: three testers (desktop, mobile, functional), one fixer, re-verification, one PR per round |

Sub-agents: `desktop-reviewer`, `mobile-reviewer`, `functional-qa`, `quality-fixer`.

Enforced by a hook: while testers run, nobody can edit files outside `reports/quality-review/` (`hooks/tester-write-lock.sh`).
`/quality-loop` switches the lock with `.claude/hooks/tester-lock.sh on <round>` before calling the testers and `.claude/hooks/tester-lock.sh off`
when they have returned (`hooks/tester-lock.sh`, a script, not a hook; `status` says whether the lock is on and for which round).
`on` creates the marker `reports/quality-review/TESTING-LOCK` and `off` removes it; the hook is active while that marker exists. It is registered in `settings.json` by the installer (this pack's `settings.json`), not in the agents' files.
The lock is a time window, not a check on who is writing: it stops every agent in the repo. It covers the file-editing tools; shell commands are not covered.
A marker left behind by an interrupted run keeps blocking edits: the session-start output names it, and `.claude/hooks/tester-lock.sh off` (or deleting it) lifts the lock.

Reports live in `reports/quality-review/`. An interrupted run resumes from `STATUS.md` and `ISSUE-TRACKER.md` there.
A round's deliverables (the reports) are committed. The testers' working files (scripts, data, logs, screenshots) go under
`reports/quality-review/round-NN/work/`; `tester-lock.sh on` makes `reports/quality-review/.gitignore` ignore `round-*/work/` and `TESTING-LOCK`,
adding only the lines that are missing. Screenshots cited in a report are local evidence: they stay on the machine that ran the round
unless you ask for them to be committed. A linter that follows Git's ignore rules skips the working files; one that does not must exclude `reports/` itself.
