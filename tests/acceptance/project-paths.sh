#!/usr/bin/env bash
# Acceptance tests for product/specs/project-paths.md (AC-1 .. AC-11; AC-11 is a live check).
# Run from anywhere: ./tests/acceptance/project-paths.sh
#
# Every scenario builds its own fresh Git repo under one mktemp -d folder, which is removed on exit.
# Nothing in this repository is written to. Requirements: bash, python3, git.
#
# The spec fixes the script path .claude/hooks/project-settings.sh, the four setting names and the
# "name: value" output lines. The tests rely on nothing else: the output is read into a name -> value
# map (line order and extra lines do not matter), and the hooks are found through the installed
# .claude/settings.json and run the way Claude Code runs them.
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
work="$(mktemp -d)"
trap 'rm -r "$work"' EXIT
install="$root/install.sh"
settings_rel=".claude/settings.json"
script_rel=".claude/hooks/project-settings.sh"
helper="$work/helper.py"
s_out="$work/script-stdout.txt"
s_err="$work/script-stderr.txt"

fail=0
passed=0
failed=0
skipped=0
problems=""
out=""
code=0
target=""
s_ran=0
s_code=""
hook_verdict=""
hook_count=""
hook_err=""

# ---------------------------------------------------------------- helper (python)

cat > "$helper" <<'PY'
"""Runs the installed settings script and hooks, and reads what they print."""
import json, os, re, subprocess, sys

NAMES = ("acceptance_dir", "specs_dir", "direction_dir", "check_command")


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
    """Commands registered for an event; for PreToolUse only groups whose matcher covers every tool."""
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


def run_hook(command, project, payload, cwd):
    env = dict(os.environ)
    env["CLAUDE_PROJECT_DIR"] = project
    try:
        done = subprocess.run(["bash", "-c", command], input=payload, capture_output=True, text=True,
                              env=env, cwd=cwd, timeout=30)
        return done.returncode, done.stdout, done.stderr
    except subprocess.TimeoutExpired:
        return 124, "", "timed out after 30 seconds"


def cmd_verdict(repo, tool, file_path):
    """Line 1: blocked, allowed or error. Line 2: number of hooks run. Rest: their stderr."""
    try:
        registered = commands(load(repo), "PreToolUse", [tool])
    except (OSError, ValueError) as err:
        print("error\n0\ncannot read %s/.claude/settings.json: %s" % (repo, err))
        return
    tool_input = {"file_path": file_path}
    if tool == "Edit":
        tool_input.update(old_string="before", new_string="after")
    else:
        tool_input.update(content="written by a test\n")
    payload = json.dumps({"hook_event_name": "PreToolUse", "tool_name": tool, "tool_input": tool_input, "cwd": repo})
    verdict, messages = "allowed", []
    for command in registered:
        status, _, stderr = run_hook(command, repo, payload, repo)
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


def cmd_session(repo):
    """Prints what the registered SessionStart hooks print. Exit 3 when none is registered."""
    registered = commands(load(repo), "SessionStart")
    if not registered:
        sys.exit(3)
    payload = json.dumps({"hook_event_name": "SessionStart", "source": "startup", "cwd": repo})
    for command in registered:
        _, stdout, _ = run_hook(command, repo, payload, repo)
        sys.stdout.write(stdout)


def cmd_runscript(repo, script, out_path, err_path):
    """Runs the settings script in <repo>; stdout and stderr go to the two files; prints the exit code."""
    env = dict(os.environ)
    env["CLAUDE_PROJECT_DIR"] = repo
    try:
        done = subprocess.run([script], stdin=subprocess.DEVNULL, capture_output=True, env=env, cwd=repo, timeout=30)
        status, stdout, stderr = done.returncode, done.stdout, done.stderr
    except subprocess.TimeoutExpired:
        status, stdout, stderr = 124, b"", b"timed out after 30 seconds"
    except OSError as err:
        status, stdout, stderr = 126, b"", ("could not be run: %s" % err).encode()
    with open(out_path, "wb") as fh:
        fh.write(stdout)
    with open(err_path, "wb") as fh:
        fh.write(stderr)
    print(status)


def values(path):
    """name -> list of values, from every "name: value" line for one of the four settings."""
    found = {}
    with open(path, encoding="utf-8", errors="replace", newline="") as fh:
        text = fh.read()
    for line in text.split("\n"):
        name, colon, value = line.partition(":")
        name = name.strip(" \t")
        if colon and name in NAMES:
            found.setdefault(name, []).append(value.strip(" \t"))
    return found


def cmd_expect(path, name, wanted):
    """Prints one line when the output does not give <name> exactly the value <wanted>."""
    got = values(path).get(name)
    shown = "an empty value" if wanted == "" else '"%s"' % wanted
    if not got:
        print('the output has no "%s:" line (expected %s with %s)' % (name, name, shown))
    elif any(value != wanted for value in got):
        print("the output gives %s the value %s, expected %s"
              % (name, ", ".join(json.dumps(value) for value in got), shown))


def cmd_refuse(path, name, bad):
    """Prints one line when the output presents <bad> as the value of <name>."""
    if bad in values(path).get(name, []):
        print('stdout still prints "%s: %s" as if it were a valid value' % (name, bad))


def read(path):
    with open(path, encoding="utf-8") as fh:
        return fh.read()


def cmd_mentions(path, shown, *words):
    """Prints one line per word the installed file does not contain."""
    if not os.path.isfile(path):
        print("%s is not installed" % shown)
        return
    text = read(path)
    for word in words:
        if word not in text:
            print("%s does not mention %s" % (shown, word))


def cmd_fixedpaths(path, shown):
    """Prints one line per line that names a fixed folder without calling it the default or naming the setting."""
    if not os.path.isfile(path):
        print("%s is not installed" % shown)
        return
    for number, line in enumerate(read(path).splitlines(), 1):
        for folder, setting in (("product/specs", "specs_dir"), ("product/direction", "direction_dir")):
            if folder in line and "default" not in line.lower() and setting not in line:
                print('%s line %d names %s without saying it is the default or naming %s: %s'
                      % (shown, number, folder, setting, line.strip()[:110]))


if __name__ == "__main__":
    {"verdict": cmd_verdict, "session": cmd_session, "runscript": cmd_runscript, "expect": cmd_expect,
     "refuse": cmd_refuse, "mentions": cmd_mentions, "fixedpaths": cmd_fixedpaths}[sys.argv[1]](*sys.argv[2:])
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
  out="$("$@" 2>&1)"
  code=$?
}

first_line() { printf '%s\n' "$out" | head -n 1; }

one_line() { # one_line <text>: the text on one line, cut to a readable length
  printf '%s' "$1" | tr '\r\n' '  ' | cut -c 1-200
}

# new_target <name> [installer args...]: sets $target to a fresh Git repo that looks like a small
# web project, with solo-dev-factory installed into it (web pack unless the args say otherwise).
new_target() {
  target="$work/$1"; shift
  mkdir -p "$target/src" "$target/tests/acceptance"
  git -C "$target" init -q
  printf 'export const app = 1;\n' > "$target/src/app.tsx"
  run "$install" "$target" "$@"
  [ "$code" = 0 ] || problem "setup: install exited $code: $(first_line)"
  [ -f "$target/$settings_rel" ] || problem "setup: after install, $settings_rel does not exist"
}

table='| Slug | Stage | Status | Risk | Branch / PR | Updated | Next action |
|---|---|---|---|---|---|---|
| otp-login | build | in progress | medium | feature/otp-login | 2026-12-31 | /build: write the code |'

# state <repo> [settings line...]: write product/STATE.md with the given lines above the table
state() {
  local repo="$1"; shift
  mkdir -p "$repo/product"
  {
    printf '# Product state\n\n'
    [ $# = 0 ] || printf '%s\n' "$@"
    [ $# = 0 ] || printf '\n'
    printf '%s\n' "$table"
  } > "$repo/product/STATE.md"
}

test_lock_on() { # test_lock_on <repo>: put the acceptance test lock in place, as /build does
  mkdir -p "$1/product"
  printf 'otp-login\nabc1234\n' > "$1/product/TEST-LOCK"
}

# settings_run <repo>: run the installed project-settings.sh with CLAUDE_PROJECT_DIR and the working
# folder set to <repo>. Sets $s_ran (1 when the script exists and was run) and $s_code; stdout and
# stderr are kept in $s_out and $s_err. A script that is not installed is one problem, and the
# expect_* helpers below then stay silent, so a missing feature reads as one line and not as ten.
settings_run() {
  s_ran=0
  s_code=""
  : > "$s_out"
  : > "$s_err"
  if [ ! -f "$1/$script_rel" ]; then
    problem "$script_rel is not installed, so the project settings cannot be read"
    return
  fi
  if [ ! -x "$1/$script_rel" ]; then
    problem "$script_rel is installed but not executable"
    return
  fi
  s_code="$(python3 "$helper" runscript "$1" "$1/$script_rel" "$s_out" "$s_err" 2>&1)"
  s_ran=1
}

s_message() { cat "$s_out" "$s_err"; } # everything the script said, stdout then stderr

expect_ok() { # the script must have exited 0
  [ "$s_ran" = 1 ] || return 0
  [ "$s_code" = 0 ] || problem "expected exit 0, got $s_code: $(one_line "$(s_message)")"
}

expect_value() { # expect_value <name> <value>: stdout must hold the line "name: value"
  [ "$s_ran" = 1 ] || return 0
  add_problems "$(python3 "$helper" expect "$s_out" "$1" "$2" 2>&1)"
}

# expect_refused <label> <name> <bad value> <pattern> <what the message should say>
# The script must exit non-zero, name the setting, match <pattern> (grep -E, case-insensitive)
# somewhere in stdout or stderr, and not print the bad value as the value of the setting.
expect_refused() {
  [ "$s_ran" = 1 ] || return 0
  local said
  said="$(s_message)"
  [ "$s_code" != 0 ] || problem "$1: expected a non-zero exit, got 0: $(one_line "$said")"
  printf '%s\n' "$said" | grep -q -F -- "$2" || problem "$1: the message does not name $2: $(one_line "${said:-(no output)}")"
  printf '%s\n' "$said" | grep -q -i -E -- "$4" || problem "$1: the message does not say $5: $(one_line "${said:-(no output)}")"
  add_problems "$(python3 "$helper" refuse "$s_out" "$2" "$3" 2>&1 | sed "s|^|$1: |")"
}

# hook_call <repo> <tool> <file path>: run every PreToolUse hook that <repo>'s installed settings.json
# registers for <tool>, with CLAUDE_PROJECT_DIR and the working folder set to <repo>.
# Sets $hook_verdict (blocked, allowed or error), $hook_count and $hook_err (the hooks' stderr).
hook_call() {
  local result
  result="$(python3 "$helper" verdict "$1" "$2" "$3" 2>&1)"
  hook_verdict="$(printf '%s\n' "$result" | sed -n '1p')"
  hook_count="$(printf '%s\n' "$result" | sed -n '2p')"
  hook_err="$(printf '%s\n' "$result" | tail -n +3)"
}

expect_blocked() { # expect_blocked <repo> <tool> <file path>
  hook_call "$1" "$2" "$3"
  case "$hook_verdict" in
    blocked) ;;
    allowed) problem "$2 to $3: expected the call to be blocked (a registered hook exits 2), but all $hook_count hooks registered for $2 exited 0" ;;
    *) problem "$2 to $3: expected the call to be blocked, but running the registered hooks failed: $(one_line "$hook_err")" ;;
  esac
}

expect_allowed() { # expect_allowed <repo> <tool> <file path>
  hook_call "$1" "$2" "$3"
  case "$hook_verdict" in
    allowed) ;;
    blocked) problem "$2 to $3: expected the call to be allowed (every registered hook exits 0), but it was blocked: $(one_line "$hook_err")" ;;
    *) problem "$2 to $3: expected the call to be allowed, but running the registered hooks failed: $(one_line "$hook_err")" ;;
  esac
}

session_start() { # session_start <repo>: sets $out to what the registered SessionStart hooks print
  out="$(python3 "$helper" session "$1" 2>/dev/null)"; code=$?
  [ "$code" != 3 ] || problem "settings.json registers no SessionStart hook"
}

# ---------------------------------------------------------------- scenarios

echo "project paths"

# AC-1 ------------------------------------------------------------------
new_target ac1
state "$target"
settings_run "$target"
expect_ok
expect_value acceptance_dir "tests/acceptance"
expect_value specs_dir "product/specs"
expect_value direction_dir "product/direction"
expect_value check_command ""
finish "AC-1: with no settings lines in product/STATE.md, project-settings.sh exits 0 and prints the three default folders and an empty check_command"

# AC-2 ------------------------------------------------------------------
new_target ac2
state "$target" "specs_dir: docs/plans" "direction_dir: docs/design" "check_command: scripts/check-all.sh --js-only"
settings_run "$target"
expect_ok
expect_value specs_dir "docs/plans"
expect_value direction_dir "docs/design"
expect_value check_command "scripts/check-all.sh --js-only"
expect_value acceptance_dir "tests/acceptance"
finish "AC-2: specs_dir, direction_dir and check_command set in STATE.md come out as written, the command with its argument, next to the default acceptance_dir"

# AC-3 ------------------------------------------------------------------
new_target ac3
[ ! -e "$target/product/STATE.md" ] || problem "setup: the install itself created product/STATE.md"
settings_run "$target"
expect_ok
expect_value acceptance_dir "tests/acceptance"
expect_value specs_dir "product/specs"
expect_value direction_dir "product/direction"
expect_value check_command ""
finish "AC-3: with no product/STATE.md at all, project-settings.sh exits 0 and prints the four defaults"

# AC-4 ------------------------------------------------------------------
new_target ac4-parent
state "$target" "specs_dir: ../elsewhere"
settings_run "$target"
expect_refused "specs_dir: ../elsewhere" specs_dir "../elsewhere" 'inside|within|outside' "that the folder must be inside the repo"
finish "AC-4: specs_dir: ../elsewhere is refused with a non-zero exit and a message that names specs_dir and says the folder must be inside the repo"

new_target ac4-absolute
state "$target" "specs_dir: /etc"
settings_run "$target"
expect_refused "specs_dir: /etc" specs_dir "/etc" 'inside|within|outside' "that the folder must be inside the repo"
finish "AC-4: specs_dir: /etc is refused with a non-zero exit and a message that names specs_dir and says the folder must be inside the repo"

# AC-5 ------------------------------------------------------------------
new_target ac5
state "$target" "specs_dir: tests/acceptance"
settings_run "$target"
expect_refused "specs_dir: tests/acceptance" specs_dir "tests/acceptance" 'acceptance' "that specs and acceptance tests cannot share a folder"
finish "AC-5: specs_dir equal to the default acceptance_dir is refused with a non-zero exit and a message about specs_dir and the acceptance tests"

# AC-6 ------------------------------------------------------------------
new_target ac6-spaces
state "$target" "specs_dir:    docs/plans/   " "direction_dir:	docs/design/" "check_command:   scripts/check-all.sh --js-only  "
settings_run "$target"
expect_ok
expect_value specs_dir "docs/plans"
expect_value direction_dir "docs/design"
expect_value check_command "scripts/check-all.sh --js-only"
expect_value acceptance_dir "tests/acceptance"
finish "AC-6: values with extra spaces and a trailing slash come out trimmed and without the slash"

new_target ac6-crlf
mkdir -p "$target/product"
{
  printf '# Product state\r\n\r\n'
  printf 'specs_dir: docs/plans/\r\n'
  printf 'direction_dir: docs/design\r\n'
  printf 'check_command: scripts/check-all.sh --js-only\r\n\r\n'
  printf '%s\n' "$table" | sed 's/$/\r/'
} > "$target/product/STATE.md"
settings_run "$target"
expect_ok
expect_value specs_dir "docs/plans"
expect_value direction_dir "docs/design"
expect_value check_command "scripts/check-all.sh --js-only"
expect_value acceptance_dir "tests/acceptance"
finish "AC-6: a STATE.md with Windows line endings gives the same clean values, with no carriage return in them"

new_target ac6-table
mkdir -p "$target/product"
{
  printf '# Product state\n\n'
  printf 'check_command: scripts/check-all.sh\n\n'
  printf '%s\n' "$table"
  printf '| specs_dir: wrong/place | spec | draft | low | none | 2026-12-31 | None |\n'
  printf 'direction_dir: wrong/place | spec | draft | low | none | 2026-12-31 | None |\n'
} > "$target/product/STATE.md"
settings_run "$target"
expect_ok
expect_value specs_dir "product/specs"
expect_value direction_dir "product/direction"
expect_value check_command "scripts/check-all.sh"
finish "AC-6: settings-like text in rows of the table is ignored: specs_dir and direction_dir keep their defaults"

# AC-7 ------------------------------------------------------------------
new_target ac7-set
state "$target" "specs_dir: docs/plans"
test_lock_on "$target"
session_start "$target"
printf '%s\n' "$out" | grep -F -- 'specs_dir' | grep -q -F -- 'docs/plans' || problem "the session-start output has no line with specs_dir and docs/plans: $(one_line "${out:-(empty)}")"
finish "AC-7: with specs_dir: docs/plans and a leftover product/TEST-LOCK, the session-start hook shows specs_dir: docs/plans"

new_target ac7-none
state "$target"
test_lock_on "$target"
session_start "$target"
for word in specs_dir direction_dir check_command; do
  if printf '%s\n' "$out" | grep -q -F -- "$word"; then
    problem "with no settings lines, the session-start output still mentions $word: $(one_line "$(printf '%s\n' "$out" | grep -m 1 -F -- "$word")")"
  fi
done
finish "AC-7: with no settings lines in STATE.md, the session-start hook shows no settings block"

# The settings summary is its own part of the output, not a side effect of echoing the top of the
# state file: a settings line above the table is shown wherever it sits in the file.
new_target ac7-deep
mkdir -p "$target/product"
{
  printf '# Product state\n\n'
  for n in $(seq 1 45); do printf -- '- note %s about how this project works\n' "$n"; done
  printf '\nspecs_dir: docs/plans\n\n'
  printf '%s\n' "$table"
} > "$target/product/STATE.md"
test_lock_on "$target"
session_start "$target"
printf '%s\n' "$out" | grep -F -- 'specs_dir' | grep -q -F -- 'docs/plans' || problem "the session-start output has no line with specs_dir and docs/plans when the setting sits on line 49 of STATE.md, above the table"
finish "AC-7: the session-start hook shows specs_dir: docs/plans also when the settings line sits far down the file, still above the table"

# AC-8 ------------------------------------------------------------------
new_target ac8
mkdir -p "$target/test/e2e"
state "$target" "acceptance_dir: test/e2e"
test_lock_on "$target"
expect_blocked "$target" Write "test/e2e/a.spec.ts"
expect_allowed "$target" Write "tests/acceptance/a.spec.ts"
settings_run "$target"
expect_ok
expect_value acceptance_dir "test/e2e"
finish "AC-8: with acceptance_dir: test/e2e and product/TEST-LOCK, a Write to test/e2e/ is blocked, one to tests/acceptance/ is allowed, and project-settings.sh prints the same acceptance_dir"

# AC-9 ------------------------------------------------------------------
new_target ac9
skills="$target/.claude/skills"
for skill in spec build mockup; do
  add_problems "$(python3 "$helper" mentions "$skills/$skill/SKILL.md" "the /$skill skill" "project-settings.sh" 2>&1)"
done
finish "AC-9: the installed /spec, /build and /mockup skills say to take the folders from project-settings.sh"

add_problems "$(python3 "$helper" mentions "$skills/spec/SKILL.md" "the /spec skill" specs_dir 2>&1)"
add_problems "$(python3 "$helper" mentions "$skills/mockup/SKILL.md" "the /mockup skill" direction_dir 2>&1)"
add_problems "$(python3 "$helper" mentions "$skills/build/SKILL.md" "the /build skill" specs_dir direction_dir check_command 2>&1)"
add_problems "$(python3 "$helper" mentions "$skills/quality-loop/SKILL.md" "the /quality-loop skill" check_command 2>&1)"
finish "AC-9: /spec names specs_dir, /mockup names direction_dir, /build names specs_dir, direction_dir and check_command, /quality-loop names check_command"

for doc in spec/SKILL.md build/SKILL.md next-step/SKILL.md next-step/pipeline.md mockup/SKILL.md quality-loop/SKILL.md; do
  add_problems "$(python3 "$helper" fixedpaths "$skills/$doc" "skills/$doc" 2>&1)"
done
finish "AC-9: no installed skill names product/specs or product/direction as the place to use, except as the stated default or next to its setting"

# AC-10 -----------------------------------------------------------------
new_target ac10 --pack none
if [ ! -f "$target/$script_rel" ]; then
  problem "after an install with --pack none, $script_rel does not exist"
elif [ ! -x "$target/$script_rel" ]; then
  problem "after an install with --pack none, $script_rel is not executable"
fi
run "$install" --uninstall "$target"
[ "$code" = 0 ] || problem "uninstall: expected exit 0, got $code: $(first_line)"
[ ! -e "$target/$script_rel" ] || problem "after the uninstall, $script_rel still exists"
finish "AC-10: an install with --pack none ships project-settings.sh, executable, and --uninstall removes it"

# AC-11 -----------------------------------------------------------------
skip "AC-11: live run on a real project (performed by the coordinator and recorded in the PR)"

echo
total=$((passed + failed))
if [ "$fail" = 0 ]; then
  echo "All $total acceptance tests passed ($skipped skipped)."
else
  echo "$failed of $total acceptance tests FAILED ($skipped skipped)."
fi
exit "$fail"
