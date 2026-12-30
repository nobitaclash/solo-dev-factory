# Install into a repo, and uninstall

## Sub-features

- Copy core skills, agents and hooks into `<repo>/.claude/`.
- Copy one pack (`--pack web`, the default) or none (`--pack none`).
- Merge deny rules and hooks into an existing `.claude/settings.json` without losing the user's entries.
- Re-running updates files and adds no duplicate settings.
- Reject a missing target or an unknown pack with a usage message and a non-zero exit.
- Write `.claude/solo-dev-factory.manifest.json` on every install: each copied file with a checksum, and the deny rules and hooks this install added to `settings.json`.
- `--uninstall <repo>` removes what the manifest lists (files, settings entries, emptied folders, the manifest) and prints it; a file modified since install is kept and named.
- `--uninstall --dry-run <repo>` prints the same plan and changes nothing.
- `--uninstall` with no manifest, or `--dry-run` without `--uninstall`, exits non-zero and changes nothing.

## How to get to it (user POV)

Clone this repo, then run `./install.sh /path/to/their/repo` in a terminal. To remove it: `./install.sh --uninstall /path/to/their/repo`, optionally with `--dry-run` first.

## Driving it with drive.sh

```bash
.claude/skills/verify-app/scripts/drive.sh install
.claude/skills/verify-app/scripts/drive.sh install-merge
```

End state that proves it: the files listed in `tree.txt` include `.claude/skills/spec/SKILL.md`, `.claude/agents/feature-builder.md` and executable `.claude/hooks/*.sh`; `settings.json` holds the deny rules once each and one `block-main-push.sh` hook; for `install-merge`, the user's own `allow` and `deny` entries are still there.

`drive.sh` has no uninstall drive yet. Drive it by hand against a temp repo (`mktemp -d`, `git init`, `./install.sh <temp>`, then `./install.sh --uninstall --dry-run <temp>` and `./install.sh --uninstall <temp>`), or run `tests/acceptance/installer-uninstall.sh`, which covers AC-1 to AC-10 of `product/specs/installer-uninstall.md`.

End state that proves an uninstall: exit 0, one `removed` line per installed file, no `skills/`, `agents/` or `hooks/` folder left in an otherwise empty target, no manifest, and `settings.json` equal to what it was before the install.

## Gotchas

- The installer writes into the target's `.claude/` only. If anything appears elsewhere in the target, that is a bug.
- Uninstall trusts only the manifest. A repo installed before the manifest existed has none; re-running the installer creates one, but settings entries added by the older install are then treated as the user's and stay.
- Manifest paths are relative to `.claude/`. An absolute path, a `..`, or a path through a symlinked folder that leaves `.claude/` makes `--uninstall` refuse and change nothing.
- `settings.json` is deleted only when the installer created it and nothing but its entries was in it; otherwise it is rewritten without the installer's entries.
- `--pack` cannot be combined with `--uninstall`.
- `--pack` with no value is treated as an unknown pack.
