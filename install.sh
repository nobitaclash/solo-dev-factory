#!/usr/bin/env bash
# Install solo-dev-factory into a project's .claude/ folder, or remove it again.
#
#   ./install.sh [--dry-run] <path-to-your-repo> [--pack web|none]
#   ./install.sh --uninstall [--dry-run] <path-to-your-repo>
#
# Install copies the core skills, agents and hooks, plus one pack (default: web), and merges
# the deny rules and hooks of the core, and of the pack when it ships a settings.json,
# into the project's existing .claude/settings.json.
# Safe to run again: files are overwritten with the current version, settings are merged without duplicates.
# Every install records what it copied and what it added to settings.json in
# .claude/solo-dev-factory.manifest.json.
# When the repo has an AGENTS.md, install also adds one short block to the end of it, between two
# marker comments, that points other agents at the skills. Without an AGENTS.md none is created.
#
# --uninstall removes exactly what that manifest lists: the installed files (a file you changed
# since installing is kept and named), the settings entries the installer added, the block in
# AGENTS.md (kept and named when you changed it), folders left empty, and the manifest. Nothing else is touched.
# --dry-run prints what the install would add, replace and merge (with --uninstall: what would be
# removed and kept), and changes nothing. Use it before installing into a project that already has a .claude/ folder.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
target=""
pack="web"
pack_given=0
uninstall=0
dry_run=0

usage() {
  echo "Usage: ./install.sh [--dry-run] <path-to-your-repo> [--pack web|none]"
  echo "       ./install.sh --uninstall [--dry-run] <path-to-your-repo>"
  echo "  --uninstall  remove what the installer recorded in .claude/solo-dev-factory.manifest.json"
  echo "  --dry-run    print what an install (or, with --uninstall, a removal) would do; change nothing"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --pack) pack="${2:-}"; pack_given=1; shift 2 ;;
    --pack=*) pack="${1#--pack=}"; pack_given=1; shift ;;
    --uninstall) uninstall=1; shift ;;
    --dry-run) dry_run=1; shift ;;
    -h|--help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) target="$1"; shift ;;
  esac
done

if [ -z "$target" ] || [ ! -d "$target" ]; then
  usage >&2
  exit 1
fi
if [ "$uninstall" = 1 ] && [ "$pack_given" = 1 ]; then
  echo "--pack cannot be combined with --uninstall: uninstall removes everything the manifest lists." >&2
  usage >&2
  exit 1
fi
if [ "$uninstall" = 0 ] && [ "$pack" != "none" ] && [ ! -d "$here/packs/$pack" ]; then
  echo "Unknown pack: $pack. Available: $(ls "$here/packs" | tr '\n' ' ')none" >&2
  exit 1
fi
for tool in python3 bash; do
  command -v "$tool" >/dev/null || { echo "Missing required tool: $tool" >&2; exit 1; }
done

dest="$target/.claude"
manifest_name="solo-dev-factory.manifest.json"

# Python shared by install, its preview and uninstall: the pointer block in the target's AGENTS.md.
# Everything works on bytes, so text outside the markers is never re-encoded or re-wrapped.
agents_lib="$(cat <<'PY'
import hashlib, os, re

AGENTS_MARKER = re.compile(rb"<!--\s*solo-dev-factory:(begin|end)\s*-->", re.I)
AGENTS_ROWS = [
    ("What the pipeline is", "`.claude/SOLO-DEV-FACTORY.md`: a feature goes from spec to locked acceptance tests, build, verification and pull request"),
    ("State of every feature", "`product/STATE.md` (created by the first `/spec`)"),
    ("Find the next step", "`.claude/skills/next-step/SKILL.md`"),
    ("Write a spec", "`.claude/skills/spec/SKILL.md`"),
    ("Build an approved spec", "`.claude/skills/build/SKILL.md`"),
    ("Set up verification of the running app", "`.claude/skills/verify-setup/SKILL.md`"),
    ("Verify the running app", "`.claude/skills/verify-app/SKILL.md` (created by `/verify-setup`)"),
    ("Turn a repeated agent mistake into a check", "`.claude/skills/correct/SKILL.md`"),
]
AGENTS_PACK_ROWS = {"web": [
    ("Compare design directions as mockups (web pack)", "`.claude/skills/mockup/SKILL.md`"),
    ("Run review and fix rounds on the app (web pack)", "`.claude/skills/quality-loop/SKILL.md`"),
]}

def agents_block(pack, nl):  # the block from begin to end marker, without the line ending after the end marker
    lines = ["<!-- solo-dev-factory:begin -->",
             "## solo-dev-factory pipeline",
             "",
             "For a job below, open the file named and follow it. The solo-dev-factory installer replaces this block on reinstall; write your own text outside the markers.",
             "",
             "| For | Read |",
             "|---|---|"]
    lines += ["| %s | %s |" % row for row in AGENTS_ROWS + AGENTS_PACK_ROWS.get(pack, [])]
    lines.append("<!-- solo-dev-factory:end -->")
    return nl.encode().join(line.encode("utf-8") for line in lines)

def agents_sha(block):
    return hashlib.sha256(block).hexdigest()

def agents_read(path):
    """Return (reason, lines, begin, end). reason says why AGENTS.md must be left alone, or is None;
    begin and end are the line numbers of the two markers, or None when the file has no block."""
    if os.path.islink(path):
        return "AGENTS.md is a symlink, and only a regular file is edited", None, None, None
    if not os.path.exists(path):
        return "there is no AGENTS.md", None, None, None
    if not os.path.isfile(path):
        return "AGENTS.md is not a regular file", None, None, None
    try:
        with open(path, "rb") as fh:
            lines = fh.read().splitlines(keepends=True)
    except OSError as err:
        return "AGENTS.md cannot be read (%s)" % err.strerror, None, None, None
    found = [(i, m.group(1).lower()) for i, m in ((i, AGENTS_MARKER.fullmatch(l.strip())) for i, l in enumerate(lines)) if m]
    begins = [i for i, kind in found if kind == b"begin"]
    ends = [i for i, kind in found if kind == b"end"]
    if not found:
        return None, lines, None, None
    if len(begins) > 1:
        problem = "%d begin markers" % len(begins)
    elif len(ends) > 1:
        problem = "%d end markers" % len(ends)
    elif not ends:
        problem = "a begin marker without an end marker"
    elif not begins:
        problem = "an end marker without a begin marker"
    elif ends[0] < begins[0]:
        problem = "the end marker stands before the begin marker"
    else:
        return None, lines, begins[0], ends[0]
    return "marker problem in AGENTS.md (%s); repair or delete the solo-dev-factory marker lines by hand" % problem, None, None, None

def agents_newline(lines):
    return "\r\n" if any(l.endswith(b"\r\n") for l in lines) else "\n"

def agents_found(lines, begin, end):  # the block as it stands in the file, without its last line ending
    return b"".join(lines[begin:end + 1]).rstrip(b"\r\n")

def agents_plan(path, pack):
    """Return (status, reason, new content, block, separator). status: skip, add, current or replace."""
    reason, lines, begin, end = agents_read(path)
    if reason:
        return "skip", reason, None, None, None
    nl = agents_newline(lines)
    block = agents_block(pack, nl)
    if begin is None:
        data = b"".join(lines)
        # One blank line before the block; a last line without a line ending is ended first.
        sep = "" if not data or data.endswith((nl * 2).encode()) else nl if data.endswith(b"\n") else nl * 2
        return "add", None, data + sep.encode() + block + nl.encode(), block, sep
    found = agents_found(lines, begin, end)
    if found == block:
        return "current", None, None, block, None
    tail = lines[end][len(lines[end].rstrip(b"\r\n")):]
    return "replace", None, b"".join(lines[:begin]) + block + tail + b"".join(lines[end + 1:]), block, None

def agents_without_block(lines, begin, end, sep):
    """The file without the block. The separator the installer added goes too, when the block is
    still the end of the file and the separator is still in front of it."""
    before, after = b"".join(lines[:begin]), b"".join(lines[end + 1:])
    blank = (agents_newline(lines) * 2).encode()
    if sep and not after and before.endswith(blank):
        before = before[:len(before) - len(sep)]
    return before + after
PY
)"

if [ "$uninstall" = 1 ]; then
  if [ ! -f "$dest/$manifest_name" ]; then
    echo "No manifest found at $dest/$manifest_name, so there is no record of what was installed. Nothing was changed." >&2
    echo "Re-run the installer (./install.sh $target) to create one, then uninstall again." >&2
    exit 1
  fi
  python3 - "$dest" "$manifest_name" "$dry_run" "$target/AGENTS.md" "$agents_lib" <<'PY'
import hashlib, json, os, sys

dest, manifest_name, dry = os.path.realpath(sys.argv[1]), sys.argv[2], sys.argv[3] == "1"
agents_path = sys.argv[4]
exec(sys.argv[5])  # the agents_* functions
manifest_path = os.path.join(dest, manifest_name)
settings_path = os.path.join(dest, "settings.json")

def stop(message):
    print(message + " Nothing was changed.", file=sys.stderr)
    sys.exit(1)

def inside(path):  # True when path, with symlinks resolved, is dest or below it
    real = os.path.realpath(path)
    return real == dest or real.startswith(dest + os.sep)

def sha256(path):
    with open(path, "rb") as fh:
        return hashlib.sha256(fh.read()).hexdigest()

# ---- 1. Read and check everything before changing anything.
try:
    with open(manifest_path, encoding="utf-8") as fh:
        manifest = json.load(fh)
    files = manifest["files"]
    recorded = manifest.get("settings", {})
    rec_deny = recorded.get("deny", [])
    rec_hooks = recorded.get("hooks", {})
    assert isinstance(files, list) and isinstance(rec_deny, list) and isinstance(rec_hooks, dict)
    assert all(isinstance(f, dict) and isinstance(f.get("path"), str) and isinstance(f.get("sha256"), str) for f in files)
    assert all(isinstance(groups, list) for groups in rec_hooks.values())
    rec_agents = manifest.get("agents_md")  # optional: only an install that wrote the block records it
    assert rec_agents is None or (isinstance(rec_agents, dict) and isinstance(rec_agents.get("sha256"), str)
                                  and rec_agents.get("separator") in ("", "\n", "\n\n", "\r\n", "\r\n\r\n"))
except (ValueError, KeyError, AttributeError, AssertionError):
    stop("The manifest %s is not a readable solo-dev-factory manifest." % manifest_path)

# Safety: a manifest path must stay inside this .claude/ folder. Absolute paths, any "..",
# and paths that leave the folder through a symlinked folder are refused, and then nothing is removed.
unsafe = []
for entry in files:
    rel = entry["path"]
    parts = rel.replace("\\", "/").split("/")
    if (not rel or os.path.isabs(rel) or rel.startswith(("/", "\\")) or ".." in parts or "" in parts
            or "." in parts or not inside(os.path.dirname(os.path.join(dest, *parts)))):
        unsafe.append(rel)
if unsafe:
    stop("Refusing to uninstall: the manifest lists paths outside %s: %s." % (dest, ", ".join(repr(u) for u in unsafe)))

settings = None
if os.path.exists(settings_path):
    try:
        with open(settings_path, encoding="utf-8") as fh:
            settings = json.load(fh)
        assert isinstance(settings, dict)
    except (ValueError, AssertionError):
        stop("%s is not valid JSON, so the installer's entries cannot be removed from it." % settings_path)

# ---- 2. Plan. Nothing is deleted here.
def shown(rel):
    return ".claude/" + rel

remove_files, notes = [], []  # notes: (label, text) lines for what stays
for entry in files:
    rel = "/".join(entry["path"].replace("\\", "/").split("/"))
    path = os.path.join(dest, *rel.split("/"))
    if os.path.islink(path) or os.path.isdir(path):
        notes.append(("kept", "%s (modified since install: no longer a regular file)" % shown(rel)))
    elif not os.path.exists(path):
        notes.append(("gone", "%s (already removed)" % shown(rel)))
    elif sha256(path) != entry["sha256"]:
        notes.append(("kept", "%s (modified since install)" % shown(rel)))
    else:
        remove_files.append(rel)

# The block in AGENTS.md goes only when the manifest records one and its text is what was installed.
agents_text = "the solo-dev-factory block in AGENTS.md"
agents_content = None  # AGENTS.md without the block, when the block is to be removed
if rec_agents is not None:
    reason, lines, begin, end = agents_read(agents_path)
    if reason and not os.path.lexists(agents_path):
        notes.append(("gone", "%s (already removed: %s)" % (agents_text, reason)))
    elif reason:
        notes.append(("kept", "AGENTS.md as it is (%s)" % reason))
    elif begin is None:
        notes.append(("gone", "%s (already removed)" % agents_text))
    elif agents_sha(agents_found(lines, begin, end)) != rec_agents["sha256"]:
        notes.append(("kept", "%s (changed since install)" % agents_text))
    else:
        agents_content = agents_without_block(lines, begin, end, rec_agents["separator"])

settings_lines, settings_changed = [], False
if settings is not None:
    perms = settings.get("permissions")
    deny = perms.get("deny") if isinstance(perms, dict) else None
    if isinstance(deny, list):
        for rule in rec_deny:
            if rule in deny:
                deny.remove(rule)
                settings_lines.append("settings.json deny rule %s" % rule)
        if settings_lines and not deny:
            del perms["deny"]
            if not perms:
                del settings["permissions"]
    hooks = settings.get("hooks")
    if isinstance(hooks, dict):
        emptied = False
        for event, groups in rec_hooks.items():
            current = hooks.get(event)
            if not isinstance(current, list):
                continue
            for group in groups:
                if group in current:
                    current.remove(group)
                    commands = [h.get("command", "") for h in group.get("hooks", [])] if isinstance(group, dict) else []
                    settings_lines.append("settings.json %s hook %s" % (event, ", ".join(commands)))
                    if not current:
                        del hooks[event]
                        emptied = True
        if emptied and not hooks:
            del settings["hooks"]
    settings_changed = bool(settings_lines)
# settings.json goes only when the installer created it and nothing but the installer's entries was in it.
remove_settings_file = settings == {} and recorded.get("file_created") is True

going = {os.path.join(dest, *rel.split("/")) for rel in remove_files} | {manifest_path}
if remove_settings_file:
    going.add(settings_path)

def will_be_empty(folder):  # every entry is a file being removed or a folder that will be empty
    for name in os.listdir(folder):
        path = os.path.join(folder, name)
        if path in going:
            continue
        if os.path.isdir(path) and not os.path.islink(path) and path in candidates and will_be_empty(path):
            continue
        return False
    return True

# Only folders that held a manifest file are candidates, plus .claude/ itself.
candidates = set()
for entry in files:
    parts = entry["path"].replace("\\", "/").split("/")[:-1]
    for depth in range(len(parts), 0, -1):
        candidates.add(os.path.join(dest, *parts[:depth]))
candidates.add(dest)
remove_folders = [f for f in sorted(candidates, key=lambda f: (-f.count(os.sep), f))
                  if os.path.isdir(f) and not os.path.islink(f) and will_be_empty(f)]

# ---- 3. Carry out the plan, or only print it for a dry run.
done = "would remove" if dry else "removed"
keep = "would keep" if dry else "kept"
failed = []

def act(text, action):
    if not dry:
        try:
            action()
        except OSError as err:
            failed.append(text)
            print("  FAILED        %s: %s" % (text, err.strerror))
            return
    print("  %-13s %s" % (done, text))

print("%s solo-dev-factory from %s" % ("Dry run: nothing is changed. Uninstalling" if dry else "Uninstalling", dest))
for rel in remove_files:
    act(shown(rel), lambda rel=rel: os.remove(os.path.join(dest, *rel.split("/"))))

def write_agents():
    with open(agents_path, "wb") as fh:
        fh.write(agents_content)

if agents_content is not None:
    act(agents_text, write_agents)
for label, text in notes:
    print("  %-13s %s" % (keep if label == "kept" else "already gone", text))

def write_settings():
    tmp = settings_path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(settings, fh, indent=2)
        fh.write("\n")
    os.replace(tmp, settings_path)

if remove_settings_file:
    for line in settings_lines:
        print("  %-13s %s" % (done, line))
    act(".claude/settings.json (created by the installer, nothing else in it)", lambda: os.remove(settings_path))
elif settings_changed:
    if not dry:
        try:
            write_settings()
        except OSError as err:
            failed.append("settings.json")
            print("  FAILED        .claude/settings.json: %s" % err.strerror)
    if "settings.json" not in failed:
        for line in settings_lines:
            print("  %-13s %s" % (done, line))

kept = sum(1 for label, _ in notes if label == "kept")
if failed:
    print("Uninstall incomplete: %d items could not be removed. The manifest was kept; fix the cause and run --uninstall again." % len(failed), file=sys.stderr)
    sys.exit(1)

act(".claude/" + manifest_name, lambda: os.remove(manifest_path))
for folder in remove_folders:  # deepest first; os.rmdir never removes a folder that is not empty
    rel = os.path.relpath(folder, dest).replace(os.sep, "/")
    act("folder .claude/" + ("" if rel == "." else rel + "/"), lambda folder=folder: os.rmdir(folder))

print("%s %d files, %d settings entries and %d empty folders; kept %d modified." % (
    "Would remove" if dry else "Removed", len(remove_files), len(settings_lines), len(remove_folders), kept))
sys.exit(1 if failed else 0)
PY
  exit $?
fi

dest="$target/.claude"

if [ "$dry_run" = 1 ]; then
  # Preview of an install: compare what would be copied with what is there, and write nothing.
  python3 - "$here" "$dest" "$pack" "$target/AGENTS.md" "$agents_lib" <<'PY'
import json, os, sys

here, dest, pack, agents_path = sys.argv[1:5]
exec(sys.argv[5])  # the agents_* functions
layers = [os.path.join(here, "core")] + ([os.path.join(here, "packs", pack)] if pack != "none" else [])
planned = {}  # path below .claude -> source file; a pack file wins over a core file, as in a real install
for layer in layers:
    for part in ("skills", "agents", "hooks"):
        for folder, _, names in os.walk(os.path.join(layer, part)):
            for name in names:
                src = os.path.join(folder, name)
                planned[os.path.relpath(src, layer)] = src
planned["SOLO-DEV-FACTORY.md"] = os.path.join(here, "core", "SOLO-DEV-FACTORY.md")
if pack != "none":
    planned["SOLO-DEV-FACTORY-%s.md" % pack] = os.path.join(here, "packs", pack, "PACK.md")

def same(a, b):
    with open(a, "rb") as fa, open(b, "rb") as fb:
        return fa.read() == fb.read()

new, replaced, unchanged = [], [], []
for rel in sorted(planned):
    there = os.path.join(dest, rel)
    if not os.path.exists(there):
        new.append(rel)
    elif same(planned[rel], there):
        unchanged.append(rel)
    else:
        replaced.append(rel)

print("Dry run: nothing was changed. Installing core + pack: %s into %s would:" % (pack, dest))
print("  add %d files" % len(new))
for rel in new:
    print("    + %s" % rel)
print("  replace %d files that differ from this version (your edits to them would be lost)" % len(replaced))
for rel in replaced:
    print("    ! %s" % rel)
print("  leave %d files that are already identical" % len(unchanged))

settings = os.path.join(dest, "settings.json")
if not os.path.exists(settings):
    print("  create settings.json with the deny rules and hooks")
else:
    try:
        with open(settings, encoding="utf-8") as fh:
            json.load(fh)
        print("  merge deny rules and hooks into your existing settings.json (your own entries are kept)")
    except ValueError:
        print("  STOP at settings.json: it is not valid JSON, fix it before installing")
status, reason = agents_plan(agents_path, pack)[:2]
print("  " + {
    "skip": "skip the pointer block for AGENTS.md: %s" % reason,
    "add": "add the pointer block to the end of your AGENTS.md (nothing else in it changes)",
    "current": "leave the pointer block in AGENTS.md, which is already current",
    "replace": "replace the pointer block in AGENTS.md with the current one (edits between its markers would be lost)",
}[status])
print("  write the manifest solo-dev-factory.manifest.json, which --uninstall reads")
PY
  exit $?
fi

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

python3 - "$here" "$dest" "$pack" "$manifest_name" "$target/AGENTS.md" "$agents_lib" <<'PY'
import hashlib, json, os, sys

here, dest, pack, manifest_name, agents_path = sys.argv[1:6]
exec(sys.argv[6])  # the agents_* functions
# The settings to merge: the core's, then the pack's own settings.json when it ships one.
source_paths = [os.path.join(here, "core", "settings.json")]
if pack != "none" and os.path.exists(os.path.join(here, "packs", pack, "settings.json")):
    source_paths.append(os.path.join(here, "packs", pack, "settings.json"))
dest_path = os.path.join(dest, "settings.json")
manifest_path = os.path.join(dest, manifest_name)

def write_json(path, data):
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2)
        fh.write("\n")
    os.replace(tmp, path)

def sha256(path):
    with open(path, "rb") as fh:
        return hashlib.sha256(fh.read()).hexdigest()

# What an earlier install recorded is kept, so installing twice loses nothing.
old = {}
if os.path.exists(manifest_path):
    try:
        with open(manifest_path, encoding="utf-8") as fh:
            old = json.load(fh)
        old_settings = old.get("settings", {})
        files = {f["path"]: f["sha256"] for f in old.get("files", [])
                 if isinstance(f["path"], str) and isinstance(f["sha256"], str)
                 and not os.path.isabs(f["path"]) and ".." not in f["path"].replace("\\", "/").split("/")}
        added_deny = list(old_settings.get("deny", []))
        added_hooks = {event: list(groups) for event, groups in old_settings.get("hooks", {}).items()}
        file_created = old_settings.get("file_created") is True
        agents = old.get("agents_md")
        if not (isinstance(agents, dict) and isinstance(agents.get("sha256"), str) and isinstance(agents.get("separator"), str)):
            agents = None
    except (ValueError, KeyError, TypeError, AttributeError):
        print("Warning: %s was not readable and is replaced by a fresh one." % manifest_path, file=sys.stderr)
        old = {}
if not old:
    files, added_deny, added_hooks, file_created, agents = {}, [], {}, False, None

# The files this run copied: the same layers copy_layer walked, plus the guide files.
layers = [os.path.join(here, "core")] + ([os.path.join(here, "packs", pack)] if pack != "none" else [])
copied = ["SOLO-DEV-FACTORY.md"] + (["SOLO-DEV-FACTORY-%s.md" % pack] if pack != "none" else [])
for layer in layers:
    for part in ("skills", "agents", "hooks"):
        for base, _, names in os.walk(os.path.join(layer, part)):
            copied += [os.path.relpath(os.path.join(base, name), layer).replace(os.sep, "/") for name in names]
for rel in copied:
    files[rel] = sha256(os.path.join(dest, *rel.split("/")))

def write_manifest():
    data = {
        "version": 1,
        "files": [{"path": rel, "sha256": files[rel]} for rel in sorted(files)],
        "settings": {"file_created": file_created, "deny": added_deny, "hooks": added_hooks},
    }
    if agents is not None:  # optional entry: the block this installer wrote to AGENTS.md
        data["agents_md"] = agents
    write_json(manifest_path, data)

write_manifest()  # the copied files are on record even if settings.json below turns out to be unreadable

sources = []
for source_path in source_paths:
    with open(source_path, encoding="utf-8") as fh:
        sources.append(json.load(fh))

existing = {}
if os.path.exists(dest_path):
    with open(dest_path, encoding="utf-8") as fh:
        existing = json.load(fh)
else:
    file_created = True

# Only entries that were not already there are added, and only those are recorded as ours.
deny = existing.setdefault("permissions", {}).setdefault("deny", [])
for source in sources:
    for rule in source.get("permissions", {}).get("deny", []):
        if rule not in deny:
            deny.append(rule)
            if rule not in added_deny:
                added_deny.append(rule)

def commands(groups):
    return {h.get("command") for g in groups for h in g.get("hooks", [])}

hooks = existing.setdefault("hooks", {})
for source in sources:
    for event, groups in source.get("hooks", {}).items():
        current = hooks.setdefault(event, [])
        for group in groups:
            if not commands([group]) <= commands(current):
                current.append(group)
                if group not in added_hooks.setdefault(event, []):
                    added_hooks[event].append(group)

write_manifest()
write_json(dest_path, existing)

# The pointer block in AGENTS.md. The manifest records it before the file is written, so a block
# that was written is always on record. The separator is the blank line this installer put in
# front of the block; a block that was already there keeps what an earlier install recorded.
status, reason, content, block, sep = agents_plan(agents_path, pack)
if status == "skip":
    if not os.path.lexists(agents_path):
        agents = None
        write_manifest()
    print("Skipped the pointer block for AGENTS.md: %s" % reason)
else:
    agents = {"sha256": agents_sha(block), "separator": sep if status == "add" else agents["separator"] if agents else ""}
    write_manifest()
    try:
        if content is not None:
            with open(agents_path, "wb") as fh:
                fh.write(content)
        print({"add": "Added the pointer block to the end of AGENTS.md",
               "current": "The pointer block in AGENTS.md is already current",
               "replace": "Replaced the pointer block in AGENTS.md with the current one"}[status])
    except OSError as err:
        print("Skipped the pointer block for AGENTS.md: the file could not be written (%s)" % err.strerror)
PY

echo "Installed solo-dev-factory (core + pack: $pack) into $dest"
echo "Next: commit .claude/, open Claude Code at the root of that repo, and run /verify-setup"
echo "To remove it again: ./install.sh --uninstall $target"
