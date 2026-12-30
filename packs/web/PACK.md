# Web pack

Adds the two stages that depend on the kind of product, for web apps.

| Stage | Command | What it does |
|---|---|---|
| 2. Direction | `/mockup <slug>` | Two runnable mockups, screenshots at desktop and mobile sizes, you pick one |
| 4. Quality | `/quality-loop [rounds] [scope]` | Up to five rounds: three testers (desktop, mobile, functional), one fixer, re-verification, one PR per round |

Sub-agents: `desktop-reviewer`, `mobile-reviewer`, `functional-qa`, `quality-fixer`.

Enforced by a hook: the three testers can only write inside `reports/quality-review/` (`hooks/reports-only-write.sh`).
This covers the file-writing tools; shell commands are not covered yet. The hook is declared in the tester agents' own files, and a hook declared that way did not fire in the one session where it was probed, so treat it as unverified.

Reports live in `reports/quality-review/`. An interrupted run resumes from `STATUS.md` and `ISSUE-TRACKER.md` there.
