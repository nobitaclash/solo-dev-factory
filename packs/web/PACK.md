# Web pack

Adds the two stages that depend on the kind of product, for web apps.

| Stage | Command | What it does |
|---|---|---|
| 2. Direction | `/mockup <slug>` | Two runnable mockups, screenshots at desktop and mobile sizes, you pick one |
| 4. Quality | `/quality-loop [rounds] [scope]` | Up to five rounds: three testers (desktop, mobile, functional), one fixer, re-verification, one PR per round |

Sub-agents: `desktop-reviewer`, `mobile-reviewer`, `functional-qa`, `quality-fixer`.

Enforced by a hook: while testers run, nobody can edit files outside `reports/quality-review/` (`hooks/tester-write-lock.sh`).
`/quality-loop` creates the marker `reports/quality-review/TESTING-LOCK` before calling the testers and deletes it when they have returned;
the hook is active while that marker exists. It is registered in `settings.json` by the installer (this pack's `settings.json`), not in the agents' files.
The lock is a time window, not a check on who is writing: it stops every agent in the repo. It covers the file-editing tools; shell commands are not covered.
A marker left behind by an interrupted run keeps blocking edits: the session-start output names it, and deleting it lifts the lock.

Reports live in `reports/quality-review/`. An interrupted run resumes from `STATUS.md` and `ISSUE-TRACKER.md` there.
