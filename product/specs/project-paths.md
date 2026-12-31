# Use a project's own folders and check command

- **Slug:** project-paths
- **Status:** Approved (2026-12-31)
- **Risk:** medium (touches every core skill's wording and the state file format; a wrong path could make an agent write specs into the wrong folder)
- **Direction:** not needed

## Problem

The skills assume every project keeps specs in `product/specs/` and chosen directions in `product/direction/`, and they leave "run the tests" to the agent's guess. A project with history already has its own places: FloraMax keeps plans in `docs/plans/`, approved mockups in `docs/design/`, and one command, `scripts/check-all.sh`, that its rules require before anything is reported done. Installed there, the kit would start a second, parallel set of folders and could report "tests pass" without running the project's real check. Today the only setting a project can change is `acceptance_dir`.

## What it does

1. `product/STATE.md` stays the one fixed file. Above its table it may hold these settings, one per line, each optional:

   ```
   acceptance_dir: tests/acceptance
   specs_dir: docs/plans
   direction_dir: docs/design
   check_command: scripts/check-all.sh
   ```

   Defaults when a line is missing: `tests/acceptance`, `product/specs`, `product/direction`, and no check command.
2. A small script shipped with the core, `.claude/hooks/project-settings.sh`, prints the four resolved values for the current project, so skills and people read them the same way.
3. `/spec` writes the spec into `specs_dir`; `/mockup` writes directions into `direction_dir`; `/build` reads from both.
4. When `check_command` is set, `/build` runs it in its verify step, in addition to the acceptance tests, reports its real exit code, and does not open the PR while it fails. `/quality-loop` runs it after each fixing round.
5. At session start the state summary shows the settings that differ from the defaults.
6. A setting that points outside the repo, or a `specs_dir`/`direction_dir` equal to `acceptance_dir`, is refused: the script names the line and exits non-zero, and the skills stop instead of guessing.

## Out of scope

- Moving `product/STATE.md` or the lock markers (`product/TEST-LOCK`, `reports/quality-review/TESTING-LOCK`) elsewhere.
- Detecting a project's folders automatically, or filling in the settings on install; the README shows how to set them by hand.
- Adapting to a project's own spec template, file naming (`YYYY-MM-DD-<id>.md`) or approval gates; the kit's template and `<slug>.md` names are still used inside the chosen folder.
- Moving specs that already exist when a setting changes.
- A separate setting for the reports folder of `/quality-loop`.

## Biggest assumption

That pointing the kit at a project's folders and check command is enough for the two processes to live together, without also adopting the project's file naming and gates. Earliest test: set the three lines in FloraMax and run `/spec` and `/build` for one small backlog task there.

## Acceptance scenarios

| ID | Situation | Action | Result that must be visible |
|---|---|---|---|
| AC-1 | Installed repo, `product/STATE.md` has no settings lines | Run `.claude/hooks/project-settings.sh` | Exit 0; prints `acceptance_dir: tests/acceptance`, `specs_dir: product/specs`, `direction_dir: product/direction`, and `check_command:` with an empty value |
| AC-2 | `STATE.md` holds `specs_dir: docs/plans`, `direction_dir: docs/design`, `check_command: scripts/check-all.sh --js-only` | Run the script | Prints exactly those three values (the command with its argument intact) and the default `acceptance_dir` |
| AC-3 | Installed repo with no `product/STATE.md` at all | Run the script | Exit 0 and the four defaults |
| AC-4 | (failure path) `specs_dir: ../elsewhere`, and separately `specs_dir: /etc` | Run the script | Exit non-zero; the message names `specs_dir` and says the folder must be inside the repo; no values are printed as valid |
| AC-5 | (failure path) `specs_dir: tests/acceptance` with the default `acceptance_dir` | Run the script | Exit non-zero; the message says specs and acceptance tests cannot share a folder |
| AC-6 | (edge) Settings lines with extra spaces, a trailing slash (`docs/plans/`), Windows line endings, and a settings-like line inside the table | Run the script | Values come out trimmed and without the trailing slash; the line inside the table is ignored |
| AC-7 | `STATE.md` with `specs_dir: docs/plans` and a leftover `product/TEST-LOCK` | Run the session-start hook | The output shows `specs_dir: docs/plans`; with no settings lines it shows no settings block |
| AC-8 | `acceptance_dir: test/e2e` set, `product/TEST-LOCK` present | Write to `test/e2e/a.spec.ts` and to `tests/acceptance/a.spec.ts` through the test lock hook | The first is blocked, the second allowed: the existing hook and the script agree on `acceptance_dir` |
| AC-9 | The installed core skills `/spec`, `/build`, `/next-step` and the web pack's `/mockup`, `/quality-loop` | Read their text | None of them names `product/specs/` or `product/direction/` as the place to write, except as the stated default; each says to take the folders from `project-settings.sh`; `/build` and `/quality-loop` say to run `check_command` when set and to stop on a non-zero exit |
| AC-10 | `./install.sh <repo> --pack none`, then `--uninstall` | Check the script | Installed and executable after install; removed by uninstall; the existing installer acceptance tests pass unchanged |
| AC-11 | (live) FloraMax with the three lines set | Run `/spec` for one small task | The spec file appears under `docs/plans/`, nothing is created under `product/specs/`; recorded in the PR |

## Data and compatibility

`product/STATE.md` gains three optional lines. A state file written by the current version has none of them and resolves to today's folders, so existing projects behave as before. A project that sets them and then goes back to an older kit version would have its settings ignored (specs written to `product/specs/` again); nothing is lost. Rollback: revert the commit and remove the lines.

## Cost and dependencies

None.

## Open questions

None.
