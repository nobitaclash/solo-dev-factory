#!/usr/bin/env bash
# Acceptance tests for product/specs/install-preview.md (AC-1 .. AC-10).
# Run from anywhere: ./tests/acceptance/install-preview.sh
#
# Every scenario builds its own fresh Git repo under one mktemp -d folder, which is removed on exit.
# Nothing in this repository is written to. Requirements: bash, python3, git.
#
# The spec fixes what the preview tells the reader, not its wording, so text checks are loose and
# case-insensitive:
#   - "nothing was changed": "nothing was/is changed", "no changes", "changes nothing" or "dry run"
#     (the option name --dry-run itself does not count);
#   - counts: the number next to the word add / replace / identical on one line, in either order
#     ("add 23 files", "Would add: 23", "23 files to add", "23 files are already identical");
#   - a file counts as listed when its path below .claude/ appears anywhere in the output;
#   - what happens to settings.json: the word is looked for on the line naming settings.json or on
#     the line right before or after it.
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

first_line() { printf '%s\n' "$out" | head -n 1 | cut -c 1-160; }

new_repo() { # new_repo <name>: create a Git repo with one file and one empty folder of the user's, print its path
  local repo="$work/$1"
  mkdir -p "$repo/docs"
  git -C "$repo" init -q
  printf '# A project\n' > "$repo/README.md"
  printf '%s\n' "$repo"
}

# snapshot <repo>: one line per file (mode, checksum) and per folder (mode), the repo folder itself
# and empty folders included, sorted. Only what is inside .git is left out.
snapshot() {
  python3 - "$1" <<'PY'
import hashlib, os, stat, sys
repo = sys.argv[1]
def mode(path):
    return "%04o" % stat.S_IMODE(os.lstat(path).st_mode)
lines = ["D . %s" % mode(repo)]
for base, dirs, files in os.walk(repo):
    if base == repo and ".git" in dirs:
        dirs.remove(".git")
        lines.append("D .git")
    for d in list(dirs):
        path = os.path.join(base, d)
        if os.path.islink(path):
            lines.append("L %s -> %s" % (os.path.relpath(path, repo), os.readlink(path)))
        else:
            lines.append("D %s %s" % (os.path.relpath(path, repo), mode(path)))
    for f in files:
        path = os.path.join(base, f)
        if os.path.islink(path):
            lines.append("L %s -> %s" % (os.path.relpath(path, repo), os.readlink(path)))
        else:
            with open(path, "rb") as fh:
                digest = hashlib.sha256(fh.read()).hexdigest()
            lines.append("F %s %s %s" % (os.path.relpath(path, repo), mode(path), digest))
print("\n".join(sorted(lines)))
PY
}

files_of() { # files_of <repo>: sorted list of file paths outside .git
  (cd "$1" && find . -path ./.git -prune -o \( -type f -o -type l \) -print | sed 's|^\./||' | LC_ALL=C sort)
}

# install_into <repo> [installer args...]: really install, record the files the installer created
# (without settings.json and the manifest) in "$repo.installed".
install_into() {
  local repo="$1"; shift
  files_of "$repo" > "$repo.before"
  run "$install" "$repo" "$@"
  [ "$code" = 0 ] || problem "setup: install exited $code: $(first_line)"
  files_of "$repo" > "$repo.after"
  LC_ALL=C comm -13 "$repo.before" "$repo.after" | grep -v -x -F -e "$manifest_rel" -e "$settings_rel" > "$repo.installed"
  [ -s "$repo.installed" ] || problem "setup: the install created no files"
  [ -f "$repo/$manifest_rel" ] || problem "setup: after install, $manifest_rel does not exist"
}

lines_in() { wc -l < "$1" | tr -d ' '; }

# kit_files_below_claude <repo>: number of files below .claude/ other than settings.json and the manifest
kit_files_below_claude() {
  if [ -d "$1/.claude" ]; then
    files_of "$1" | grep '^\.claude/' | grep -v -x -F -e "$manifest_rel" -e "$settings_rel" | wc -l | tr -d ' '
  else
    echo 0
  fi
}

# The situations of the spec. Each takes the path of a fresh repo from new_repo.
make_installed() { install_into "$1"; }

make_edited() { # installed, then the user edits .claude/skills/spec/SKILL.md
  install_into "$1"
  if [ -f "$1/.claude/skills/spec/SKILL.md" ]; then
    printf '\nA line the user added after installing.\n' >> "$1/.claude/skills/spec/SKILL.md"
  else
    problem "setup: the install did not create .claude/skills/spec/SKILL.md"
  fi
}

make_user_settings() { # not installed; the user's own allow list and hook
  mkdir -p "$1/.claude/hooks"
  printf '#!/usr/bin/env bash\n# The user'"'"'s own hook.\nexit 0\n' > "$1/.claude/hooks/mine.sh"
  chmod +x "$1/.claude/hooks/mine.sh"
  cat > "$1/$settings_rel" <<'JSON'
{
  "permissions": {
    "allow": ["Bash(npm test)", "Bash(npm run lint)"]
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
}

make_invalid_settings() { # not installed; settings.json is not valid JSON
  mkdir -p "$1/.claude"
  printf '{ "permissions": { "allow": ["Bash(npm test)"], }\n' > "$1/$settings_rel"
}

expect_exit_zero() { # expect_exit_zero <what ran>
  [ "$code" = 0 ] || problem "$1: expected exit 0, got $code: $(first_line)"
}

expect_exit_nonzero() { # expect_exit_nonzero <what ran>
  [ "$code" != 0 ] || problem "$1: expected a non-zero exit, got 0: $(first_line)"
}

expect_same_bytes() { # expect_same_bytes <saved copy> <file in repo> <label>
  if [ ! -f "$2" ]; then
    problem "$3 is gone"
  elif ! cmp -s "$1" "$2"; then
    problem "$3 changed"
  fi
}

expect_unchanged() { # expect_unchanged <repo> <snapshot taken before>
  local now changed
  now="$(snapshot "$1")"
  if [ "$now" != "$2" ]; then
    changed="$(diff <(printf '%s\n' "$2") <(printf '%s\n' "$now") | grep -c '^[<>]')"
    problem "the repo changed: $changed snapshot lines differ (for example: $(diff <(printf '%s\n' "$2") <(printf '%s\n' "$now") | grep '^[<>]' | head -n 1 | cut -c 1-90))"
  fi
}

expect_usage() {
  printf '%s\n' "$out" | grep -q -i 'usage' || problem "no usage message in the output: $(first_line)"
}

lists() { # lists <path below .claude/>: true when the output names it
  printf '%s\n' "$out" | grep -q -F -- "$1"
}

expect_lists() { # expect_lists <path below .claude/>
  lists "$1" || problem "the output does not list $1: $(first_line)"
}

# count_of add|replace|identical: print the number the output gives next to that word, or nothing.
count_of() {
  printf '%s\n' "$out" | python3 -c '
import re, sys
word = {"add": r"add(?:ed|ing|s)?", "replace": r"replac(?:e|ed|es|ing)", "identical": r"identical"}[sys.argv[1]]
after = re.compile(r"\b%s\b[\s:=]*(\d+)\b" % word, re.I)             # "add 23 files", "identical: 23"
before = re.compile(r"\b(\d+)(?:\s+[A-Za-z]+){0,5}?\s+%s\b" % word, re.I)  # "23 files to add", "23 files are already identical"
for line in sys.stdin:
    found = after.search(line) or before.search(line)
    if found:
        print(found.group(1))
        break
' "$1"
}

# says_about_settings <regex>: true when the regex matches (ignoring case) on a line that names
# settings.json, or on the line right before or after it.
says_about_settings() {
  printf '%s\n' "$out" | python3 -c '
import re, sys
lines = sys.stdin.read().splitlines()
want = re.compile(sys.argv[1], re.I)
for i, line in enumerate(lines):
    if "settings.json" in line.lower() and any(want.search(l) for l in lines[max(0, i - 1):i + 2]):
        sys.exit(0)
sys.exit(1)
' "$1"
}

expect_says_nothing_changed() {
  printf '%s\n' "$out" | python3 -c '
import re, sys
want = r"nothing (was |is |has been |will be |would be |gets )?(changed|written|modified|touched)|no changes|no files? (was|were|is|are) (changed|written)|changes nothing|(?<![-\w])dry[ -]?run"
sys.exit(0 if re.search(want, sys.stdin.read(), re.I) else 1)
' || problem "the output does not say that nothing was changed: $(first_line)"
}

# expect_is_preview: the command produced a preview and not an error. Every preview says what
# happens to settings.json, so that is the sign looked for.
expect_is_preview() {
  printf '%s\n' "$out" | grep -q -i -F 'settings.json' || problem "the output is not a preview (it says nothing about settings.json): $(first_line)"
}

# expect_empty_repo_preview <repo>: everything AC-1 asks of the output and the repo
expect_empty_repo_preview() {
  local n
  expect_exit_zero "install --dry-run"
  expect_says_nothing_changed
  n="$(count_of add)"
  if [ -z "$n" ]; then
    problem "the output does not name the number of files to add: $(first_line)"
  elif [ "$n" -lt 1 ]; then
    problem "the output says $n files would be added to an empty repo"
  fi
  expect_lists "skills/spec/SKILL.md"
  expect_lists "hooks/tester-write-lock.sh"
  says_about_settings 'creat' || problem "the output does not say settings.json would be created: $(first_line)"
  [ ! -e "$1/.claude" ] || problem "the repo now has a .claude/ folder"
}

# ---------------------------------------------------------------- scenarios

echo "install.sh --dry-run"

# AC-1 ------------------------------------------------------------------
repo="$(new_repo ac1)"
run "$install" --dry-run "$repo"
expect_empty_repo_preview "$repo"
finish "AC-1: --dry-run on a repo without .claude/ exits 0, says nothing was changed, names the number of files to add, lists them, says settings.json would be created, and creates no .claude/"

# AC-2 ------------------------------------------------------------------
# The files of the web pack are found by really installing with and without it into two other repos.
with_pack="$(new_repo ac2-with-pack)"
without_pack="$(new_repo ac2-without-pack)"
install_into "$with_pack"
install_into "$without_pack" --pack none
LC_ALL=C comm -23 "$with_pack.installed" "$without_pack.installed" > "$work/ac2-pack-files"
[ -s "$work/ac2-pack-files" ] || problem "setup: the web pack installs no files of its own"
repo="$(new_repo ac2)"
run "$install" --dry-run "$repo" --pack none
expect_exit_zero "install --dry-run --pack none"
expect_lists "skills/spec/SKILL.md"
for item in skills/quality-loop/SKILL.md hooks/tester-write-lock.sh; do
  lists "$item" && problem "the output lists $item, a file of the web pack"
done
named=0; example=""
while IFS= read -r rel; do
  if lists "${rel#.claude/}"; then
    named=$((named + 1))
    [ -n "$example" ] || example="$rel"
  fi
done < "$work/ac2-pack-files"
[ "$named" = 0 ] || problem "the output lists $named of $(lines_in "$work/ac2-pack-files") web pack files (for example $example)"
[ ! -e "$repo/.claude" ] || problem "the repo now has a .claude/ folder"
finish "AC-2: --dry-run --pack none lists the core files and no file of the web pack"

# AC-3 ------------------------------------------------------------------
repo="$(new_repo ac3)"
make_installed "$repo"
fresh="$(lines_in "$repo.installed")"
run "$install" --dry-run "$repo"
expect_exit_zero "install --dry-run"
n="$(count_of add)"
[ "$n" = 0 ] || problem "expected \"add 0 files\", the output gives ${n:-no number} for add: $(first_line)"
n="$(count_of replace)"
[ "$n" = 0 ] || problem "expected \"replace 0 files\", the output gives ${n:-no number} for replace: $(first_line)"
n="$(count_of identical)"
[ "$n" = "$fresh" ] || problem "expected $fresh identical files (what a fresh install adds), the output gives ${n:-no number}: $(first_line)"
finish "AC-3: --dry-run on an unedited install says add 0 files, replace 0 files, and as many identical files as a fresh install adds"

# AC-4 ------------------------------------------------------------------
repo="$(new_repo ac4)"
make_edited "$repo"
[ -f "$repo/.claude/skills/spec/SKILL.md" ] && cp "$repo/.claude/skills/spec/SKILL.md" "$work/ac4-edited"
run "$install" --dry-run "$repo"
expect_exit_zero "install --dry-run"
n="$(count_of replace)"
[ "$n" = 1 ] || problem "expected 1 file to replace, the output gives ${n:-no number} for replace: $(first_line)"
expect_lists "skills/spec/SKILL.md"
n="$(count_of add)"
[ "$n" = 0 ] || problem "expected 0 files to add, the output gives ${n:-no number} for add: $(first_line)"
if [ -f "$work/ac4-edited" ]; then
  expect_same_bytes "$work/ac4-edited" "$repo/.claude/skills/spec/SKILL.md" "the edited file .claude/skills/spec/SKILL.md"
fi
finish "AC-4: --dry-run lists an edited .claude/skills/spec/SKILL.md as the one file that would be replaced and leaves its content as it is"

# AC-5 ------------------------------------------------------------------
repo="$(new_repo ac5)"
make_user_settings "$repo"
cp "$repo/$settings_rel" "$work/ac5-settings-before.json"
run "$install" --dry-run "$repo"
expect_exit_zero "install --dry-run"
says_about_settings 'merg' || problem "the output does not say settings.json would be merged: $(first_line)"
expect_same_bytes "$work/ac5-settings-before.json" "$repo/$settings_rel" "the user's $settings_rel"
finish "AC-5: --dry-run says the user's settings.json would be merged and leaves it byte-identical"

# AC-6 ------------------------------------------------------------------
repo="$(new_repo ac6)"
make_invalid_settings "$repo"
cp "$repo/$settings_rel" "$work/ac6-settings-before"
run "$install" --dry-run "$repo"
says_about_settings 'stop|not valid|invalid|abort|fail|cannot|can ?not' \
  || problem "the output does not say the install would stop at settings.json: $(first_line)"
printf '%s\n' "$out" | grep -q -i 'traceback' && problem "the output is a Python traceback, not a preview"
expect_same_bytes "$work/ac6-settings-before" "$repo/$settings_rel" "the invalid $settings_rel"
finish "AC-6: --dry-run on a repo with an invalid settings.json says the install would stop there and leaves the file as it is"

# What the spec adds ("a real install on the same repo fails without copying files, as today") is
# asserted only as far as the installer behaved that way when this spec was approved: it exits
# non-zero and leaves settings.json alone, but it has copied the kit files and written a manifest by then.
repo="$(new_repo ac6-real)"
make_invalid_settings "$repo"
cp "$repo/$settings_rel" "$work/ac6-real-settings-before"
run "$install" "$repo"
expect_exit_nonzero "a real install with an invalid settings.json"
expect_same_bytes "$work/ac6-real-settings-before" "$repo/$settings_rel" "the invalid $settings_rel"
finish "AC-6: a real install on a repo with an invalid settings.json still exits non-zero and leaves settings.json as it is"

# AC-7 ------------------------------------------------------------------
# One test per situation. A run that only prints an error also changes nothing, so each test first
# requires that the output is a preview.
ac7() { # ac7 <repo name> <situation builder or ""> <exit must be 0: yes|no> <test name>
  local repo before
  repo="$(new_repo "$1")"
  [ -z "$2" ] || "$2" "$repo"
  before="$(snapshot "$repo")"
  run "$install" --dry-run "$repo"
  [ "$3" = no ] || expect_exit_zero "install --dry-run"
  expect_is_preview
  expect_unchanged "$repo" "$before"
  finish "$4"
}
ac7 ac7-empty "" yes "AC-7: no file, folder or mode differs after --dry-run on a repo without .claude/ (situation of AC-1)"
ac7 ac7-installed make_installed yes "AC-7: no file, folder or mode differs after --dry-run on an unedited install, the manifest included (situation of AC-3)"
ac7 ac7-edited make_edited yes "AC-7: no file, folder or mode differs after --dry-run on an install with an edited file, the manifest included (situation of AC-4)"
ac7 ac7-user-settings make_user_settings yes "AC-7: no file, folder or mode differs after --dry-run on a repo with the user's own settings.json (situation of AC-5)"
ac7 ac7-invalid-settings make_invalid_settings no "AC-7: no file, folder or mode differs after --dry-run on a repo with an invalid settings.json (situation of AC-6)"

# AC-8 ------------------------------------------------------------------
# The output of --uninstall --dry-run as it was when this spec was approved: a first line saying it
# is a dry run and nothing is changed, one "would remove" line per installed file, and a summary.
repo="$(new_repo ac8)"
make_installed "$repo"
count="$(lines_in "$repo.installed")"
before="$(snapshot "$repo")"
run "$install" --uninstall --dry-run "$repo"
expect_exit_zero "uninstall --dry-run"
printf '%s\n' "$out" | head -n 1 | grep -q -i 'dry run: nothing is changed\. uninstalling' \
  || problem "the first line is no longer \"Dry run: nothing is changed. Uninstalling ...\": $(first_line)"
missing=0; example=""
while IFS= read -r rel; do
  if ! printf '%s\n' "$out" | grep -q -E -- "^ +would remove +${rel//./\\.}\$"; then
    missing=$((missing + 1))
    [ -n "$example" ] || example="$rel"
  fi
done < "$repo.installed"
[ "$missing" = 0 ] || problem "$missing of $count installed files have no \"would remove\" line (for example $example)"
printf '%s\n' "$out" | grep -q -E -- "^ +would remove +${manifest_rel//./\\.}\$" || problem "no \"would remove\" line for the manifest"
printf '%s\n' "$out" | tail -n 1 | grep -q -E "^Would remove $count files, [0-9]+ settings entries and [0-9]+ empty folders; kept 0 modified\.\$" \
  || problem "the last line is not the summary \"Would remove $count files, ... settings entries and ... empty folders; kept 0 modified.\": $(printf '%s\n' "$out" | tail -n 1 | cut -c 1-160)"
printf '%s\n' "$out" | grep -q -i -E 'would (add|replace)|identical' && problem "the uninstall dry run now prints install preview lines"
expect_unchanged "$repo" "$before"
finish "AC-8: --uninstall --dry-run still exits 0, lists what would be removed in the same form as before, and changes nothing"

# AC-9 ------------------------------------------------------------------
repo="$(new_repo ac9-after-path)"
run "$install" "$repo" --dry-run
expect_empty_repo_preview "$repo"
after_path="$(count_of add)"
run "$install" --dry-run "$repo"
before_path="$(count_of add)"
[ "$after_path" = "$before_path" ] || problem "the number of files to add differs by argument order: ${after_path:-none} after the path, ${before_path:-none} before it"
finish "AC-9: --dry-run given after the path previews exactly like --dry-run given before it"

missing_dir="$work/no/such/dir"
run "$install" --dry-run "$missing_dir"
expect_exit_nonzero "--dry-run with a path that does not exist"
expect_usage
[ ! -e "$work/no" ] || problem "the missing path $missing_dir was created"
finish "AC-9: --dry-run with a path that does not exist exits non-zero with the usage message"

# AC-10 -----------------------------------------------------------------
ac10() { # ac10 <repo name> <test name> [installer args...]
  local repo n real name="$2"
  repo="$(new_repo "$1")"; shift 2
  run "$install" --dry-run "$repo" "$@"
  expect_exit_zero "install --dry-run"
  n="$(count_of add)"
  [ -n "$n" ] || problem "the preview does not name the number of files to add: $(first_line)"
  [ ! -e "$repo/.claude" ] || problem "the preview created .claude/, so the count of the real install proves nothing"
  run "$install" "$repo" "$@"
  expect_exit_zero "the real install"
  real="$(kit_files_below_claude "$repo")"
  [ -z "$n" ] || [ "$n" = "$real" ] || problem "the preview said $n files would be added, the real install added $real"
  finish "$name"
}
ac10 ac10 "AC-10: the number of files the preview says it would add to an empty repo equals what a real install adds below .claude/"
ac10 ac10-pack-none "AC-10: with --pack none, the number of files the preview says it would add equals what a real install adds below .claude/" --pack none

echo
total=$((passed + failed))
if [ "$fail" = 0 ]; then
  echo "All $total acceptance tests passed."
else
  echo "$failed of $total acceptance tests FAILED."
fi
exit "$fail"
