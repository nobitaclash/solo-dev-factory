# Preview an install before it changes anything

- **Slug:** install-preview
- **Status:** Approved (2026-12-31)
- **Risk:** medium (changes one approved behavior of the installer; a preview that writes anything would be the opposite of its purpose)
- **Direction:** not needed

## Problem

Someone adding the kit to a project that already has a `.claude/` folder cannot see what the installer will do before it does it. The installer overwrites files of the same name and rewrites `settings.json`; the only way to find out which is to run it and read `git status`. On the first real project (FloraMax) the first command tried was `./install.sh <repo> --dry-run`, and it was refused.

## What it does

`./install.sh --dry-run <repo> [--pack web|none]` prints what an install would do and changes nothing:

1. how many files it would add, each listed by its path below `.claude/`;
2. which existing files it would replace because their content differs, each listed and marked, with a note that edits to them would be lost;
3. how many files are already identical;
4. what happens to `settings.json`: created, or merged into the existing one; if the existing file is not valid JSON, it says the install would stop there;
5. that a manifest would be written.

It exits 0. `--uninstall --dry-run` keeps working as today.

## Out of scope

- Listing the individual deny rules and hook entries that would be added to `settings.json`.
- A way to keep a locally edited file during install (the preview only warns).
- Any change to what a real install or uninstall does.
- Colors, or a machine-readable (JSON) output.

## Biggest assumption

That a list of added and replaced files is enough to decide whether to install. Test: read the preview for FloraMax before and after its install and check that it would have answered "is anything of mine overwritten?".

## Acceptance scenarios

This spec replaces AC-10 of `installer-uninstall` ("`--dry-run` without `--uninstall` fails with a usage message"). That test is changed, by the coordinator, in the same commit as the new acceptance tests, before the lock.

| ID | Situation | Action | Result that must be visible |
|---|---|---|---|
| AC-1 | A Git repo with no `.claude/` folder | `./install.sh --dry-run <repo>` | Exit 0; the output says nothing was changed, names the number of files to add and lists `skills/spec/SKILL.md` and `hooks/tester-write-lock.sh`; says `settings.json` would be created; the repo still has no `.claude/` folder |
| AC-2 | Same repo | `./install.sh --dry-run <repo> --pack none` | The list has no file of the web pack (no `skills/quality-loop/SKILL.md`, no `hooks/tester-write-lock.sh`) |
| AC-3 | A repo where the kit is installed and nothing was edited | `./install.sh --dry-run <repo>` | "add 0 files", "replace 0 files", and the number of identical files equals the number of files a fresh install adds |
| AC-4 | Installed repo where the user edited `.claude/skills/spec/SKILL.md` | `./install.sh --dry-run <repo>` | That path is listed as a file that would be replaced; the file's content is unchanged afterwards |
| AC-5 | A repo whose `.claude/settings.json` holds the user's own allow list and hook | `./install.sh --dry-run <repo>` | The output says the settings would be merged; `settings.json` is byte-identical afterwards |
| AC-6 | (failure path) A repo whose `.claude/settings.json` is not valid JSON | `./install.sh --dry-run <repo>` | The output says the install would stop at `settings.json`; the file is unchanged; a real install on the same repo exits non-zero and leaves `settings.json` unchanged, as today (today it has already copied the kit files by then; changing that is out of scope) |
| AC-7 | Any of the repos above | Compare every file and folder of the repo before and after the dry run (names, content, modes) | No difference at all, the manifest included |
| AC-8 | Installed repo | `./install.sh --uninstall --dry-run <repo>` | Same output and exit code as before this change; the other 12 `installer-uninstall` acceptance tests pass unchanged |
| AC-9 | (edge) `--dry-run` given after the path, and a path that does not exist | `./install.sh <repo> --dry-run`; `./install.sh --dry-run /no/such/dir` | The first behaves like AC-1; the second exits non-zero with the usage message |
| AC-10 | The preview said N files would be added to an empty repo | Run the real install, then count files below `.claude/` other than `settings.json` and the manifest | The count equals N |

## Data and compatibility

No stored format changes. One behavior changes: `--dry-run` without `--uninstall` used to be a usage error and now previews. Nothing is known to depend on the error. Rollback: revert the commit.

## Cost and dependencies

None.

## Open questions

None.
