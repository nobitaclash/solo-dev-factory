# Feature map

What a user of solo-dev-factory can do, and how to prove each one works.

| Feature | File | Drive | Driven so far |
|---|---|---|---|
| Install into a repo | [install.md](install.md) | `drive.sh install`, `drive.sh install-merge` | yes |
| Uninstall from a repo | [install.md](install.md) | `drive.sh uninstall` | yes |
| Block pushes to main | [push-guard.md](push-guard.md) | `drive.sh push-guard` | yes |
| Lock acceptance tests | [test-lock.md](test-lock.md) | `drive.sh test-lock` | yes |
| Lock writes while testers run (web pack) | [tester-lock.md](tester-lock.md) | `drive.sh tester-lock` | yes, by script and once in a live session (2026-12-30, a sub-agent's write) |
| Resume state and show project settings at session start | [resume-status.md](resume-status.md) | by hand, see the file | covered by `tests/run.sh` only |

Not on the map because no script can drive them: the skills (`/spec`, `/build`, ...) and sub-agents. Proving those needs a real Claude Code session at the root of a repo with solo-dev-factory installed.
