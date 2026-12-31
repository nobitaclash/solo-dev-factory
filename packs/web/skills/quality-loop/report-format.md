# Reports and status

Stored at the repo root, outside any temporary worktree:

```
reports/quality-review/
├── .gitignore              ignores round-*/work/ and TESTING-LOCK
├── STATUS.md
├── ISSUE-TRACKER.md
├── round-01/ ... round-NN/
│   ├── desktop-review.md
│   ├── mobile-review.md
│   ├── functional-review.md
│   ├── consolidated-report.md
│   ├── implementation.md
│   ├── verification.md
│   └── work/               working files, ignored by Git
│       ├── (scripts, data, logs)
│       └── screenshots/
└── FINAL-REPORT.md
```

`.claude/hooks/tester-lock.sh on <round>` creates the round folder, its `work/` subfolder and the `.gitignore`.

## Deliverables and working files

- **Deliverables** are committed: the three testers' reports, the consolidated report, `implementation.md`, `verification.md`,
  and `STATUS.md`, `ISSUE-TRACKER.md`, `FINAL-REPORT.md`. Only these sit directly in the round folder and in `reports/quality-review/`.
- **Working files** are everything a tester produces to get there: drive scripts, data and measurement files, logs, screenshots.
  They go under the round's `work/` folder (screenshots in `work/screenshots/`) and Git ignores them, so a commit of a round holds only the deliverables.
- A report cites a screenshot by its file name, for example `work/screenshots/checkout-390.png`. Cited screenshots are local evidence:
  they stay on the machine that ran the round and are not committed unless the owner asks for them to be.
- Rounds written before `work/` existed keep their layout (`round-NN/screenshots/`); do not move them.

## Each issue

Issue ID (stable across rounds) · title · screen or function · severity · steps to reproduce ·
actual result · expected result · evidence (screenshot, log) · impact on the user · suggested fix.

Severity:
- **P0**: data loss or seriously wrong data, the app cannot be used.
- **P1**: a main function is broken, the business flow is blocked.
- **P2**: hard to use, easy to get wrong, a significant responsive or display defect.
- **P3**: interface detail, consistency, small improvement.

Keep four kinds apart: confirmed defect · UX problem with evidence · subjective suggestion · could not be tested.
Do not invent issues to make a report look thorough.

## ISSUE-TRACKER.md

Statuses: Open · Confirmed · In Progress · Fixed · Verified · Reopened · Rejected · Deferred · Blocked.
`Verified` on a P0/P1 issue names the test that reproduces it.

## STATUS.md (updated after every phase)

Current round and phase · done · in progress · remaining · branch and worktree in use ·
latest commit · PR · unresolved problems.

## FINAL-REPORT.md

Quality before and after · counts by round and severity · issues fixed and verified ·
main improvements on desktop, mobile and function · screens and functions tested · what could not be tested ·
what remains and why · commits and PRs · readiness for release · next work in priority order.
