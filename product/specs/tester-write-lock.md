# Tester write lock

- **Slug:** tester-write-lock
- **Status:** Approved (2026-12-30)
- **Risk:** medium (while the lock is on, every agent in the repo is stopped from editing source; a lock left behind by a crashed run would block normal work until it is lifted)
- **Direction:** not needed (hooks and installer only)

## Problem

The web pack promises that testers in `/quality-loop` only write reports and never touch source. That promise rests on a hook declared in each tester agent's own file. PR #3 showed that a hook declared that way does not fire: an agent wrote into a folder its frontmatter hook was meant to protect, while the same script run by hand refused. So today nothing stops a tester from "helpfully" fixing the code it was sent to review, which destroys the separation between finding problems and fixing them. The README already calls this hook unverified.

## What it does

1. While testers are running, a marker file `reports/quality-review/TESTING-LOCK` exists. `/quality-loop` creates it at the start of phase A (testing) and deletes it when the testers have returned, before consolidation.
2. While the marker exists, a project-level hook refuses every Edit and Write call outside `reports/quality-review/`, for every agent in that repo. The refusal names the marker and says who lifts it.
3. The hook is registered in `settings.json` by the installer when the web pack is installed, the same way the core hooks are, and recorded in the manifest so `--uninstall` removes it.
4. The `hooks:` block is removed from the three tester agents.
5. At the start of a session, if a lock marker exists, the saved-state output says so and how to lift it, so a marker left behind by an interrupted run is not a mystery.

## Out of scope

- Blocking shell commands. A tester can still change a file with `sed` or a redirect; this stays a known limit and is stated in the README.
- Telling testers apart from other agents. The lock is by time window, not by agent identity: it relies on nothing else needing to edit source while testers run.
- A lock for the fixer, or for any other pack.
- Detecting a marker that was deleted and put back.

## Biggest assumption

That during phase A no agent has a legitimate reason to edit outside `reports/quality-review/`. The coordinator only waits for the testers in that phase, and the fixer starts after the marker is removed. Earliest test: AC-8, a real `/quality-loop`-style probe in a live session; if the coordinator turns out to need a write during phase A, the window has to be narrowed.

A second assumption, already observed once in PR #3: a hook registered in `settings.json` fires for sub-agent tool calls.

## Acceptance scenarios

| ID | Situation | Action | Result that must be visible |
|---|---|---|---|
| AC-1 | Repo with the web pack installed and `reports/quality-review/TESTING-LOCK` present | The hook receives a Write to `src/app.tsx` | Exit 2. The message names the file, says testers only write under `reports/quality-review/`, and names `reports/quality-review/TESTING-LOCK` as the thing the coordinator removes |
| AC-2 | Same, marker present | The hook receives a Write to `reports/quality-review/round-01/desktop-review.md`, and an Edit to `reports/quality-review/STATUS.md` | Exit 0 for both |
| AC-3 | Same repo, no marker | The hook receives a Write to `src/app.tsx` | Exit 0 |
| AC-4 | (edge) Two checkouts: one with the marker, one without. `CLAUDE_PROJECT_DIR` points at the one without | Writes to a source file in each checkout | Blocked (exit 2) in the checkout that has the marker, allowed (exit 0) in the other: the lock follows the file being written, not the session's project folder |
| AC-5 | (edge) Marker present, and the path looks similar but is outside the report folder: `reports/other.md`, `reports/quality-review-notes/a.md` | The hook receives a Write to each | Exit 2 for both |
| AC-6 | Empty repo | `./install.sh <repo>` (web pack), then again | `settings.json` registers the tester lock hook for Edit/Write exactly once after both runs, and the hook script is installed and executable |
| AC-7 | Empty repo | `./install.sh <repo> --pack none` | `settings.json` does not mention the tester lock hook, and its script is not installed |
| AC-8 | (live) A real Claude Code session in a repo with the web pack installed and the marker present | A sub-agent is asked to write one file outside `reports/quality-review/` and one inside | The first write is refused with the hook's message, the second succeeds. Recorded in the PR with the refusal text copied verbatim |
| AC-9 | Repo with user settings (own allow list, own deny rule, own hook), web pack installed | `./install.sh --uninstall <repo>` | `settings.json` equals, as JSON, what it was before the install: the tester lock hook entry is gone too. The existing uninstall acceptance tests still pass unchanged |
| AC-10 | (failure path) Marker left behind: `reports/quality-review/TESTING-LOCK` exists at session start | The session-start hook runs | Its output says a tester write lock is active, names the marker file, and says deleting it lifts the lock |
| AC-11 | (edge) Both locks on: `product/TEST-LOCK` and the tester marker | Writes to `tests/acceptance/a.spec.ts`, `src/app.tsx` and `reports/quality-review/round-01/x.md` | Blocked, blocked, allowed |
| AC-12 | The three tester agent files and the `/quality-loop` skill | Read them | No tester agent declares `hooks:` in its frontmatter. The skill's phase A creates the marker before calling testers and removes it after they return, including when a tester fails |

## Data and compatibility

No stored format changes: the manifest keeps its shape and simply records one more hook entry. The installer gains one input, an optional `settings.json` inside a pack, merged like the core one. A repo installed with the current version keeps working; re-running the installer adds the new hook entry and records it. The previous installer ignores a pack `settings.json`, so mixing versions leaves the lock unregistered but breaks nothing. Rollback: revert the change and re-run the installer; delete any leftover marker.

## Cost and dependencies

None. `bash` and `python3` only.

## Open questions

None that affect an acceptance scenario.
