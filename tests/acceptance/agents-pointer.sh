#!/usr/bin/env bash
# Acceptance tests for product/specs/agents-pointer.md (AC-1 .. AC-12; AC-13 is a live check).
# Run from anywhere: ./tests/acceptance/agents-pointer.sh
#
# Every scenario builds its own fresh Git repo under one mktemp -d folder, which is removed on exit.
# Nothing in this repository is written to. Requirements: bash, python3, git.
#
# The spec fixes what the installer does, not its wording, so nothing here depends on exact text:
#   - a marker is a line that is an HTML comment (<!-- ... -->) containing "solo-dev-factory"; the
#     begin marker also contains "begin", the end marker "end" (ignoring case). The block is
#     everything from the begin marker line to the end marker line, both included;
#   - "the output says X about AGENTS.md" means: one output line names AGENTS.md and holds a word of
#     that meaning (skip / kept / marker / add / current / replace ...), ignoring case.
# A test that depends on the block being there first requires that the install really wrote one, so
# no check passes only because nothing happened.
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
work="$(mktemp -d)"
trap 'rm -r "$work"' EXIT
install="$root/install.sh"
manifest_rel=".claude/solo-dev-factory.manifest.json"
spec_skill_rel=".claude/skills/spec/SKILL.md"
helper="$work/agents-helper.py"

fail=0
passed=0
failed=0
problems=""
out=""
code=0

# Words the output may use, as case-insensitive regular expressions.
re_skip='\bskip\w*|\bno\b|\bnot\b|\bwithout\b|\bmissing\b|\babsent\b|\buntouched\b|\bleft alone\b'
re_kept='\bkept\b|\bkeep\w*|\bchanged\b|\bmodif\w*|\bedited\b'
re_marker='\bmarkers?\b'
re_add='\badd(s|ed|ing)?\b|\bappend\w*'
re_current='\bcurrent\b|\bidentical\b|\bup[ -]to[ -]date\b|\bunchanged\b'
re_replace='\breplac\w*|\bupdat\w*|\brefresh\w*'

# ---------------------------------------------------------------- helpers

# Everything that reads or rebuilds AGENTS.md works on bytes and lives in one Python file.
cat > "$helper" <<'PY'
import os, re, sys

def lines_of(path):
    with open(path, "rb") as fh:
        return fh.read().splitlines(keepends=True)

def kind(line):  # "begin", "end" or None
    text = line.strip()
    if not (text.startswith(b"<!--") and text.endswith(b"-->")):
        return None
    low = text.lower()
    if b"solo-dev-factory" not in low:
        return None
    if b"begin" in low:
        return "begin"
    if b"end" in low:
        return "end"
    return None

def markers(lines):
    begins = [i for i, l in enumerate(lines) if kind(l) == "begin"]
    ends = [i for i, l in enumerate(lines) if kind(l) == "end"]
    return begins, ends

def parts(path):  # (before, block, after) as lists of lines, or None when there is not exactly one block
    lines = lines_of(path)
    begins, ends = markers(lines)
    if len(begins) != 1 or len(ends) != 1 or begins[0] > ends[0]:
        return None
    return lines[:begins[0]], lines[begins[0]:ends[0] + 1], lines[ends[0] + 1:]

def need_parts(path):
    found = parts(path)
    if found is None:
        sys.exit(1)
    return found

def write(path, chunks):
    with open(path, "wb") as fh:
        fh.write(b"".join(chunks))

def closed(lines):  # the same lines, the last one ending with a newline
    if lines and not lines[-1].endswith(b"\n"):
        return lines[:-1] + [lines[-1] + b"\n"]
    return lines

def edit_inside(block):  # change the first line with text between the markers
    for i in range(1, len(block) - 1):
        body = block[i].rstrip(b"\r\n")
        if body.strip():
            ending = block[i][len(body):]
            return block[:i] + [body + b" (a change the owner made)" + ending] + block[i + 1:]
    sys.exit(1)

command, args = sys.argv[1], sys.argv[2:]

if command == "count":  # count <file>: "<begin markers> <end markers>"
    begins, ends = markers(lines_of(args[0]))
    print(len(begins), len(ends))

elif command == "split":  # split <file> <prefix>: write <prefix>.before, .block and .after
    before, block, after = need_parts(args[0])
    write(args[1] + ".before", before)
    write(args[1] + ".block", block)
    write(args[1] + ".after", after)

elif command == "paths":  # paths <file>: every .claude/... and product/... path the block names
    _, block, _ = need_parts(args[0])
    text = b"".join(block).decode("utf-8", "replace")
    seen = []
    for found in re.findall(r"(?<![\w-])(?:\.claude|product)/[\w./-]+", text):
        found = found.rstrip(".,;:")
        if found not in seen:
            seen.append(found)
    print("\n".join(seen))

elif command == "edit-inside":  # edit-inside <file>
    before, block, after = need_parts(args[0])
    write(args[0], before + edit_inside(block) + after)

elif command == "move-middle":  # move-middle <file>: block to the middle, new owner text at the end
    before, block, after = need_parts(args[0])
    if len(before) < 2:
        sys.exit(1)
    half = len(before) // 2
    write(args[0], before[:half] + closed(block) + closed(before[half:]) + closed(after)
          + [b"\n", b"## Added after the block was moved\n", b"\n", b"The owner wrote this later. Keep it.\n"])

elif command == "drop-end":  # drop-end <file>: remove the end marker line
    before, block, after = need_parts(args[0])
    write(args[0], before + block[:-1] + after)

elif command == "second-begin":  # second-begin <file>: a second begin marker above the block
    before, block, after = need_parts(args[0])
    write(args[0], closed(before) + [block[0], b"A line between two begin markers.\n"] + block + after)

elif command == "says":  # says <regex>: stdin has a line naming AGENTS.md that matches the regex
    want = re.compile(args[0], re.I)
    for line in sys.stdin.read().splitlines():
        if "agents.md" in line.lower() and want.search(line):
            sys.exit(0)
    sys.exit(1)

elif command == "prefix":  # prefix <original> <before part>: "" when before is the original, alone
    with open(args[0], "rb") as fh:  # or followed by one line ending; otherwise what is wrong
        original = fh.read()
    with open(args[1], "rb") as fh:
        before = fh.read()
    if not before.startswith(original):
        print("the owner's text is not what it was")
    else:
        added = before[len(original):]
        ending = b"\r\n" if b"\r\n" in original else b"\n"
        # A file that ends with a newline may get one blank line; one that does not also gets the
        # newline that ends its last line. Both in the file's own line ending.
        allowed = (b"", ending) if original.endswith(b"\n") else (b"", ending, ending * 2)
        if added not in allowed:
            print("after the owner's text came %r, expected nothing or one blank line in the file's own line ending" % added[:40])

else:
    sys.exit("unknown command " + command)
PY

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

# agents_line: the first output line naming AGENTS.md, for messages
agents_line() {
  local line
  line="$(printf '%s\n' "$out" | grep -i -m 1 -F 'agents.md' | cut -c 1-160)"
  if [ -n "$line" ]; then
    printf 'the output says: %s' "$line"
  else
    printf 'no output line names AGENTS.md; the output begins: %s' "$(first_line)"
  fi
}

new_repo() { # new_repo <name>: create a Git repo with one file of the user's, print its path
  local repo="$work/$1"
  mkdir -p "$repo"
  git -C "$repo" init -q
  printf '# A project\n' > "$repo/README.md"
  printf '%s\n' "$repo"
}

# owner_text: the owner's own AGENTS.md. It holds a comment of the owner's, text that is not ASCII
# and a line with trailing spaces, so a rewrite that normalises anything shows up as a byte difference.
owner_text() {
  printf '# Working rules\n\n'
  printf '<!-- the owner'"'"'s own comment, not a marker -->\n'
  printf 'Always run the tests before you commit.  \n'
  printf 'Quy t\341\272\257c: vi\341\272\277t test tr\306\260\341\273\233c khi vi\341\272\277t code.\n\n'
  printf '## Skills\n\n'
  printf -- '- Other skills live in `.agents/skills/`.\n'
  printf -- '- Ask before adding a dependency.\n'
}

# repo_with_agents <name>: a fresh repo with the owner's AGENTS.md; the original is saved as <repo>.original
repo_with_agents() {
  local repo
  repo="$(new_repo "$1")"
  owner_text > "$repo/AGENTS.md"
  cp "$repo/AGENTS.md" "$repo.original"
  printf '%s\n' "$repo"
}

# snapshot <repo>: one line per file (mode, checksum), link and folder (mode), sorted. Only what is
# inside .git is left out.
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
    for name in dirs + files:
        path = os.path.join(base, name)
        rel = os.path.relpath(path, repo)
        if os.path.islink(path):
            lines.append("L %s -> %s" % (rel, os.readlink(path)))
        elif os.path.isdir(path):
            lines.append("D %s %s" % (rel, mode(path)))
        else:
            with open(path, "rb") as fh:
                lines.append("F %s %s %s" % (rel, mode(path), hashlib.sha256(fh.read()).hexdigest()))
print("\n".join(sorted(lines)))
PY
}

expect_exit_zero() { # expect_exit_zero <what ran>
  [ "$code" = 0 ] || problem "$1: expected exit 0, got $code: $(first_line)"
}

expect_same_bytes() { # expect_same_bytes <saved copy> <file> <label>
  if [ ! -f "$2" ]; then
    problem "$3 is gone"
  elif ! cmp -s "$1" "$2"; then
    problem "$3 is not byte-identical to what it was ($(wc -c < "$1" | tr -d ' ') bytes then, $(wc -c < "$2" | tr -d ' ') now)"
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

says_about_agents() { # says_about_agents <regex>: true when a line naming AGENTS.md matches it
  printf '%s\n' "$out" | python3 "$helper" says "$1"
}

expect_says() { # expect_says <regex> <what the output should say about AGENTS.md>
  says_about_agents "$1" || problem "no output line names AGENTS.md and says $2 ($(agents_line))"
}

marker_count() { python3 "$helper" count "$1"; } # "<begin markers> <end markers>"

has_block() { # has_block <file>: true when the file holds exactly one begin marker with one end marker after it
  [ -f "$1" ] && python3 "$helper" split "$1" "$work/scratch" 2>/dev/null
}

# split_block <file> <prefix>: write the bytes before the block, the block and the bytes after it to
# <prefix>.before, <prefix>.block and <prefix>.after
split_block() { python3 "$helper" split "$1" "$2"; }

# install_ok <repo> [installer args...]: a real install that must exit 0
install_ok() {
  run "$install" "$@"
  [ "$code" = 0 ] || problem "setup: install exited $code: $(first_line)"
}

# install_with_block <repo> [installer args...]: install, then require that AGENTS.md got its block.
# Returns 1 when it did not, so the caller can leave out checks that would mean nothing.
install_with_block() {
  install_ok "$@"
  if has_block "$1/AGENTS.md"; then
    return 0
  fi
  problem "the install wrote no block to AGENTS.md (begin and end markers found: $(marker_count "$1/AGENTS.md"))"
  return 1
}

# ---------------------------------------------------------------- scenarios

echo "install.sh: the pointer block in AGENTS.md"

# AC-1 ------------------------------------------------------------------
repo="$(repo_with_agents ac1)"
if install_with_block "$repo"; then
  split_block "$repo/AGENTS.md" "$work/ac1"
  [ -z "$(tr -d ' \t\r\n' < "$work/ac1.after")" ] || problem "AGENTS.md does not end with the block: text follows the end marker"
  for path in product/STATE.md .claude/skills/spec/SKILL.md .claude/skills/build/SKILL.md \
              .claude/skills/next-step/SKILL.md .claude/skills/quality-loop/SKILL.md; do
    grep -q -F -- "$path" "$work/ac1.block" || problem "the block does not name $path"
  done
  named=0
  while IFS= read -r path; do
    [ -n "$path" ] || continue
    named=$((named + 1))
    case "$path" in
      product/STATE.md|.claude/skills/verify-app/SKILL.md) continue ;;
    esac
    [ -e "$repo/$path" ] || problem "the block names $path, which does not exist in the repo"
  done < <(python3 "$helper" paths "$repo/AGENTS.md")
  [ "$named" != 0 ] || problem "the block names no path below .claude/ or product/"
fi
finish "AC-1: install ends AGENTS.md with one block between solo-dev-factory markers that names the state file and the skill files, and every other path it names exists"

# AC-2 ------------------------------------------------------------------
repo="$(repo_with_agents ac2)"
if install_with_block "$repo"; then
  split_block "$repo/AGENTS.md" "$work/ac2"
  printf '\n' | cat "$repo.original" - > "$work/ac2.original-plus-newline"
  if ! cmp -s "$repo.original" "$work/ac2.before" && ! cmp -s "$work/ac2.original-plus-newline" "$work/ac2.before"; then
    problem "the part before the begin marker is neither the original file nor the original plus one blank line ($(wc -c < "$repo.original" | tr -d ' ') bytes originally, $(wc -c < "$work/ac2.before" | tr -d ' ') before the marker now)"
  fi
fi
finish "AC-2: the part of AGENTS.md before the begin marker is the original file byte for byte, apart from at most one added blank line"

# AC-3 ------------------------------------------------------------------
repo="$(repo_with_agents ac3)"
if install_with_block "$repo"; then
  install_ok "$repo"
  [ "$(marker_count "$repo/AGENTS.md")" = "1 1" ] || problem "after the second install: expected 1 begin and 1 end marker, found $(marker_count "$repo/AGENTS.md")"
  cp "$repo/AGENTS.md" "$work/ac3-second"
  install_ok "$repo"
  [ "$(marker_count "$repo/AGENTS.md")" = "1 1" ] || problem "after the third install: expected 1 begin and 1 end marker, found $(marker_count "$repo/AGENTS.md")"
  expect_same_bytes "$work/ac3-second" "$repo/AGENTS.md" "AGENTS.md after the third install"
fi
finish "AC-3: after a second and a third install there is still exactly one begin and one end marker and the file is the same"

# AC-4 ------------------------------------------------------------------
# ac4 <repo name> <also edit a line inside the moved block: yes|no> <test name>
ac4() {
  local repo
  repo="$(repo_with_agents "$1")"
  if install_with_block "$repo"; then
    split_block "$repo/AGENTS.md" "$work/$1-fresh"
    if ! python3 "$helper" move-middle "$repo/AGENTS.md"; then
      problem "setup: could not move the block to the middle of AGENTS.md"
    else
      [ "$2" = no ] || python3 "$helper" edit-inside "$repo/AGENTS.md" || problem "setup: the block has no line to edit"
      split_block "$repo/AGENTS.md" "$work/$1-moved"
      [ -s "$work/$1-moved.after" ] || problem "setup: no text follows the moved block"
      install_ok "$repo"
      [ "$(marker_count "$repo/AGENTS.md")" = "1 1" ] || problem "expected 1 begin and 1 end marker after installing again, found $(marker_count "$repo/AGENTS.md")"
      if split_block "$repo/AGENTS.md" "$work/$1-again"; then
        cmp -s "$work/$1-moved.before" "$work/$1-again.before" || problem "the text before the block changed"
        cmp -s "$work/$1-moved.after" "$work/$1-again.after" || problem "the text after the block changed"
        # The block itself, without the newline that ends its last line (the fresh one may be the end of the file).
        if [ "$(cat "$work/$1-fresh.block")" != "$(cat "$work/$1-again.block")" ]; then
          problem "the block in the middle is not the block a fresh install writes"
        fi
      fi
    fi
  fi
  finish "$3"
}
ac4 ac4-moved no "AC-4: a block moved to the middle of the file is replaced where it stands, the text before and after it is unchanged, and no second block appears"
ac4 ac4-moved-outdated yes "AC-4: a moved block with a changed line is brought back to the current block where it stands, the text before and after it is unchanged"

# AC-5 ------------------------------------------------------------------
repo="$(repo_with_agents ac5)"
if install_with_block "$repo" --pack none; then
  split_block "$repo/AGENTS.md" "$work/ac5"
  grep -q -F -- ".claude/skills/spec/SKILL.md" "$work/ac5.block" || problem "the block does not name .claude/skills/spec/SKILL.md"
  for word in quality-loop mockup; do
    if grep -q -i -F -- "$word" "$work/ac5.block"; then problem "the block mentions $word, a skill of the web pack"; fi
  done
fi
finish "AC-5: with --pack none the block has no row for a web pack skill (no quality-loop, no mockup)"

# AC-6 ------------------------------------------------------------------
repo="$(new_repo ac6)"
run "$install" "$repo"
expect_exit_zero "install"
[ ! -e "$repo/AGENTS.md" ] && [ ! -L "$repo/AGENTS.md" ] || problem "an AGENTS.md was created"
expect_says "$re_skip" "the pointer was skipped because there is no AGENTS.md"
[ -f "$repo/$spec_skill_rel" ] || problem "the install did not create $spec_skill_rel"
finish "AC-6: a repo without AGENTS.md is not given one, the install exits 0 and one output line says the pointer was skipped because there is no AGENTS.md"

# AC-7 ------------------------------------------------------------------
# The spec adds that the other uninstall acceptance tests pass unchanged: run
# tests/acceptance/installer-uninstall.sh for that; it is not run from here.
repo="$(repo_with_agents ac7)"
if install_with_block "$repo"; then
  run "$install" --uninstall "$repo"
  expect_exit_zero "uninstall"
  expect_same_bytes "$repo.original" "$repo/AGENTS.md" "AGENTS.md after the uninstall"
fi
finish "AC-7: uninstall takes the block out and leaves AGENTS.md byte-identical to the file before the first install"

# AC-8 ------------------------------------------------------------------
repo="$(repo_with_agents ac8)"
if install_with_block "$repo"; then
  if ! python3 "$helper" edit-inside "$repo/AGENTS.md"; then
    problem "setup: the block has no line to edit"
  else
    cp "$repo/AGENTS.md" "$work/ac8-edited"
    run "$install" --uninstall --dry-run "$repo"
    expect_exit_zero "uninstall --dry-run"
    expect_says "$re_kept" "the block would be kept because it was changed (in the dry run)"
    expect_same_bytes "$work/ac8-edited" "$repo/AGENTS.md" "AGENTS.md after the uninstall dry run"
    [ -f "$repo/$spec_skill_rel" ] || problem "the uninstall dry run removed $spec_skill_rel"
    run "$install" --uninstall "$repo"
    expect_exit_zero "uninstall"
    expect_says "$re_kept" "the block was kept because it was changed (in the uninstall)"
    expect_same_bytes "$work/ac8-edited" "$repo/AGENTS.md" "AGENTS.md after the uninstall"
    [ ! -e "$repo/$spec_skill_rel" ] || problem "the rest of the uninstall did not happen: $spec_skill_rel still exists"
    [ ! -e "$repo/$manifest_rel" ] || problem "the rest of the uninstall did not happen: $manifest_rel still exists"
  fi
fi
finish "AC-8: a block the owner edited is named as changed and kept by --uninstall --dry-run and by --uninstall, AGENTS.md is not modified, and the rest of the uninstall happens"

# AC-9 ------------------------------------------------------------------
# ac9 <repo name> <how to damage the file: drop-end|second-begin> <markers expected then> <test name>
ac9() {
  local repo
  repo="$(repo_with_agents "$1")"
  if install_with_block "$repo"; then
    python3 "$helper" "$2" "$repo/AGENTS.md" || problem "setup: could not damage the markers"
    [ "$(marker_count "$repo/AGENTS.md")" = "$3" ] || problem "setup: expected begin and end marker counts $3, found $(marker_count "$repo/AGENTS.md")"
    cp "$repo/AGENTS.md" "$work/$1-damaged"
    rm "$repo/$spec_skill_rel" # so that its return shows the rest of the install happened
    run "$install" "$repo"
    expect_exit_zero "install on an AGENTS.md with damaged markers"
    expect_same_bytes "$work/$1-damaged" "$repo/AGENTS.md" "the damaged AGENTS.md"
    expect_says "$re_marker" "which marker problem was found"
    [ -f "$repo/$spec_skill_rel" ] || problem "the rest of the install did not happen: $spec_skill_rel was not installed"
  fi
  finish "$4"
}
ac9 ac9-no-end drop-end "1 0" "AC-9: with a begin marker and no end marker the installer leaves AGENTS.md as it is, names the marker problem, installs everything else and exits 0"
ac9 ac9-two-begins second-begin "2 1" "AC-9: with two begin markers the installer leaves AGENTS.md as it is, names the marker problem, installs everything else and exits 0"

# AC-10 -----------------------------------------------------------------
# ac10 <repo name> <test name>: AGENTS.md is already in place and saved as <repo>.original
ac10() {
  local repo="$work/$1" wrong
  if install_with_block "$repo"; then
    split_block "$repo/AGENTS.md" "$work/$1"
    wrong="$(python3 "$helper" prefix "$repo.original" "$work/$1.before")"
    [ -z "$wrong" ] || problem "after install, before the begin marker: $wrong"
    run "$install" --uninstall "$repo"
    expect_exit_zero "uninstall"
    expect_same_bytes "$repo.original" "$repo/AGENTS.md" "AGENTS.md after the uninstall"
  fi
  finish "$2"
}
repo="$(new_repo ac10-crlf)"
owner_text | sed 's/$/\r/' > "$repo/AGENTS.md"
cp "$repo/AGENTS.md" "$repo.original"
[ "$(grep -c $'\r$' "$repo/AGENTS.md")" = "$(wc -l < "$repo/AGENTS.md" | tr -d ' ')" ] || problem "setup: the file does not have Windows line endings throughout"
ac10 ac10-crlf "AC-10: in an AGENTS.md with Windows line endings the owner's lines keep their line endings after install, and after uninstall the file is byte-identical to the original"

repo="$(new_repo ac10-no-newline)"
printf '%s' "$(owner_text)" > "$repo/AGENTS.md"
cp "$repo/AGENTS.md" "$repo.original"
[ -z "$(tail -c 1 "$repo/AGENTS.md" | tr -d -c '\n')" ] || problem "setup: the file ends with a newline"
ac10 ac10-no-newline "AC-10: in an AGENTS.md that does not end with a newline the owner's text is kept after install, and after uninstall the file is byte-identical to the original"

# AC-11 -----------------------------------------------------------------
# ac11 <repo> <regex> <what the output should say> <test name>: the repo is already in its situation
ac11() {
  local before
  before="$(snapshot "$1")"
  run "$install" --dry-run "$1"
  expect_exit_zero "install --dry-run"
  expect_says "$2" "$3"
  expect_unchanged "$1" "$before"
  finish "$4"
}
repo="$(repo_with_agents ac11-add)"
ac11 "$repo" "$re_add" "the pointer would be added" \
  "AC-11: --dry-run on a repo with an AGENTS.md without a block says the pointer would be added and changes nothing"

repo="$(new_repo ac11-none)"
ac11 "$repo" "$re_skip" "the pointer would be skipped because there is no AGENTS.md" \
  "AC-11: --dry-run on a repo without AGENTS.md says the pointer would be skipped and changes nothing"

repo="$(repo_with_agents ac11-current)"
install_with_block "$repo" || true
ac11 "$repo" "$re_current" "the pointer is already current" \
  "AC-11: --dry-run on a repo with a current block says the pointer is already current and changes nothing"

repo="$(repo_with_agents ac11-outdated)"
if install_with_block "$repo"; then
  python3 "$helper" edit-inside "$repo/AGENTS.md" || problem "setup: the block has no line to change"
fi
ac11 "$repo" "$re_replace" "the pointer would be replaced" \
  "AC-11: --dry-run on a repo with an outdated block says the pointer would be replaced and changes nothing"

# AC-12 -----------------------------------------------------------------
repo="$(new_repo ac12)"
mkdir -p "$work/ac12-outside"
owner_text > "$work/ac12-outside/AGENTS.md"
cp "$work/ac12-outside/AGENTS.md" "$work/ac12-outside-original"
ln -s "$work/ac12-outside/AGENTS.md" "$repo/AGENTS.md"
run "$install" "$repo"
expect_exit_zero "install"
expect_same_bytes "$work/ac12-outside-original" "$work/ac12-outside/AGENTS.md" "the file outside the repo that AGENTS.md links to"
[ -L "$repo/AGENTS.md" ] || problem "AGENTS.md is no longer a symlink"
expect_says "$re_skip" "the pointer was skipped and why"
finish "AC-12: an AGENTS.md that is a symlink to a file outside the repo is left alone, link and file, and the output says the pointer was skipped"

# AC-13 -----------------------------------------------------------------
echo "  skip  AC-13: live run with a fresh agent (performed by the coordinator and recorded in the PR)"

echo
total=$((passed + failed))
if [ "$fail" = 0 ]; then
  echo "All $total acceptance tests passed."
else
  echo "$failed of $total acceptance tests FAILED."
fi
exit "$fail"
