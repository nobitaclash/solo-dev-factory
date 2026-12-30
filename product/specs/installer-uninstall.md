# Uninstall from a repo

- **Slug:** installer-uninstall
- **Status:** Approved (2026-12-30)
- **Risk:** high (deletes files and edits settings inside the user's repo)
- **Direction:** not needed (command-line only, nothing to choose between visually)

## Problem

Someone who tries solo-dev-factory and decides against it has no clean way back. The installer copies about thirty files into `.claude/` and merges entries into `.claude/settings.json`, next to the user's own skills, hooks and settings. Nothing records which files and entries came from the installer, so today they have to pick them out by hand, and the push-blocking hook stays active until they find it.

## What it does

1. Every install writes a manifest, `.claude/solo-dev-factory.manifest.json`, listing each file it installed with a checksum, and each deny rule and hook it added to `settings.json` (only the ones that were not already there).
2. `./install.sh --uninstall <repo>` reads that manifest and removes exactly what it lists: the files, the settings entries, any folder it leaves empty, and finally the manifest itself. It prints what it removed.
3. A file the user changed after installing is kept, and named in the output with the reason.
4. `./install.sh --uninstall --dry-run <repo>` prints what would be removed and what would be kept, and changes nothing.

## Out of scope

- Removing what the pipeline generated while in use: `product/`, `reports/`, the `verify-app` skill, rows in `CLAUDE.md`.
- Removing a single pack while keeping the core.
- Uninstalling from a repo that was installed before this feature existed without re-running the installer first (see AC-5).
- An `--update` or version-check command.

## Biggest assumption

That a manifest written at install time is enough to tell "ours" from "theirs" in every case, including a settings entry the user already had before installing. Earliest test: AC-3, which installs into a repo that already contains one of our deny rules and checks it survives the uninstall.

## Acceptance scenarios

| ID | Situation | Action | Result that must be visible |
|---|---|---|---|
| AC-1 | Empty repo, installed with the default pack | `./install.sh --uninstall <repo>` | Exit 0. No installed skill, agent, hook or guide file remains. Folders left empty are gone. The manifest is gone. The output lists the removed files |
| AC-2 | Repo with the user's own skill, agent, hook script and a `verify-app` skill in `.claude/`, then installed | Uninstall | Exit 0. All four of the user's items are still there, byte for byte |
| AC-3 | `settings.json` already had an `allow` list, the user's own deny rule, the user's own hook, and one deny rule identical to one of ours (`Bash(sudo *)`), then installed | Uninstall | `settings.json` is equal, as JSON, to what it was before the install: the user's entries and the shared `Bash(sudo *)` rule remain, every entry the installer added is gone |
| AC-4 | Installed, then the user edited one installed file | Uninstall | Exit 0. The edited file is kept and named in the output as modified. Everything else is removed. The manifest is removed |
| AC-5 | (failure path) Repo with a `.claude/` folder but no manifest | Uninstall | Non-zero exit. The message says no manifest was found and that re-running the installer creates one. No file in the repo has changed |
| AC-6 | Installed | `./install.sh --uninstall --dry-run <repo>` | Exit 0. The output lists what would be removed. No file in the repo has changed, the manifest included |
| AC-7 | (edge) Installed twice in a row | Uninstall | Same end state as AC-1: the second install did not duplicate or lose manifest entries |
| AC-8 | (edge) Installed, uninstalled | `./install.sh <repo>` again | Exit 0, a complete install with a fresh manifest, and a following uninstall again reaches the AC-1 end state |
| AC-9 | (edge) Installed; `settings.json` contained nothing before the install | Uninstall | `settings.json` holds no deny rules and no hooks from the installer. Empty `permissions` or `hooks` sections left behind are acceptable; the file is valid JSON |
| AC-10 | (failure path) `--uninstall` with a missing target, or `--dry-run` without `--uninstall` | Run it | Non-zero exit and a usage message. Nothing is installed or removed |

## Data and compatibility

One new file in the target repo: `.claude/solo-dev-factory.manifest.json`. Older versions of the installer ignore it, so mixing versions cannot corrupt anything. Repos installed before this feature have no manifest; re-running the new installer there creates one, but it can only record settings entries it adds on that run, so entries added by the older install are treated as the user's and stay (documented in the README). Rollback: revert the change; a leftover manifest is inert.

## Cost and dependencies

None. `bash` and `python3` only, as today.

## Open questions

None that affect an acceptance scenario.
