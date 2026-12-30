#!/usr/bin/env bash
# Install solo-dev-factory into a project's .claude/ folder.
#
#   ./install.sh <path-to-your-repo> [--pack web|none]
#
# Copies the core skills, agents and hooks, plus one pack (default: web), and merges
# the deny rules and hooks into the project's existing .claude/settings.json.
# Safe to run again: files are overwritten with the current version, settings are merged without duplicates.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
target=""
pack="web"

while [ $# -gt 0 ]; do
  case "$1" in
    --pack) pack="${2:-}"; shift 2 ;;
    --pack=*) pack="${1#--pack=}"; shift ;;
    -h|--help) sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) target="$1"; shift ;;
  esac
done

if [ -z "$target" ] || [ ! -d "$target" ]; then
  echo "Usage: ./install.sh <path-to-your-repo> [--pack web|none]" >&2
  exit 1
fi
if [ "$pack" != "none" ] && [ ! -d "$here/packs/$pack" ]; then
  echo "Unknown pack: $pack. Available: $(ls "$here/packs" | tr '\n' ' ')none" >&2
  exit 1
fi
for tool in python3 bash; do
  command -v "$tool" >/dev/null || { echo "Missing required tool: $tool" >&2; exit 1; }
done

dest="$target/.claude"
mkdir -p "$dest/skills" "$dest/agents" "$dest/hooks"

copy_layer() {
  local src="$1"
  for part in skills agents hooks; do
    if [ -d "$src/$part" ]; then
      cp -R "$src/$part/." "$dest/$part/"
    fi
  done
}

copy_layer "$here/core"
cp "$here/core/SOLO-DEV-FACTORY.md" "$dest/SOLO-DEV-FACTORY.md"
if [ "$pack" != "none" ]; then
  copy_layer "$here/packs/$pack"
  cp "$here/packs/$pack/PACK.md" "$dest/SOLO-DEV-FACTORY-$pack.md"
fi
chmod +x "$dest"/hooks/*.sh

python3 - "$here/core/settings.json" "$dest/settings.json" <<'PY'
import json, os, sys

source_path, dest_path = sys.argv[1], sys.argv[2]
with open(source_path, encoding="utf-8") as fh:
    source = json.load(fh)

existing = {}
if os.path.exists(dest_path):
    with open(dest_path, encoding="utf-8") as fh:
        existing = json.load(fh)

deny = existing.setdefault("permissions", {}).setdefault("deny", [])
for rule in source["permissions"]["deny"]:
    if rule not in deny:
        deny.append(rule)

def commands(groups):
    return {h.get("command") for g in groups for h in g.get("hooks", [])}

hooks = existing.setdefault("hooks", {})
for event, groups in source["hooks"].items():
    current = hooks.setdefault(event, [])
    have = commands(current)
    for group in groups:
        if not commands([group]) <= have:
            current.append(group)

with open(dest_path, "w", encoding="utf-8") as fh:
    json.dump(existing, fh, indent=2)
    fh.write("\n")
PY

echo "Installed solo-dev-factory (core + pack: $pack) into $dest"
echo "Next: commit .claude/, open Claude Code at the root of that repo, and run /verify-setup"
