#!/usr/bin/env bash
# Acceptance tests for product/specs/installer-uninstall.md (AC-1 .. AC-10).
# Run from anywhere: ./tests/acceptance/installer-uninstall.sh
#
# Every scenario builds its own fresh Git repo under one mktemp -d folder, which is removed on exit.
# Nothing in this repository is written to. Requirements: bash, python3, git.
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
work="$(mktemp -d)"
trap 'rm -r "$work"' EXIT
install="$root/install.sh"
manifest_rel=".claude/solo-dev-factory.manifest.json"
settings_rel=".claude/settings.json"

fail=0
passed=0
failed=0
problems=""
out=""
code=0

# ---------------------------------------------------------------- helpers

problem() { # problem <text>: record one unmet expectation for the current test
  problems="${problems}          - $1"$'\n'
}

finish() { # finish <test name>: print ok or FAIL for the current test and reset
  if [ -z "$problems" ]; then
    echo "  ok    $1"
    passed=$((passed + 1))
  else
    echo "  FAIL  $1"
    printf '%s' "$problems"
    failed=$((failed + 1))
    fail=1
  fi
  problems=""
}

run() { # run <command...>: sets $out (stdout and stderr together) and $code
  out="$("$@" 2>&1)"
  code=$?
}

first_line() { printf '%s\n' "$out" | head -n 1; }

new_repo() { # new_repo <name>: create an empty Git repo, print its path
  local repo="$work/$1"
  mkdir -p "$repo"
  git -C "$repo" init -q
  printf '%s\n' "$repo"
}

snapshot() { # snapshot <repo>: one line per file (checksum) and folder outside .git, sorted
  python3 - "$1" <<'PY'
import hashlib, os, sys
repo = sys.argv[1]
lines = []
for base, dirs, files in os.walk(repo):
    if base == repo and ".git" in dirs:
        dirs.remove(".git")
    for d in dirs:
        lines.append("D %s" % os.path.relpath(os.path.join(base, d), repo))
    for f in files:
        path = os.path.join(base, f)
        if os.path.islink(path):
            digest = "link:" + os.readlink(path)
        else:
            with open(path, "rb") as fh:
                digest = hashlib.sha256(fh.read()).hexdigest()
        lines.append("F %s %s" % (os.path.relpath(path, repo), digest))
print("\n".join(sorted(lines)))
PY
}

files_of() { # files_of <repo>: sorted list of file paths outside .git
  (cd "$1" && find . -path ./.git -prune -o \( -type f -o -type l \) -print | sed 's|^\./||' | LC_ALL=C sort)
}

# installed_files <before-list> <after-list>: paths the installer created, without the
# manifest and settings.json (those are checked separately).
installed_files() {
  LC_ALL=C comm -13 "$1" "$2" | grep -v -x -F -e "$manifest_rel" -e "$settings_rel"
}

# install_into <repo> [installer args...]: run the installer, record which files it created in
# "$repo.installed", and note a problem if the install did not do what the spec says an install does.
install_into() {
  local repo="$1"; shift
  files_of "$repo" > "$repo.before"
  run "$install" "$repo" "$@"
  [ "$code" = 0 ] || problem "setup: install exited $code: $(first_line)"
  files_of "$repo" > "$repo.after"
  installed_files "$repo.before" "$repo.after" > "$repo.installed"
  [ -s "$repo.installed" ] || problem "setup: the install created no files"
  [ -f "$repo/$manifest_rel" ] || problem "after install, $manifest_rel does not exist"
}

expect_exit_zero() { # expect_exit_zero <what ran>
  [ "$code" = 0 ] || problem "$1: expected exit 0, got $code: $(first_line)"
}

expect_exit_nonzero() { # expect_exit_nonzero <what ran>
  [ "$code" != 0 ] || problem "$1: expected a non-zero exit, got 0: $(first_line)"
}

expect_manifest_gone() { # expect_manifest_gone <repo>
  [ ! -e "$1/$manifest_rel" ] || problem "$manifest_rel still exists after uninstall"
}

expect_same_bytes() { # expect_same_bytes <saved copy> <file in repo> <label>
  if [ ! -f "$2" ]; then
    problem "$3 is gone"
  elif ! cmp -s "$1" "$2"; then
    problem "$3 changed"
  fi
}

# expect_output_names <list file> <what the output should say about them>
# Every listed file must be named in $out. A file counts as named when its path below .claude/
# appears, so absolute, repo-relative and .claude-relative paths are all accepted.
expect_output_names() {
  local missing=0 total=0 example="" rel
  while IFS= read -r rel; do
    total=$((total + 1))
    if ! printf '%s\n' "$out" | grep -q -F -- "${rel#.claude/}"; then
      missing=$((missing + 1))
      [ -n "$example" ] || example="$rel"
    fi
  done < "$1"
  if [ "$total" = 0 ]; then
    problem "no installed files to look for in the output"
  elif [ "$missing" != 0 ]; then
    problem "output does not name $missing of $total $2 files (for example $example); output began: $(first_line)"
  fi
}

# expect_none_remain <repo> <list file>: none of the listed files may still exist
expect_none_remain() {
  local left=0 total=0 example="" rel
  while IFS= read -r rel; do
    total=$((total + 1))
    if [ -e "$1/$rel" ]; then
      left=$((left + 1))
      [ -n "$example" ] || example="$rel"
    fi
  done < "$2"
  [ "$left" = 0 ] || problem "$left of $total installed files remain (for example $example)"
}

# expect_only_files <repo> [allowed path...]: outside .git the repo may hold only the allowed
# files, plus .claude/settings.json (AC-9 allows it to stay).
expect_only_files() {
  local repo="$1"; shift
  local extra allowed item
  allowed=(-e "$settings_rel")
  for item in "$@"; do allowed+=(-e "$item"); done
  extra="$(files_of "$repo" | grep -v -x -F "${allowed[@]}" || true)"
  if [ -n "$extra" ]; then
    problem "$(printf '%s\n' "$extra" | wc -l | tr -d ' ') unexpected files remain (for example $(printf '%s\n' "$extra" | head -n 1))"
  fi
}

# expect_no_empty_folders <repo>: below .claude/ no folder may be left without a file in it.
# The .claude/ folder itself is allowed to stay.
expect_no_empty_folders() {
  local empty
  empty="$(python3 - "$1" <<'PY'
import os, sys
top = os.path.join(sys.argv[1], ".claude")
for base, dirs, files in os.walk(top):
    if base == top:
        continue
    if not any(fs for _, _, fs in os.walk(base)):
        print(os.path.relpath(base, sys.argv[1]))
PY
)"
  if [ -n "$empty" ]; then
    problem "empty folders left behind: $(printf '%s' "$empty" | tr '\n' ' ')"
  fi
}

# expect_settings_clean <repo>: for a repo whose settings held nothing before the install.
# settings.json may be absent; if present it must be valid JSON with no deny rules and no hooks.
expect_settings_clean() {
  local verdict
  verdict="$(python3 - "$1/$settings_rel" <<'PY'
import json, os, sys
path = sys.argv[1]
if not os.path.exists(path):
    sys.exit(0)
try:
    with open(path, encoding="utf-8") as fh:
        data = json.load(fh)
except ValueError as err:
    print("settings.json is not valid JSON: %s" % err)
    sys.exit(0)
if not isinstance(data, dict):
    print("settings.json is not a JSON object")
    sys.exit(0)
deny = (data.get("permissions") or {}).get("deny") or []
if deny:
    print("settings.json still has %d deny rules (for example %s)" % (len(deny), deny[0]))
commands = [h.get("command") for groups in (data.get("hooks") or {}).values()
            for g in (groups or []) for h in (g.get("hooks") or [])]
if commands:
    print("settings.json still has %d hooks (for example %s)" % (len(commands), commands[0]))
PY
)"
  if [ -n "$verdict" ]; then
    while IFS= read -r line; do problem "$line"; done <<< "$verdict"
  fi
}

# expect_ac1_end_state <repo>: what AC-1 requires of an empty repo after install + uninstall
expect_ac1_end_state() {
  expect_only_files "$1"
  for part in skills agents hooks; do
    [ ! -e "$1/.claude/$part" ] || problem ".claude/$part still exists"
  done
  expect_no_empty_folders "$1"
  expect_manifest_gone "$1"
}

expect_usage() { # the output must be a usage message that covers the uninstall command
  printf '%s\n' "$out" | grep -q -i 'usage' || problem "no usage message in the output: $(first_line)"
  printf '%s\n' "$out" | grep -q -F -- '--uninstall' || problem "the usage message does not mention --uninstall: $(first_line)"
}

expect_unchanged() { # expect_unchanged <repo> <snapshot taken before>
  local now changed
  now="$(snapshot "$1")"
  if [ "$now" != "$2" ]; then
    changed="$(diff <(printf '%s\n' "$2") <(printf '%s\n' "$now") | grep -c '^[<>]')"
    problem "the repo changed: $changed snapshot lines differ (for example: $(diff <(printf '%s\n' "$2") <(printf '%s\n' "$now") | grep '^[<>]' | head -n 1 | cut -c 1-90))"
  fi
}

# ---------------------------------------------------------------- scenarios

echo "install.sh --uninstall"

# AC-1 ------------------------------------------------------------------
repo="$(new_repo ac1)"
install_into "$repo"
run "$install" --uninstall "$repo"
expect_exit_zero "uninstall"
expect_none_remain "$repo" "$repo.installed"
expect_ac1_end_state "$repo"
expect_output_names "$repo.installed" "removed"
finish "AC-1: uninstall from an empty repo removes every installed file, the empty folders and the manifest, and lists what it removed"

# AC-2 ------------------------------------------------------------------
repo="$(new_repo ac2)"
mkdir -p "$repo/.claude/skills/my-skill" "$repo/.claude/skills/verify-app" "$repo/.claude/agents" "$repo/.claude/hooks"
printf -- '---\nname: my-skill\ndescription: The user'"'"'s own skill.\n---\n\n# My skill\n\nKeep me.\n' > "$repo/.claude/skills/my-skill/SKILL.md"
printf -- '---\nname: my-agent\ndescription: The user'"'"'s own agent.\n---\n\nKeep me too.\n' > "$repo/.claude/agents/my-agent.md"
printf '#!/usr/bin/env bash\n# The user'"'"'s own hook.\nexit 0\n' > "$repo/.claude/hooks/my-hook.sh"
printf -- '---\nname: verify-app\ndescription: How to run this app.\n---\n\n# Verify the app\n\nGenerated while using the pipeline.\n' > "$repo/.claude/skills/verify-app/SKILL.md"
own="skills/my-skill/SKILL.md agents/my-agent.md hooks/my-hook.sh skills/verify-app/SKILL.md"
mkdir -p "$work/ac2-saved"
for item in $own; do
  mkdir -p "$work/ac2-saved/$(dirname "$item")"
  cp "$repo/.claude/$item" "$work/ac2-saved/$item"
done
install_into "$repo"
run "$install" --uninstall "$repo"
expect_exit_zero "uninstall"
for item in $own; do
  expect_same_bytes "$work/ac2-saved/$item" "$repo/.claude/$item" "the user's .claude/$item"
done
expect_none_remain "$repo" "$repo.installed"
expect_manifest_gone "$repo"
finish "AC-2: the user's own skill, agent, hook script and verify-app skill survive the uninstall byte for byte"

# AC-3 ------------------------------------------------------------------
repo="$(new_repo ac3)"
mkdir -p "$repo/.claude"
cat > "$repo/$settings_rel" <<'JSON'
{
  "permissions": {
    "allow": ["Bash(npm test)", "Bash(npm run lint)"],
    "deny": ["Bash(curl *)", "Bash(sudo *)"]
  },
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Bash",
        "hooks": [{"type": "command", "command": "./.claude/hooks/mine.sh", "timeout": 5}]
      }
    ]
  }
}
JSON
cp "$repo/$settings_rel" "$work/ac3-settings-before.json"
install_into "$repo"
cmp -s "$work/ac3-settings-before.json" "$repo/$settings_rel" && problem "setup: the install added nothing to settings.json"
run "$install" --uninstall "$repo"
expect_exit_zero "uninstall"
verdict="$(python3 - "$work/ac3-settings-before.json" "$repo/$settings_rel" <<'PY'
import json, os, sys
before_path, after_path = sys.argv[1], sys.argv[2]
with open(before_path, encoding="utf-8") as fh:
    before = json.load(fh)
if not os.path.exists(after_path):
    print("settings.json is gone")
    sys.exit(0)
try:
    with open(after_path, encoding="utf-8") as fh:
        after = json.load(fh)
except ValueError as err:
    print("settings.json is not valid JSON: %s" % err)
    sys.exit(0)
if after == before:
    sys.exit(0)
def deny(s): return (s.get("permissions") or {}).get("deny") or []
def allow(s): return (s.get("permissions") or {}).get("allow") or []
def commands(s):
    return [h.get("command") for groups in (s.get("hooks") or {}).values()
            for g in (groups or []) for h in (g.get("hooks") or [])]
details = []
extra = [r for r in deny(after) if r not in deny(before)]
lost = [r for r in deny(before) if r not in deny(after)]
if extra: details.append("%d deny rules from the installer remain (for example %s)" % (len(extra), extra[0]))
if lost: details.append("deny rules the user had are gone: %s" % ", ".join(lost))
if allow(after) != allow(before): details.append("the allow list changed")
extra = [c for c in commands(after) if c not in commands(before)]
lost = [c for c in commands(before) if c not in commands(after)]
if extra: details.append("%d hooks from the installer remain (for example %s)" % (len(extra), extra[0]))
if lost: details.append("hooks the user had are gone: %s" % ", ".join(lost))
print("settings.json is not equal to its pre-install JSON: " + ("; ".join(details) or "same entries, different structure: " + json.dumps(after)[:160]))
PY
)"
[ -z "$verdict" ] || problem "$verdict"
expect_manifest_gone "$repo"
finish "AC-3: settings.json returns to its pre-install content, keeping the user's entries and the shared Bash(sudo *) rule"

# AC-4 ------------------------------------------------------------------
repo="$(new_repo ac4)"
install_into "$repo"
edited="$(grep -m 1 '/SKILL\.md$' "$repo.installed" || head -n 1 "$repo.installed")"
if [ -z "$edited" ] || [ ! -f "$repo/$edited" ]; then
  problem "setup: no installed file to edit"
  edited=".claude/none"
else
  printf '\nA line the user added after installing.\n' >> "$repo/$edited"
  cp "$repo/$edited" "$work/ac4-edited"
fi
grep -v -x -F -- "$edited" "$repo.installed" > "$repo.others"
run "$install" --uninstall "$repo"
expect_exit_zero "uninstall"
[ -f "$work/ac4-edited" ] && expect_same_bytes "$work/ac4-edited" "$repo/$edited" "the edited file $edited"
if ! printf '%s\n' "$out" | grep -q -F -- "${edited#.claude/}"; then
  problem "output does not name the edited file $edited: $(first_line)"
fi
printf '%s\n' "$out" | grep -q -i 'modif' || problem "output does not say a file was kept because it was modified: $(first_line)"
expect_none_remain "$repo" "$repo.others"
expect_only_files "$repo" "$edited"
expect_no_empty_folders "$repo"
expect_manifest_gone "$repo"
finish "AC-4: a file edited after install is kept and named as modified, everything else and the manifest are removed"

# AC-5 ------------------------------------------------------------------
repo="$(new_repo ac5)"
mkdir -p "$repo/.claude/skills/my-skill"
printf -- '---\nname: my-skill\ndescription: The user'"'"'s own skill.\n---\n' > "$repo/.claude/skills/my-skill/SKILL.md"
printf '{"permissions":{"deny":["Bash(curl *)"]}}\n' > "$repo/$settings_rel"
before="$(snapshot "$repo")"
run "$install" --uninstall "$repo"
expect_exit_nonzero "uninstall without a manifest"
printf '%s\n' "$out" | grep -q -i 'manifest' || problem "the message does not say that no manifest was found: $(first_line)"
verdict="$(printf '%s' "$out" | python3 -c '
import re, sys
text = sys.stdin.read()
installer = re.search(r"(?<!un)install", text, re.I)
again = re.search(r"re-?run|again|\brun", text, re.I)
print("" if installer and again else "the message does not say that re-running the installer creates a manifest")
')"
[ -z "$verdict" ] || problem "$verdict: $(first_line)"
expect_unchanged "$repo" "$before"
finish "AC-5: uninstall without a manifest fails, says no manifest was found and to re-run the installer, and changes nothing"

# AC-6 ------------------------------------------------------------------
repo="$(new_repo ac6)"
install_into "$repo"
before="$(snapshot "$repo")"
run "$install" --uninstall --dry-run "$repo"
expect_exit_zero "uninstall --dry-run"
expect_output_names "$repo.installed" "would-be-removed"
expect_unchanged "$repo" "$before"
[ -f "$repo/$manifest_rel" ] || problem "$manifest_rel does not exist after the dry run"
finish "AC-6: --uninstall --dry-run lists what would be removed and changes no file, the manifest included"

# AC-7 ------------------------------------------------------------------
repo="$(new_repo ac7)"
install_into "$repo"
cp "$repo.installed" "$repo.installed-first"
run "$install" "$repo"
[ "$code" = 0 ] || problem "setup: the second install exited $code: $(first_line)"
[ -f "$repo/$manifest_rel" ] || problem "after the second install, $manifest_rel does not exist"
run "$install" --uninstall "$repo"
expect_exit_zero "uninstall"
expect_none_remain "$repo" "$repo.installed-first"
expect_ac1_end_state "$repo"
expect_settings_clean "$repo"
finish "AC-7: uninstall after installing twice reaches the same end state as after installing once"

# AC-8 ------------------------------------------------------------------
repo="$(new_repo ac8)"
install_into "$repo"
cp "$repo.installed" "$repo.installed-first"
snapshot "$repo" | grep -v -F -e "$manifest_rel" -e "$settings_rel" > "$repo.snapshot-first"
run "$install" --uninstall "$repo"
expect_exit_zero "first uninstall"
expect_manifest_gone "$repo"
run "$install" "$repo"
expect_exit_zero "install after uninstall"
snapshot "$repo" | grep -v -F -e "$manifest_rel" -e "$settings_rel" > "$repo.snapshot-second"
cmp -s "$repo.snapshot-first" "$repo.snapshot-second" || problem "the install after an uninstall is not the same set of files as the first install"
[ -f "$repo/$manifest_rel" ] || problem "the install after an uninstall wrote no $manifest_rel"
[ -f "$repo/$settings_rel" ] || problem "the install after an uninstall wrote no $settings_rel"
run "$install" --uninstall "$repo"
expect_exit_zero "second uninstall"
expect_none_remain "$repo" "$repo.installed-first"
expect_ac1_end_state "$repo"
expect_settings_clean "$repo"
finish "AC-8: installing again after an uninstall gives a complete install with a fresh manifest that uninstalls cleanly"

# AC-9 ------------------------------------------------------------------
repo="$(new_repo ac9-no-file)"
install_into "$repo"
run "$install" --uninstall "$repo"
expect_exit_zero "uninstall"
expect_manifest_gone "$repo"
expect_settings_clean "$repo"
finish "AC-9: with no settings.json before the install, uninstall leaves no installer deny rule or hook and valid JSON"

repo="$(new_repo ac9-empty-object)"
mkdir -p "$repo/.claude"
printf '{}\n' > "$repo/$settings_rel"
install_into "$repo"
run "$install" --uninstall "$repo"
expect_exit_zero "uninstall"
expect_manifest_gone "$repo"
[ -f "$repo/$settings_rel" ] || problem "the user's settings.json was deleted"
expect_settings_clean "$repo"
finish "AC-9: with an empty settings.json before the install, uninstall leaves no installer deny rule or hook and valid JSON"

# AC-10 -----------------------------------------------------------------
repo="$(new_repo ac10-no-target)"
install_into "$repo"
problems="" # this case does not depend on what the install wrote, only on the repo staying as it is
before="$(snapshot "$repo")"
out="$(cd "$repo" && "$install" --uninstall 2>&1)"; code=$?
expect_exit_nonzero "--uninstall with no target"
expect_usage
expect_unchanged "$repo" "$before"
finish "AC-10: --uninstall with no target fails with a usage message and removes nothing"

missing="$work/ac10-does-not-exist"
run "$install" --uninstall "$missing"
expect_exit_nonzero "--uninstall with a target that does not exist"
expect_usage
[ ! -e "$missing" ] || problem "the missing target $missing was created"
finish "AC-10: --uninstall with a target that does not exist fails with a usage message"

repo="$(new_repo ac10-dry-run-only)"
before="$(snapshot "$repo")"
run "$install" --dry-run "$repo"
expect_exit_nonzero "--dry-run without --uninstall"
expect_usage
expect_unchanged "$repo" "$before"
[ ! -e "$repo/.claude" ] || problem "something was installed into the target"
finish "AC-10: --dry-run without --uninstall fails with a usage message and installs nothing"

echo
total=$((passed + failed))
if [ "$fail" = 0 ]; then
  echo "All $total acceptance tests passed."
else
  echo "$failed of $total acceptance tests FAILED."
fi
exit "$fail"
