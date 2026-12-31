# Install into a repo, and uninstall

## Sub-features

- Copy core skills, agents and hooks into `<repo>/.claude/`.
- Copy one pack (`--pack web`, the default) or none (`--pack none`).
- Merge deny rules and hooks into an existing `.claude/settings.json` without losing the user's entries: those of `core/settings.json`, and those of the pack's own `packs/<pack>/settings.json` when the pack ships one and is installed.
- Re-running updates files and adds no duplicate settings.
- When the target has a regular file `AGENTS.md` at its root: add one pointer block to the end of it, between `<!-- solo-dev-factory:begin -->` and `<!-- solo-dev-factory:end -->`, in the file's own line endings; a re-run replaces the block where it stands. No `AGENTS.md`, a symlink or damaged markers: the file is left alone and one output line says why.
- Reject a missing target or an unknown pack with a usage message and a non-zero exit.
- Write `.claude/solo-dev-factory.manifest.json` on every install: each copied file with a checksum, the deny rules and hooks this install added to `settings.json`, and an optional `agents_md` entry (checksum of the block, the separator added before it) when a block is in `AGENTS.md`.
- `--uninstall <repo>` removes what the manifest lists (files, settings entries, the block in `AGENTS.md`, emptied folders, the manifest) and prints it; a file modified since install, or a block whose text was changed, is kept and named.
- `--dry-run <repo>` prints what an install would add, replace and merge, with one line about the block in `AGENTS.md` (add, already current, replace, or skip with the reason), and changes nothing.
- `--uninstall --dry-run <repo>` prints what an uninstall would remove and keep, and changes nothing.
- `--uninstall` with no manifest exits non-zero and changes nothing.

## How to get to it (user POV)

Clone this repo, then run `./install.sh /path/to/their/repo` in a terminal. To remove it: `./install.sh --uninstall /path/to/their/repo`, optionally with `--dry-run` first.

## Driving it with drive.sh

```bash
.claude/skills/verify-app/scripts/drive.sh install
.claude/skills/verify-app/scripts/drive.sh install-merge
```

End state that proves it: the files listed in `tree.txt` include `.claude/skills/spec/SKILL.md`, `.claude/agents/feature-builder.md` and executable `.claude/hooks/*.sh`; `settings.json` holds the deny rules once each, one `block-main-push.sh` hook and one `tester-write-lock.sh` hook (the web pack's); for `install-merge`, the user's own `allow` and `deny` entries are still there.

```bash
.claude/skills/verify-app/scripts/drive.sh uninstall
```

This drive installs into a repo that already has the user's own `AGENTS.md`, skill, hook and settings (one deny rule shared with the installer), edits one installed file, runs a dry run, then uninstalls. `tests/acceptance/installer-uninstall.sh` covers AC-1 to AC-10 of `product/specs/installer-uninstall.md` in full, and `tests/acceptance/agents-pointer.sh` AC-1 to AC-12 of `product/specs/agents-pointer.md`.

End state that proves an uninstall: exit 0, one `removed` line per installed file and one for the block in `AGENTS.md`, the edited file kept and named as modified, the user's own files byte-identical (`before-install-without-settings.txt` equals `after-uninstall.txt`), no manifest, and `settings.json` equal as JSON to what it was before the install.

## Gotchas

- The installer writes into the target's `.claude/`, and into an existing `AGENTS.md` between its own two markers. If anything else changes in the target, or an `AGENTS.md` is created, that is a bug.
- The separator before the block is removed on uninstall only while the block is still the end of the file; a block the owner moved is taken out with its own lines only.
- A block installed with one pack and reinstalled with another is replaced by the block of the pack given last.
- Uninstall trusts only the manifest. A repo installed before the manifest existed has none; re-running the installer creates one, but settings entries added by the older install are then treated as the user's and stay.
- Manifest paths are relative to `.claude/`. An absolute path, a `..`, or a path through a symlinked folder that leaves `.claude/` makes `--uninstall` refuse and change nothing.
- `settings.json` is deleted only when the installer created it and nothing but its entries was in it; otherwise it is rewritten without the installer's entries.
- The installer rewrites `settings.json` with two-space indentation. After an uninstall the content is the same JSON, but the bytes can differ from the user's original formatting.
- A hook entry the user edited after installing (for example its timeout) no longer matches the manifest and stays, without a line in the output.
- `--pack` cannot be combined with `--uninstall`.
- Installing with `--pack none` over an earlier web install removes nothing: the pack's files and its hook entry stay until `--uninstall`.
- `--pack` with no value is treated as an unknown pack.
