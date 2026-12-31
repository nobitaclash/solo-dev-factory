# Point other agents at the kit from AGENTS.md

- **Slug:** agents-pointer
- **Status:** Approved (2026-12-31)
- **Risk:** medium (the installer edits a file of the user's outside `.claude/`; a wrong edit or an incomplete removal would damage the project's own instructions)
- **Direction:** not needed

## Problem

The kit installs into `.claude/`, which only Claude Code reads. Many projects keep their working rules in `AGENTS.md`, read by every agent tool; FloraMax does, and keeps its other skills under `.agents/skills/`. An agent that follows `AGENTS.md` there never learns that the pipeline, the state file or the verification skill exist, and a person reading `AGENTS.md` sees nothing about them either. Today the owner has to write that pointer by hand and remember to remove it on uninstall.

## What it does

1. When the target repo has an `AGENTS.md` at its root, the installer adds one short block to the end of it, between two marker comments. The block says, in a table: what the pipeline is and where its state lives (`product/STATE.md`), and which file to read for each job (write a spec, build, verify the running app, find the next step), each a path under `.claude/`. For the installed pack it adds that pack's rows.
2. Running the installer again replaces the block in place: one block, never two, wherever the user moved it in the file.
3. Everything outside the markers is left byte-for-byte as it was.
4. `--dry-run` says whether the block would be added, replaced or is already current, or that there is no `AGENTS.md`.
5. `--uninstall` removes the block and the blank line the installer put before it; if the user changed the text inside the markers, it is kept and named, like a changed file.
6. A repo without `AGENTS.md` is not given one: the installer prints one line saying the pointer was skipped and why.

## Out of scope

- Creating `AGENTS.md`, or writing to `CLAUDE.md`, `.cursorrules` or any other tool's file.
- Copying or linking the skills into `.agents/skills/` or another tool's folder.
- Translating the block: it is written in English whatever the file's language.
- A flag to choose the file name or to switch the pointer off.
- Making the skills themselves work in tools other than Claude Code.

## Biggest assumption

That an agent which reads `AGENTS.md` and finds the pointer will actually open the named skill file and follow it. Earliest test: in FloraMax, ask a fresh agent that was given only `AGENTS.md` "what is the next step for this project" and see whether it reads `product/STATE.md` and the next-step skill.

## Acceptance scenarios

| ID | Situation | Action | Result that must be visible |
|---|---|---|---|
| AC-1 | A repo whose `AGENTS.md` has the owner's own text | `./install.sh <repo>` | `AGENTS.md` ends with one block between a begin and an end marker that both contain `solo-dev-factory`; the block names `product/STATE.md`, `.claude/skills/spec/SKILL.md`, `.claude/skills/build/SKILL.md`, `.claude/skills/next-step/SKILL.md` and `.claude/skills/quality-loop/SKILL.md`; every path it names exists in the repo, except `product/STATE.md` and `.claude/skills/verify-app/SKILL.md`, which the block says are created later |
| AC-2 | Same repo | Compare the part of `AGENTS.md` before the begin marker with the original file | Identical byte for byte, apart from at most one added blank line at the end |
| AC-3 | Same repo | Run the installer a second and a third time | Still exactly one begin and one end marker; the file is identical after the second and third runs |
| AC-4 | The owner moved the block to the middle of the file and added text after it | Run the installer again | The block is replaced where it stands; the text before and after it is unchanged; no second block appears at the end |
| AC-5 | A repo with `AGENTS.md` | `./install.sh <repo> --pack none` | The block has no row for a web pack skill (no `quality-loop`, no `mockup`) |
| AC-6 | A repo with no `AGENTS.md` | `./install.sh <repo>` | Exit 0; no `AGENTS.md` is created; the output has one line saying the pointer was skipped because there is no `AGENTS.md` |
| AC-7 | Installed repo with the block, nothing edited | `./install.sh --uninstall <repo>` | `AGENTS.md` is byte-identical to the file before the first install; the other uninstall acceptance tests pass unchanged |
| AC-8 | (edge) The owner edited a line inside the markers | `--uninstall --dry-run`, then `--uninstall` | Both name the block in `AGENTS.md` as changed and kept; the file is not modified; the rest of the uninstall happens |
| AC-9 | (failure path) `AGENTS.md` holds a begin marker and no end marker, or two begin markers | `./install.sh <repo>` | The installer does not touch `AGENTS.md`, prints which marker problem it found, and still installs everything else; exit 0 |
| AC-10 | (edge) `AGENTS.md` with Windows line endings, and one that does not end with a newline | `./install.sh <repo>`, then `--uninstall` | After install the owner's lines keep their line endings; after uninstall the file is byte-identical to the original in both cases |
| AC-11 | Repos with and without `AGENTS.md`, with a current block, with an outdated block | `./install.sh --dry-run <repo>` | The output says, respectively, that the pointer would be added, skipped (no `AGENTS.md`), is already current, or would be replaced; nothing is changed |
| AC-12 | (edge) `AGENTS.md` is a symlink to a file outside the repo | `./install.sh <repo>` | The file is not modified; the output says the pointer was skipped and why |
| AC-13 | (live) FloraMax, block installed | A fresh agent given only `AGENTS.md` is asked what the next step for the project is | It opens `product/STATE.md` or the next-step skill before answering; recorded in the PR |

## Data and compatibility

The manifest gains one optional entry recording that a block was written to `AGENTS.md` and its checksum. A manifest from the current version has no such entry: uninstall then leaves `AGENTS.md` alone, as today. An older installer run on a repo that has the block leaves the block in place and does not record it, so a later uninstall with that older version would not remove it; removing the two markers and the lines between them by hand is the fallback. Rollback: revert the commit; blocks already written stay until removed by hand or by the newer uninstall.

## Cost and dependencies

None.

## Open questions

None.
