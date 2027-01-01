# Skill wording from the first full run on a real project

- **Slug:** live-run-lessons
- **Status:** Awaiting approval
- **Risk:** low (wording of four skills and one status convention; no script, hook, lock or installer behavior changes)
- **Direction:** not needed

## Problem

The pipeline ran end to end on a real web product for the first time (`/spec`, `/build`, `/quality-loop`, one feature, merged). It worked, but in seven places the coordinator had to decide something the skills do not say. Each decision is one a different agent could take differently, or get wrong:

1. `/build` never says that acceptance tests for a web product need the app running and a signed-in session. The coordinator started the app with the project's `verify-app` skill and handed the address and session to both sub-agents by hand.
2. `/quality-loop` starts three testers in parallel on one app and says nothing about test data. The functional tester changes data (order statuses); the two interface testers need it to stand still. The coordinator gave the functional tester its own account.
3. "One branch and one PR per round" does not say what the PR targets when the feature under review is not merged yet.
4. The stop rule says "no valid P0-P2 issue". The round found a real P2 whose fix is a new interface decision for the owner. The coordinator read the rule as "none that can be fixed without the owner" and stopped; the skill does not say so.
5. The project already had `round-01` and `round-02` folders from single-tester trials but no `STATUS.md`. The skill only covers "STATUS.md exists".
6. A feature's row in `product/STATE.md` is written before the merge and says "awaiting merge" forever after it (the kit's own `tester-work-files` row does today).
7. The spec claimed the defect at every screen size; the desktop size already behaved correctly. The test writer found out, after approval.

## What it does

Changes wording only, in the skills that ship with the kit:

- **`/build`**: when the project has a `verify-app` skill and the acceptance scenarios need the running app, launch the app with it before the tests are written, give the test writer and the builder the address and how to get a signed-in session, and stop what was started at the end of the stage. Without a `verify-app` skill, say so and point to `/verify-setup`.
- **`/quality-loop`**:
  - Test data: a tester that changes data works in its own account or data set; testers that share one treat it as read-only. The coordinator says which is which when it calls them.
  - PR target: reviewing a feature that is not merged yet, the round branch starts from the feature's branch and its PR targets that branch; reviewing the product as merged, it starts from and targets the default branch.
  - Owner decisions: an issue whose fix needs a product or interface decision gets status `Blocked` with the question for the owner, does not count toward running another round, and is listed first in the final report.
  - Round numbering: with no `STATUS.md`, the first round takes the number after the highest existing `round-NN` folder, and earlier folders are left as they are.
- **`/spec`**: before the acceptance scenarios are written, check in the code or the running product where the behavior already exists (other screen sizes, roles, entry points) and write the scope accordingly.
- **Status row after merge** (`pipeline.md`, `/build`, `/quality-loop`): the last commit before a PR is merged sets the feature's row to its final state (`done`, with the PR number); when the user will merge by hand, the row says `awaiting merge` and `/next-step` treats a row whose PR is merged as done.
- The kit's own `product/STATE.md`: the `tester-work-files` row is corrected to `done | merged` (PR #10).

## Out of scope

- No new script, hook or lock; `install.sh` is unchanged.
- No automatic creation of test accounts or data; the kit only says who needs their own.
- No change to what severity levels mean or to the tester agents' report format.
- `/next-step` does not call GitHub to find out whether a PR is merged; it reads what the row says and, if it says `awaiting merge`, tells the user to merge or to say that it is merged.
- No Vietnamese translation of the skills.

## Biggest assumption

Wording is enough: an agent that reads the changed skills takes these decisions the same way without a script enforcing them. Earliest check: AC-12, a fresh agent answering from the installed skills alone.

## Acceptance scenarios

Document checks are made on the installed files of a fresh target (`install.sh --pack web`), loosely: the named words within a few lines of each other, not exact sentences.

| ID | Situation | Action | Expected result |
|---|---|---|---|
| AC-1 | Fresh target with the web pack | Read the installed `build` skill | Before the step that writes acceptance tests it mentions `verify-app`, launching the app, and giving the address and session to the test writer and the builder; it mentions stopping what was started |
| AC-2 | Same | Read the installed `build` skill | It says what to do when no `verify-app` skill exists and names `/verify-setup` |
| AC-3 | Same | Read the installed `quality-loop` skill | It says a tester that changes data uses its own account or data, and shared data is read-only |
| AC-4 | Same | Read the installed `quality-loop` skill | It names both PR targets: the feature's branch for an unmerged feature, the default branch otherwise |
| AC-5 | Same | Read the installed `quality-loop` skill and `report-format.md` | An issue needing the owner's decision is `Blocked`, does not count toward another round, and comes first in the final report |
| AC-6 | Same | Read the installed `quality-loop` skill | Without `STATUS.md`, numbering continues after the highest existing `round-NN` folder and earlier folders are left alone |
| AC-7 | Fresh target, core only | Read the installed `spec` skill | Before the scenarios it asks to check where the behavior already exists, naming screen sizes |
| AC-8 | Fresh target, core only | Read the installed `pipeline.md`, `build` and `next-step` skills | The row is set to its final state in the last commit before a merge; `awaiting merge` is what a hand merge leaves; `next-step` says what to do with such a row |
| AC-9 | (error path) Fresh target with `--pack none` | Read the installed `build` skill | The `verify-app` wording is there and does not require the web pack; no installed file refers to a file that is not installed (`tester-lock.sh`, `quality-loop`) as if present |
| AC-10 | The kit repo itself | Read `product/STATE.md` | The `tester-work-files` row says `done` and names PR #10; no row of a merged PR says `awaiting merge` |
| AC-11 | After the change | Run every existing acceptance script and `tests/run.sh` | All pass as before |
| AC-12 | (live) The real project used for the run, with the branch installed | A fresh sub-agent, given only the installed skills, is asked four questions: what it does before writing acceptance tests there; which account a data-changing tester uses; where a round's PR goes for an unmerged feature; whether a P2 that needs the owner's decision triggers another round | All four answers match this spec; recorded in the PR |

## Data and compatibility

No stored format changes. A project with the previous version keeps working; reinstalling replaces the skill files (the installer's preview lists them).

## Cost and dependencies

None.

## Open questions

None.
