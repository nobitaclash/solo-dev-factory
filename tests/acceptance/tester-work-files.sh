#!/usr/bin/env bash
# Acceptance tests for product/specs/tester-work-files.md (AC-1 .. AC-13; AC-13 is a live check).
# Run from anywhere: ./tests/acceptance/tester-work-files.sh
#
# Every scenario builds its own fresh Git repo under one mktemp -d folder, which is removed on exit,
# installs the kit into it and drives the INSTALLED .claude/hooks/tester-lock.sh there.
# Nothing in this repository is written to. Requirements: bash, python3, git.
#
# Whether a write is blocked is judged the way Claude Code does it: every PreToolUse hook that the
# installed .claude/settings.json registers for the tool is run; the call is blocked when any of them
# exits 2 and allowed when all of them exit 0.
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
work="$(mktemp -d)"
trap 'rm -r "$work"' EXIT
install="$root/install.sh"
settings_rel=".claude/settings.json"
script_rel=".claude/hooks/tester-lock.sh"
qr_rel="reports/quality-review"
marker_rel="$qr_rel/TESTING-LOCK"
ignore_rel="$qr_rel/.gitignore"
helper="$work/helper.py"

fail=0
passed=0
failed=0
skipped=0
problems=""
out=""
code=0
target=""
hook_verdict=""
hook_count=""
hook_err=""

# ---------------------------------------------------------------- helper (python)

cat > "$helper" <<'PY'
"""Runs the hooks registered in an installed settings.json; snapshots folders; checks documents."""
import hashlib, json, os, re, subprocess, sys

WORK = r"(?<![A-Za-z0-9])work/"


def load(repo):
    with open(os.path.join(repo, ".claude", "settings.json"), encoding="utf-8") as fh:
        data = json.load(fh)
    if not isinstance(data, dict):
        raise ValueError("settings.json is not a JSON object")
    return data


def covers(matcher, tool):
    if matcher in (None, "", "*"):
        return True
    try:
        return re.fullmatch(matcher, tool) is not None
    except re.error:
        return tool in matcher.split("|")


def commands(settings, event, tools=()):
    found = []
    for group in (settings.get("hooks") or {}).get(event) or []:
        if not isinstance(group, dict):
            continue
        if not all(covers(group.get("matcher"), tool) for tool in tools):
            continue
        for hook in group.get("hooks") or []:
            if isinstance(hook, dict) and hook.get("type", "command") == "command" and hook.get("command"):
                found.append(hook["command"])
    return found


def cmd_verdict(repo, tool, file_path):
    """Line 1: blocked, allowed or error. Line 2: number of hooks run. Rest: their stderr."""
    try:
        registered = commands(load(repo), "PreToolUse", [tool])
    except (OSError, ValueError) as err:
        print("error\n0\ncannot read %s/.claude/settings.json: %s" % (repo, err))
        return
    payload = json.dumps({"hook_event_name": "PreToolUse", "tool_name": tool,
                          "tool_input": {"file_path": file_path, "content": "written by a test\n"}, "cwd": repo})
    env = dict(os.environ)
    env["CLAUDE_PROJECT_DIR"] = repo
    verdict, messages = "allowed", []
    for command in registered:
        try:
            done = subprocess.run(["bash", "-c", command], input=payload, capture_output=True, text=True,
                                  env=env, cwd=repo, timeout=30)
            status, stderr = done.returncode, done.stderr
        except subprocess.TimeoutExpired:
            status, stderr = 124, "timed out after 30 seconds"
        if stderr.strip():
            messages.append(stderr.strip())
        if status == 2:
            verdict = "blocked"
        elif status != 0:
            messages.append("hook %s exited %d (neither 0 nor 2)" % (command, status))
            if verdict != "blocked":
                verdict = "error"
    print(verdict)
    print(len(registered))
    print("\n".join(messages))


def cmd_match(pattern, text):
    """Exit 0 when the pattern is found in the text (case-insensitive)."""
    sys.exit(0 if re.search(pattern, text, re.I) else 1)


def cmd_tree(top, *prune):
    """One line per path under top (type, relative path, sha256 of files), skipping the pruned relative paths."""
    if not os.path.isdir(top):
        print("(no folder)")
        return
    lines = []
    for folder, dirs, files in os.walk(top):
        rel_folder = os.path.relpath(folder, top)
        for name in list(dirs):
            rel = os.path.normpath(os.path.join(rel_folder, name))
            if rel in prune:
                dirs.remove(name)
            elif os.path.islink(os.path.join(folder, name)):
                lines.append("l %s -> %s" % (rel, os.readlink(os.path.join(folder, name))))
            else:
                lines.append("d %s" % rel)
        for name in files:
            rel = os.path.normpath(os.path.join(rel_folder, name))
            if rel in prune:
                continue
            path = os.path.join(folder, name)
            if os.path.islink(path):
                lines.append("l %s -> %s" % (rel, os.readlink(path)))
            else:
                with open(path, "rb") as fh:
                    lines.append("f %s %s" % (rel, hashlib.sha256(fh.read()).hexdigest()))
    print("\n".join(sorted(lines)))


def read_lines(path, what):
    if not os.path.isfile(path):
        print("%s is not installed" % what)
        return None
    with open(path, encoding="utf-8") as fh:
        return fh.read().splitlines()


def near(lines, anchor, wanted, reach=6):
    """True when a line matching `wanted` lies within `reach` lines of a line matching `anchor`."""
    for i, line in enumerate(lines):
        if re.search(anchor, line):
            passage = "\n".join(lines[max(0, i - reach):i + reach + 1])
            if re.search(wanted, passage, re.I):
                return True
    return False


def cmd_skill(path):
    lines = read_lines(path, "the quality-loop skill")
    if lines is None:
        return
    text = "\n".join(lines)
    if not re.search(r"tester-lock\.sh\s+on\b", text):
        print("the quality-loop skill does not switch the lock on with `tester-lock.sh on`")
    if not re.search(r"tester-lock\.sh\s+off\b", text):
        print("the quality-loop skill does not switch the lock off with `tester-lock.sh off`")
    elif not near(lines, r"tester-lock\.sh\s+off\b", r"fail|crash|error|interrupt"):
        print("the quality-loop skill, within 6 lines of `tester-lock.sh off`, does not say the lock is also "
              "switched off when a tester fails (no word like fail, crash, error or interrupt)")


def cmd_format(path):
    lines = read_lines(path, "the report format (report-format.md)")
    if lines is None:
        return
    if not re.search(WORK, "\n".join(lines)):
        print("the report format does not name work/")
    elif not near(lines, WORK, r"\blocal"):
        print("the report format, within 6 lines of a mention of work/, does not say screenshots there are "
              "local evidence (the word \"local\" is missing)")


def cmd_agent(path):
    name = os.path.basename(path)
    lines = read_lines(path, "the tester agent %s" % name)
    if lines is None:
        return
    if not re.search(WORK, "\n".join(lines)):
        print("the tester agent %s is not told to put its scripts, data and screenshots under work/ "
              "(\"work/\" is not in it)" % name)


if __name__ == "__main__":
    {"verdict": cmd_verdict, "match": cmd_match, "tree": cmd_tree, "skill": cmd_skill,
     "format": cmd_format, "agent": cmd_agent}[sys.argv[1]](*sys.argv[2:])
PY

# ---------------------------------------------------------------- helpers (bash)

problem() { # problem <text>: record one unmet expectation for the current test
  problems="${problems}          - $1"$'\n'
}

add_problems() { # add_problems <text>: record every non-empty line as an unmet expectation
  local line
  while IFS= read -r line; do
    [ -z "$line" ] || problem "$line"
  done <<< "$1"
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

skip() { # skip <test name and reason>: a scenario no script can perform; counted as neither pass nor fail
  echo "  skip  $1"
  skipped=$((skipped + 1))
}

run() { # run <command...>: sets $out (stdout and stderr together) and $code
  out="$("$@" 2>&1 < /dev/null)"
  code=$?
}

one_line() { # one_line <text>: the text on one line, cut to a readable length
  printf '%s' "$1" | tr '\n' ' ' | cut -c 1-200
}

said() { one_line "${out:-(no output)}"; }

matches() { # matches <regex> <text>: case-insensitive search
  python3 "$helper" match "$1" "$2"
}

tgit() { # tgit <git args...>: git in $target, independent of the machine's own Git configuration
  GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 git -C "$target" \
    -c user.name=tester -c user.email=tester@example.invalid -c commit.gpgsign=false "$@"
}

# new_target <name> [installer args...]: sets $target to a fresh Git repo that looks like a small
# web project without a reports/ folder, with solo-dev-factory installed into it (web pack unless
# the args say otherwise).
new_target() {
  target="$work/$1"; shift
  mkdir -p "$target/src"
  git -C "$target" init -q
  printf 'export const app = 1;\n' > "$target/src/app.tsx"
  run "$install" "$target" "$@"
  [ "$code" = 0 ] || problem "setup: install exited $code: $(said)"
  [ -f "$target/$settings_rel" ] || problem "setup: after install, $settings_rel does not exist"
}

# have_script: every test that drives the script first requires that it is installed and executable.
have_script() {
  if [ ! -f "$target/$script_rel" ]; then
    problem "$script_rel is not installed by the web pack, so the scenario cannot run"
    return 1
  fi
  if [ ! -x "$target/$script_rel" ]; then
    problem "$script_rel is installed but not executable"
    return 1
  fi
}

# lock <args...>: run the installed script in $target, with CLAUDE_PROJECT_DIR and the working
# folder set to $target. Sets $out and $code.
lock() {
  out="$(cd "$target" && CLAUDE_PROJECT_DIR="$target" "$target/$script_rel" "$@" 2>&1 < /dev/null)"
  code=$?
}

lock_must() { # lock_must <args...>: a setup step that has to exit 0 for the scenario to mean anything
  lock "$@"
  [ "$code" = 0 ] && return 0
  problem "tester-lock.sh $*: expected exit 0, got $code: $(said)"
  return 1
}

# hook_call <tool> <file path>: run every PreToolUse hook that $target's installed settings.json
# registers for <tool>. Sets $hook_verdict (blocked, allowed or error), $hook_count and $hook_err.
hook_call() {
  local result
  result="$(python3 "$helper" verdict "$target" "$1" "$2" 2>&1)"
  hook_verdict="$(printf '%s\n' "$result" | sed -n '1p')"
  hook_count="$(printf '%s\n' "$result" | sed -n '2p')"
  hook_err="$(printf '%s\n' "$result" | tail -n +3)"
}

expect_blocked() { # expect_blocked <tool> <file path> [label]
  hook_call "$1" "$2"
  case "$hook_verdict" in
    blocked) ;;
    allowed) problem "${3:-$1 to $2}: expected the call to be blocked (a registered hook exits 2), but all $hook_count hooks registered for $1 exited 0" ;;
    *) problem "${3:-$1 to $2}: expected the call to be blocked, but running the registered hooks failed: $(one_line "$hook_err")" ;;
  esac
}

expect_allowed() { # expect_allowed <tool> <file path> [label]
  hook_call "$1" "$2"
  case "$hook_verdict" in
    allowed) ;;
    blocked) problem "${3:-$1 to $2}: expected the call to be allowed (every registered hook exits 0), but it was blocked: $(one_line "$hook_err")" ;;
    *) problem "${3:-$1 to $2}: expected the call to be allowed, but running the registered hooks failed: $(one_line "$hook_err")" ;;
  esac
}

kit_lines() { # kit_lines <ignore file>: its lines that are rules (not blank, not comments)
  grep -v -e '^[[:space:]]*$' -e '^[[:space:]]*#' "$1" || true
}

count_line() { # count_line <line> <file>: how many lines of the file are exactly that line
  grep -c -x -F -- "$1" "$2" || true
}

# ---------------------------------------------------------------- scenarios

echo "tester work files"

# AC-1 ------------------------------------------------------------------
new_target ac1
[ ! -e "$target/reports" ] || problem "setup: the install itself created reports/"
if have_script; then
  lock on 3
  [ "$code" = 0 ] || problem "tester-lock.sh on 3: expected exit 0, got $code: $(said)"
  [ -d "$target/$qr_rel/round-03/work" ] || problem "$qr_rel/round-03/work/ does not exist"
  if [ -f "$target/$marker_rel" ]; then
    matches '\b0?3\b' "$(cat "$target/$marker_rel")" || problem "$marker_rel does not name round 3; it holds: $(one_line "$(cat "$target/$marker_rel")")"
  else
    problem "$marker_rel does not exist"
  fi
  [ -f "$target/$ignore_rel" ] || problem "$ignore_rel does not exist"
fi
finish "AC-1: 'on 3' in a repo without reports/ exits 0, creates round-03/work/, a TESTING-LOCK that names round 3, and the ignore file"

# AC-2 ------------------------------------------------------------------
new_target ac2
tgit add -A > /dev/null 2>&1
run tgit commit -q -m "project with the kit installed"
[ "$code" = 0 ] || problem "setup: committing the installed project failed: $(said)"
if have_script && lock_must on 3; then
  mkdir -p "$target/$qr_rel/round-03/work/screenshots"
  printf '# Mobile review\n' > "$target/$qr_rel/round-03/mobile-review.md"
  printf 'console.log(1);\n' > "$target/$qr_rel/round-03/work/drive.mjs"
  printf 'not really a png\n' > "$target/$qr_rel/round-03/work/screenshots/a.png"
  status="$(tgit status --porcelain --untracked-files=all 2>&1)"
  printf '%s\n' "$status" | grep -q -F -- "$qr_rel/round-03/mobile-review.md" || problem "git status does not list the report $qr_rel/round-03/mobile-review.md: $(one_line "${status:-(empty)}")"
  hidden="$(printf '%s\n' "$status" | grep -F -- '/work/' || true)"
  [ -z "$hidden" ] || problem "git status lists working files under work/: $(one_line "$hidden")"
  if printf '%s\n' "$status" | grep -q -F -- 'TESTING-LOCK'; then
    problem "git status lists the marker TESTING-LOCK"
  fi
fi
finish "AC-2: after 'on 3', git status lists the round's report but neither the files under work/ nor TESTING-LOCK"

# AC-3 ------------------------------------------------------------------
new_target ac3
if have_script && lock_must on 3; then
  expect_blocked Write "src/app.tsx"
  expect_allowed Write "$qr_rel/round-03/work/drive.mjs"
fi
finish "AC-3: after 'on 3', a Write to src/app.tsx is blocked and a Write to round-03/work/drive.mjs is allowed"

# AC-4 ------------------------------------------------------------------
new_target ac4
if have_script && lock_must on 3; then
  mkdir -p "$target/$qr_rel/round-03/work/screenshots"
  printf 'console.log(1);\n' > "$target/$qr_rel/round-03/work/drive.mjs"
  printf 'not really a png\n' > "$target/$qr_rel/round-03/work/screenshots/a.png"
  expect_blocked Write "src/app.tsx" "control (the lock must be on before it is switched off): Write to src/app.tsx"
  lock off
  [ "$code" = 0 ] || problem "tester-lock.sh off: expected exit 0, got $code: $(said)"
  [ ! -e "$target/$marker_rel" ] || problem "after 'off', $marker_rel still exists"
  expect_allowed Write "src/app.tsx" "after 'off', Write to src/app.tsx"
  [ -d "$target/$qr_rel/round-03/work" ] || problem "after 'off', $qr_rel/round-03/work/ is gone"
  for kept in drive.mjs screenshots/a.png; do
    [ -f "$target/$qr_rel/round-03/work/$kept" ] || problem "after 'off', the working file round-03/work/$kept is gone"
  done
fi
finish "AC-4: 'off' exits 0, removes the marker, lets a Write to src/app.tsx through and keeps round-03/work/ with its files"

# AC-5 ------------------------------------------------------------------
new_target ac5-fresh
kit=""
if have_script && lock_must on 1; then
  if [ -f "$target/$ignore_rel" ]; then
    kit="$(kit_lines "$target/$ignore_rel")"
    [ -n "$kit" ] || problem "the ignore file created in a fresh repo holds no rule"
  else
    problem "in a fresh repo, 'on 1' did not create $ignore_rel, so the kit's lines are unknown"
  fi
fi
if [ -n "$kit" ]; then
  new_target ac5-owner
  mkdir -p "$target/$qr_rel"
  printf 'notes.txt\n' > "$target/$ignore_rel"
  if have_script && lock_must on 1; then
    check_ignore() { # check_ignore <label>
      local line n
      [ "$(count_line 'notes.txt' "$target/$ignore_rel")" -ge 1 ] || problem "$1, the owner's line notes.txt is no longer a line of $ignore_rel"
      while IFS= read -r line; do
        n="$(count_line "$line" "$target/$ignore_rel")"
        [ "$n" = 1 ] || problem "$1, the kit line '$line' appears $n times in $ignore_rel (expected exactly once)"
      done <<< "$kit"
    }
    check_ignore "after the first run"
    cp "$target/$ignore_rel" "$work/ac5-after-first"
    if lock_must off && lock_must on 1; then
      check_ignore "after the second run"
      cmp -s "$work/ac5-after-first" "$target/$ignore_rel" || problem "the second run changed $ignore_rel: $(one_line "$(cat "$target/$ignore_rel")")"
    fi
  fi
fi
finish "AC-5: with the owner's line notes.txt already in the ignore file, 'on 1' twice keeps it, adds each kit line exactly once and changes nothing the second time"

# AC-6 ------------------------------------------------------------------
for pair in "7:07" "07:07" "12:12"; do
  given="${pair%%:*}"; want="${pair##*:}"
  new_target "ac6-$given"
  if have_script; then
    lock on "$given"
    [ "$code" = 0 ] || problem "tester-lock.sh on $given: expected exit 0, got $code: $(said)"
    [ -d "$target/$qr_rel/round-$want" ] || problem "round given as $given: the folder $qr_rel/round-$want does not exist"
    others="$(cd "$target/$qr_rel" 2>/dev/null && ls -d round-* 2>/dev/null | grep -v -x -F -- "round-$want" || true)"
    [ -z "$others" ] || problem "round given as $given: other round folders were created: $(one_line "$others")"
  fi
  finish "AC-6: round given as $given creates the folder round-$want"
done

# AC-7 ------------------------------------------------------------------
n=0
for value in "" "0" "abc" "../x"; do
  n=$((n + 1))
  new_target "ac7-$n"
  shown="${value:-(no round)}"
  if have_script; then
    before="$(python3 "$helper" tree "$target" .git "$qr_rel" reports)"
    if [ -z "$value" ]; then lock on; else lock on "$value"; fi
    [ "$code" != 0 ] || problem "tester-lock.sh on $shown: expected a non-zero exit, got 0: $(said)"
    matches 'usage' "$out" || problem "tester-lock.sh on $shown: the output is not a usage message (\"usage\" is not in it): $(said)"
    [ ! -e "$target/$marker_rel" ] || problem "tester-lock.sh on $shown: the marker $marker_rel was created"
    after="$(python3 "$helper" tree "$target" .git "$qr_rel" reports)"
    if [ "$before" != "$after" ]; then
      new="$(printf '%s\n' "$after" | grep -v -x -F -- "$before" || true)"
      problem "tester-lock.sh on $shown: something changed outside $qr_rel/: $(one_line "$new")"
    fi
    stray="$(cd "$target/reports" 2>/dev/null && ls -A | grep -v -x -F -- 'quality-review' || true)"
    [ -z "$stray" ] || problem "tester-lock.sh on $shown: created under reports/ but outside $qr_rel/: $(one_line "$stray")"
  fi
  finish "AC-7: 'on' with the round $shown exits non-zero with a usage message, creates no marker and nothing outside reports/quality-review/"
done

# AC-8 ------------------------------------------------------------------
new_target ac8
if have_script && lock_must on 2; then
  if [ -f "$target/$marker_rel" ]; then
    cp "$target/$marker_rel" "$work/ac8-marker"
    lock on 3
    [ "$code" != 0 ] || problem "tester-lock.sh on 3 with the lock on for round 2: expected a non-zero exit, got 0: $(said)"
    matches '\b0?2\b' "$out" || problem "the message does not say the lock is on for round 2: $(said)"
    matches '\boff\b|lift|remov|delet' "$out" || problem "the message does not say how to lift the lock (no word like off, lift, remove or delete): $(said)"
    if [ -f "$target/$marker_rel" ]; then
      cmp -s "$work/ac8-marker" "$target/$marker_rel" || problem "the marker changed; it now holds: $(one_line "$(cat "$target/$marker_rel")")"
    else
      problem "the marker $marker_rel is gone"
    fi
  else
    problem "setup: 'on 2' did not create $marker_rel"
  fi
fi
finish "AC-8: 'on 3' while the lock is on for round 2 exits non-zero, says the lock is on for round 2 and how to lift it, and leaves the marker as it was"

# AC-9 ------------------------------------------------------------------
new_target ac9
if have_script; then
  lock off
  [ "$code" = 0 ] || problem "tester-lock.sh off with the lock off: expected exit 0, got $code: $(said)"
  matches 'not' "$out" || problem "the output does not say the lock was not on: $(said)"
  [ ! -e "$target/$marker_rel" ] || problem "the marker $marker_rel exists after 'off'"
fi
finish "AC-9: 'off' while the lock is off exits 0 and says the lock was not on"

# AC-10 -----------------------------------------------------------------
new_target ac10
if have_script && lock_must on 3; then
  lock status
  [ "$code" = 0 ] || problem "status with the lock on: expected exit 0, got $code: $(said)"
  matches '\bon\b' "$out" || problem "status with the lock on does not say on: $(said)"
  matches '\b0?3\b' "$out" || problem "status with the lock on does not name round 3: $(said)"
  if lock_must off; then
    lock status
    [ "$code" = 0 ] || problem "status with the lock off: expected exit 0, got $code: $(said)"
    matches '\boff\b' "$out" || problem "status with the lock off does not say off: $(said)"
  fi
fi
finish "AC-10: 'status' says on and names round 3 while the lock is on, and says off after 'off'"

# AC-11 -----------------------------------------------------------------
new_target ac11-core --pack none
[ ! -e "$target/$script_rel" ] || problem "with --pack none, $script_rel is installed"
new_target ac11-web
if have_script && lock_must on 1 && lock_must off; then
  mkdir -p "$target/$qr_rel/round-01/work"
  printf '# Desktop review\n' > "$target/$qr_rel/round-01/desktop-review.md"
  printf 'console.log(1);\n' > "$target/$qr_rel/round-01/work/drive.mjs"
  [ -f "$target/$ignore_rel" ] || problem "setup: the run did not create $ignore_rel"
  before="$(python3 "$helper" tree "$target/reports")"
  run "$install" --uninstall "$target"
  [ "$code" = 0 ] || problem "uninstall: expected exit 0, got $code: $(said)"
  [ ! -e "$target/$script_rel" ] || problem "after uninstall, $script_rel is still there"
  after="$(python3 "$helper" tree "$target/reports")"
  if [ "$before" != "$after" ]; then
    lost="$(printf '%s\n' "$before" | grep -v -x -F -- "$after" || true)"
    problem "uninstall changed the reports/ folder made by a run; lost or altered: $(one_line "${lost:-(nothing lost, entries added)}")"
  fi
fi
finish "AC-11: the script is absent with --pack none, installed and executable with the web pack, removed by uninstall, and uninstall leaves reports/ alone"

# AC-12 -----------------------------------------------------------------
new_target ac12
add_problems "$(python3 "$helper" skill "$target/.claude/skills/quality-loop/SKILL.md" 2>&1)"
finish "AC-12: the installed quality-loop skill switches the lock with 'tester-lock.sh on' and 'tester-lock.sh off', also when a tester fails"

add_problems "$(python3 "$helper" format "$target/.claude/skills/quality-loop/report-format.md" 2>&1)"
finish "AC-12: the installed report format names work/ and says screenshots there are local evidence"

for agent in desktop-reviewer mobile-reviewer functional-qa; do
  add_problems "$(python3 "$helper" agent "$target/.claude/agents/$agent.md" 2>&1)"
done
finish "AC-12: each installed tester agent (desktop-reviewer, mobile-reviewer, functional-qa) is told to put its working files under work/"

# AC-13 -----------------------------------------------------------------
skip "AC-13: live run on a real project (performed by the coordinator and recorded in the PR)"

echo
total=$((passed + failed))
if [ "$fail" = 0 ]; then
  echo "All $total acceptance tests passed ($skipped skipped)."
else
  echo "$failed of $total acceptance tests FAILED ($skipped skipped)."
fi
exit "$fail"
