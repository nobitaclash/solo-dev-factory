# Reports and status

Stored at the repo root, outside any temporary worktree:

```
reports/quality-review/
├── STATUS.md
├── ISSUE-TRACKER.md
├── round-01/ ... round-NN/
│   ├── desktop-review.md
│   ├── mobile-review.md
│   ├── functional-review.md
│   ├── consolidated-report.md
│   ├── implementation.md
│   ├── verification.md
│   └── screenshots/
└── FINAL-REPORT.md
```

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
