# Install into a repo

## Sub-features

- Copy core skills, agents and hooks into `<repo>/.claude/`.
- Copy one pack (`--pack web`, the default) or none (`--pack none`).
- Merge deny rules and hooks into an existing `.claude/settings.json` without losing the user's entries.
- Re-running updates files and adds no duplicate settings.
- Reject a missing target or an unknown pack with a usage message and a non-zero exit.

## How to get to it (user POV)

Clone this repo, then run `./install.sh /path/to/their/repo` in a terminal.

## Driving it with drive.sh

```bash
.claude/skills/verify-app/scripts/drive.sh install
.claude/skills/verify-app/scripts/drive.sh install-merge
```

End state that proves it: the files listed in `tree.txt` include `.claude/skills/spec/SKILL.md`, `.claude/agents/feature-builder.md` and executable `.claude/hooks/*.sh`; `settings.json` holds the deny rules once each and one `block-main-push.sh` hook; for `install-merge`, the user's own `allow` and `deny` entries are still there.

## Gotchas

- The installer writes into the target's `.claude/` only. If anything appears elsewhere in the target, that is a bug.
- There is no uninstall and no record of which files were installed.
- `--pack` with no value is treated as an unknown pack.
