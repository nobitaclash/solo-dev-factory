#!/usr/bin/env bash
# Acceptance tests for product/specs/tester-write-lock.md (AC-1 .. AC-12; AC-8 is a live-session check).
# Run from anywhere: ./tests/acceptance/tester-write-lock.sh
#
# Every scenario builds its own fresh Git repo under one mktemp -d folder, which is removed on exit.
# Nothing in this repository is written to. Requirements: bash, python3, git.
#
# The spec fixes what a user sees, not the name of the hook script. So these tests never name it:
# they read the installed .claude/settings.json of a throwaway repo and run every PreToolUse hook
# registered there for the tool being called, the way Claude Code does. A tool call is blocked when
# any of those hooks exits 2 and allowed when all of them exit 0.
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
work="$(mktemp -d)"
trap 'rm -r "$work"' EXIT
install="$root/install.sh"
settings_rel=".claude/settings.json"
marker_rel="reports/quality-review/TESTING-LOCK"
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
"""Reads an installed .claude/settings.json and runs the hooks registered there."""
import json, os, re, shlex, subprocess, sys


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


def cmd_verdict(repo, project, tool, file_path):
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
    payload = json.dumps({"hook_event_name": "PreToolUse", "tool_name": tool, "tool_input": tool_input, "cwd": project})
    verdict, messages = "allowed", []
    for command in registered:
        status, _, stderr = run_hook(command, project, payload, project)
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


def cmd_commands(repo):
    """One line per hook command registered for both Edit and Write."""
    for command in commands(load(repo), "PreToolUse", ["Edit", "Write"]):
        print(json.dumps(command))


def cmd_scripts(repo):
    """Prints one line per problem with the scripts the Edit/Write hook commands point to."""
    top = os.path.realpath(os.path.join(repo, ".claude"))
    registered = commands(load(repo), "PreToolUse", ["Edit", "Write"])
    if not registered:
        print("settings.json registers no hook for Edit/Write")
    for command in registered:
        expanded = command.replace("${CLAUDE_PROJECT_DIR}", repo).replace("$CLAUDE_PROJECT_DIR", repo)
        try:
            tokens = shlex.split(expanded)
        except ValueError:
            tokens = expanded.split()
        scripts = []
        for token in tokens:
            if "/" not in token:
                continue
            path = os.path.realpath(token if os.path.isabs(token) else os.path.join(repo, token))
            if path.startswith(top + os.sep):
                scripts.append(path)
        if not scripts:
            print("the hook command %s does not point to a script under .claude/" % command)
        for path in scripts:
            shown = os.path.relpath(path, os.path.realpath(repo))
            if not os.path.isfile(path):
                print("the hook script %s is registered but not installed" % shown)
            elif not os.access(path, os.X_OK):
                print("the hook script %s is installed but not executable" % shown)


def cmd_session(repo):
    """Prints what the registered SessionStart hooks print. Exit 3 when none is registered."""
    registered = commands(load(repo), "SessionStart")
    if not registered:
        sys.exit(3)
    payload = json.dumps({"hook_event_name": "SessionStart", "source": "startup", "cwd": repo})
    for command in registered:
        _, stdout, _ = run_hook(command, repo, payload, repo)
        sys.stdout.write(stdout)


def cmd_lockmsg():
    """Session-start text on stdin; prints one line per thing AC-10 requires and the text lacks."""
    text = sys.stdin.read()
    if "TESTING-LOCK" not in text:
        print("the output does not name the marker file TESTING-LOCK")
    rest = text.replace("TESTING-LOCK", "")
    if not (re.search(r"lock", rest, re.I)
            and re.search(r"\b(active|in effect|in place|is on|still on|is set)\b", rest, re.I)):
        print("the output does not say that a tester write lock is active")
    near = r"(delet|remov).{0,200}(lock|marker)|(lock|marker).{0,200}(delet|remov)"
    if not re.search(near, text, re.I | re.S):
        print("the output does not say that deleting the marker lifts the lock")


def cmd_frontmatter(path):
    """Prints a line when the agent file is missing, has no frontmatter, or declares hooks: in it."""
    name = os.path.basename(path)
    if not os.path.isfile(path):
        print("the tester agent %s is not installed" % name)
        return
    with open(path, encoding="utf-8") as fh:
        text = fh.read()
    found = re.match(r"---\r?\n(.*?)\r?\n---", text, re.S)
    if not found:
        print("the tester agent %s has no frontmatter" % name)
    elif re.search(r"^hooks\s*:", found.group(1), re.M):
        print("the tester agent %s still declares hooks: in its frontmatter" % name)


def cmd_skill(path):
    """Loose document check of the quality-loop skill: the passage around the marker name."""
    if not os.path.isfile(path):
        print("the quality-loop skill is not installed")
        return
    with open(path, encoding="utf-8") as fh:
        lines = fh.read().splitlines()
    hits = [i for i, line in enumerate(lines) if "TESTING-LOCK" in line]
    if not hits:
        print("the quality-loop skill does not mention TESTING-LOCK")
        return
    keep = sorted({j for i in hits for j in range(max(0, i - 4), min(len(lines), i + 5))})
    passage = "\n".join(lines[j] for j in keep)
    wanted = [
        (r"tester|sub-?agent", "does not mention the testers"),
        (r"\b(creat|writ|touch|add|put|plac)\w*", "does not say the marker is created"),
        (r"\b(remov|delet)\w*", "does not say the marker is removed"),
        (r"fail|crash|error|abort|interrupt", "does not say the marker is also removed when a tester fails"),
    ]
    for pattern, complaint in wanted:
        if not re.search(pattern, passage, re.I):
            print("the quality-loop skill, in the lines around TESTING-LOCK, %s" % complaint)


if __name__ == "__main__":
    {"verdict": cmd_verdict, "commands": cmd_commands, "scripts": cmd_scripts, "session": cmd_session,
     "lockmsg": cmd_lockmsg, "frontmatter": cmd_frontmatter, "skill": cmd_skill}[sys.argv[1]](*sys.argv[2:])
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
  printf '%s' "$1" | tr '\n' ' ' | cut -c 1-200
}

# new_target <name> [installer args...]: sets $target to a fresh Git repo that looks like a small
# web project, with solo-dev-factory installed into it (web pack unless the args say otherwise).
new_target() {
  target="$work/$1"; shift
  mkdir -p "$target/src" "$target/tests/acceptance" "$target/reports/quality-review/round-01" "$target/reports/quality-review-notes"
  git -C "$target" init -q
  printf 'export const app = 1;\n' > "$target/src/app.tsx"
  printf '# Quality run\n\nround: 1\n' > "$target/reports/quality-review/STATUS.md"
  run "$install" "$target" "$@"
  [ "$code" = 0 ] || problem "setup: install exited $code: $(first_line)"
  [ -f "$target/$settings_rel" ] || problem "setup: after install, $settings_rel does not exist"
}

lock_on() { # lock_on <repo>: put the tester marker in place, as /quality-loop does at the start of phase A
  mkdir -p "$1/reports/quality-review"
  printf 'Testers are running (round 01).\n' > "$1/$marker_rel"
}

# hook_call <repo> <tool> <file path>: run every PreToolUse hook that <repo>'s installed settings.json
# registers for <tool>, with CLAUDE_PROJECT_DIR and the working folder set to <repo>.
# Sets $hook_verdict (blocked, allowed or error), $hook_count and $hook_err (the hooks' stderr).
hook_call() {
  local result
  result="$(python3 "$helper" verdict "$1" "$1" "$2" "$3" 2>&1)"
  hook_verdict="$(printf '%s\n' "$result" | sed -n '1p')"
  hook_count="$(printf '%s\n' "$result" | sed -n '2p')"
  hook_err="$(printf '%s\n' "$result" | tail -n +3)"
}

expect_blocked() { # expect_blocked <repo> <tool> <file path> [label]
  hook_call "$1" "$2" "$3"
  case "$hook_verdict" in
    blocked) ;;
    allowed) problem "${4:-$2 to $3}: expected the call to be blocked (a registered hook exits 2), but all $hook_count hooks registered for $2 exited 0" ;;
    *) problem "${4:-$2 to $3}: expected the call to be blocked, but running the registered hooks failed: $(one_line "$hook_err")" ;;
  esac
}

expect_allowed() { # expect_allowed <repo> <tool> <file path> [label]
  hook_call "$1" "$2" "$3"
  case "$hook_verdict" in
    allowed) ;;
    blocked) problem "${4:-$2 to $3}: expected the call to be allowed (every registered hook exits 0), but it was blocked: $(one_line "$hook_err")" ;;
    *) problem "${4:-$2 to $3}: expected the call to be allowed, but running the registered hooks failed: $(one_line "$hook_err")" ;;
  esac
}

expect_message_has() { # expect_message_has <text> <what the message should do>: looks in $hook_err
  printf '%s\n' "$hook_err" | grep -q -i -F -- "$1" || problem "the refusal message does not $2 (\"$1\" is not in it): $(one_line "${hook_err:-(no message)}")"
}

# ---------------------------------------------------------------- scenarios

echo "tester write lock"

# AC-1 ------------------------------------------------------------------
new_target ac1
lock_on "$target"
expect_blocked "$target" Write "src/app.tsx"
if [ "$hook_verdict" = blocked ]; then
  expect_message_has "src/app.tsx" "name the file being written"
  expect_message_has "reports/quality-review" "say that testers only write under reports/quality-review/"
  expect_message_has "TESTING-LOCK" "name the marker reports/quality-review/TESTING-LOCK"
  expect_message_has "coordinator" "say that the coordinator removes the marker"
fi
expect_blocked "$target" Write "$target/src/app.tsx" "Write to src/app.tsx given as an absolute path"
finish "AC-1: with the marker present, a Write to src/app.tsx is blocked and the message names the file, reports/quality-review/ and TESTING-LOCK"

# AC-2 ------------------------------------------------------------------
new_target ac2
lock_on "$target"
expect_blocked "$target" Write "src/app.tsx" "control (the lock must be on for this scenario to mean anything): Write to src/app.tsx"
expect_allowed "$target" Write "reports/quality-review/round-01/desktop-review.md"
expect_allowed "$target" Edit "reports/quality-review/STATUS.md"
expect_allowed "$target" Write "$target/reports/quality-review/round-01/desktop-review.md" "Write to reports/quality-review/round-01/desktop-review.md given as an absolute path"
finish "AC-2: with the marker present, a Write and an Edit inside reports/quality-review/ are allowed"

# AC-3 ------------------------------------------------------------------
new_target ac3
[ ! -e "$target/$marker_rel" ] || problem "setup: the install itself created $marker_rel"
expect_allowed "$target" Write "src/app.tsx"
expect_allowed "$target" Write "$target/src/app.tsx" "Write to src/app.tsx given as an absolute path"
finish "AC-3: without the marker, a Write to src/app.tsx is allowed"

# AC-4 ------------------------------------------------------------------
new_target ac4-with-marker
marked="$target"
lock_on "$marked"
new_target ac4-session
session="$target"
# The session's project folder is the checkout WITHOUT the marker; its installed hooks judge both writes.
expect_blocked "$session" Write "$marked/src/app.tsx" "Write to src/app.tsx in the checkout that has the marker"
expect_allowed "$session" Write "$session/src/app.tsx" "Write to src/app.tsx in the checkout without the marker"
finish "AC-4: the lock follows the file being written, not CLAUDE_PROJECT_DIR: blocked in the checkout with the marker, allowed in the other"

# AC-5 ------------------------------------------------------------------
new_target ac5
lock_on "$target"
expect_blocked "$target" Write "reports/other.md"
expect_blocked "$target" Write "reports/quality-review-notes/a.md"
finish "AC-5: with the marker present, look-alike paths outside the report folder (reports/other.md, reports/quality-review-notes/a.md) are blocked"

# AC-6 ------------------------------------------------------------------
new_target ac6
repo="$target"
lock_on "$repo"
first="$(python3 "$helper" commands "$repo" 2>&1)"
[ -n "$first" ] || problem "after one install, settings.json registers no hook for Edit/Write"
dup="$(printf '%s\n' "$first" | LC_ALL=C sort | uniq -d)"
[ -z "$dup" ] || problem "after one install, an Edit/Write hook is registered more than once: $(one_line "$dup")"
add_problems "$(python3 "$helper" scripts "$repo" 2>&1)"
expect_blocked "$repo" Write "src/app.tsx" "after one install, with the marker present, Write to src/app.tsx"
run "$install" "$repo"
[ "$code" = 0 ] || problem "the second install exited $code: $(first_line)"
second="$(python3 "$helper" commands "$repo" 2>&1)"
[ "$first" = "$second" ] || problem "the hooks registered for Edit/Write differ after the second install: first $(one_line "$first") / second $(one_line "$second")"
dup="$(printf '%s\n' "$second" | LC_ALL=C sort | uniq -d)"
[ -z "$dup" ] || problem "after two installs, an Edit/Write hook is registered more than once: $(one_line "$dup")"
add_problems "$(python3 "$helper" scripts "$repo" 2>&1 | sed 's/^/after two installs, /')"
expect_blocked "$repo" Write "src/app.tsx" "after two installs, with the marker present, Write to src/app.tsx"
finish "AC-6: installing the web pack once or twice registers the tester lock hook for Edit/Write exactly once, with its script installed and executable"

# AC-7 ------------------------------------------------------------------
new_target ac7 --pack none
lock_on "$target"
expect_allowed "$target" Write "src/app.tsx" "with --pack none and the marker present, Write to src/app.tsx"
# Nothing the core installs may know the tester lock. The one exception is the session-start hook,
# which AC-10 requires to name the marker and which the spec lets the core own.
session_scripts="$(python3 - "$target" <<'PY'
import json, os, re, sys
repo = sys.argv[1]
try:
    with open(os.path.join(repo, ".claude", "settings.json"), encoding="utf-8") as fh:
        settings = json.load(fh)
except (OSError, ValueError):
    sys.exit(0)
for group in (settings.get("hooks") or {}).get("SessionStart") or []:
    for hook in group.get("hooks") or []:
        for name in re.findall(r"\.claude/([\w./-]+)", hook.get("command") or ""):
            print(os.path.join(repo, ".claude", name))
PY
)"
mentions="$(grep -r -l -F -- 'TESTING-LOCK' "$target/.claude" 2>/dev/null | grep -v -x -F -e "${session_scripts:-/nonexistent}" || true)"
[ -z "$mentions" ] || problem "with --pack none, files under .claude/ mention the tester lock: $(printf '%s\n' "$mentions" | sed "s|^$target/||" | tr '\n' ' ')"
finish "AC-7: with --pack none, settings.json registers no tester lock hook and its script is not installed"

# AC-8 ------------------------------------------------------------------
skip "AC-8: live session probe (performed by the coordinator and recorded in the PR)"

# AC-9 ------------------------------------------------------------------
target="$work/ac9"
mkdir -p "$target/.claude" "$target/src" "$target/reports/quality-review"
git -C "$target" init -q
printf 'export const app = 1;\n' > "$target/src/app.tsx"
cat > "$target/$settings_rel" <<'JSON'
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
cp "$target/$settings_rel" "$work/ac9-settings-before.json"
run "$install" "$target"
[ "$code" = 0 ] || problem "setup: install exited $code: $(first_line)"
lock_on "$target"
expect_blocked "$target" Write "src/app.tsx" "control (the install must have registered the tester lock for its removal to mean anything): Write to src/app.tsx"
rm "$target/$marker_rel"
run "$install" --uninstall "$target"
[ "$code" = 0 ] || problem "uninstall: expected exit 0, got $code: $(first_line)"
add_problems "$(python3 - "$work/ac9-settings-before.json" "$target/$settings_rel" <<'PY'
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
def commands(s):
    return [h.get("command") for groups in (s.get("hooks") or {}).values()
            for g in (groups or []) for h in (g.get("hooks") or [])]
def deny(s): return (s.get("permissions") or {}).get("deny") or []
details = []
extra = [c for c in commands(after) if c not in commands(before)]
lost = [c for c in commands(before) if c not in commands(after)]
if extra: details.append("%d hooks from the installer remain (for example %s)" % (len(extra), extra[0]))
if lost: details.append("hooks the user had are gone: %s" % ", ".join(lost))
extra = [r for r in deny(after) if r not in deny(before)]
if extra: details.append("%d deny rules from the installer remain (for example %s)" % (len(extra), extra[0]))
if (after.get("permissions") or {}).get("allow") != (before.get("permissions") or {}).get("allow"):
    details.append("the allow list changed")
print("settings.json is not equal to its pre-install JSON: " + ("; ".join(details) or "same entries, different structure: " + json.dumps(after)[:160]))
PY
)"
finish "AC-9: uninstalling a web pack install returns settings.json to its pre-install JSON, the tester lock hook entry included"

run "$root/tests/acceptance/installer-uninstall.sh"
[ "$code" = 0 ] || problem "tests/acceptance/installer-uninstall.sh exited $code: $(printf '%s\n' "$out" | grep -m 1 'FAIL' || printf '%s\n' "$out" | tail -n 1)"
finish "AC-9: the existing uninstall acceptance tests still pass unchanged"

# AC-10 -----------------------------------------------------------------
new_target ac10
quiet="$(python3 "$helper" session "$target" 2>/dev/null)"; code=$?
[ "$code" != 3 ] || problem "settings.json registers no SessionStart hook"
if printf '%s\n' "$quiet" | grep -q -F -- 'TESTING-LOCK'; then
  problem "without the marker, the session-start output still mentions TESTING-LOCK: $(one_line "$quiet")"
fi
lock_on "$target"
said="$(python3 "$helper" session "$target" 2>/dev/null)"
verdict="$(printf '%s' "$said" | python3 "$helper" lockmsg)"
if [ -n "$verdict" ]; then
  add_problems "$verdict"
  problem "the session-start output was: $(one_line "${said:-(empty)}")"
fi
finish "AC-10: with a marker left behind, the session-start hook says a tester write lock is active, names TESTING-LOCK and says deleting it lifts the lock"

# AC-11 -----------------------------------------------------------------
new_target ac11
mkdir -p "$target/product"
printf 'otp-login\nabc1234\n' > "$target/product/TEST-LOCK"
lock_on "$target"
expect_blocked "$target" Write "tests/acceptance/a.spec.ts"
expect_blocked "$target" Write "src/app.tsx"
expect_allowed "$target" Write "reports/quality-review/round-01/x.md"
finish "AC-11: with product/TEST-LOCK and the tester marker both present, tests/acceptance/ and src/ are blocked and reports/quality-review/ is allowed"

# AC-12 -----------------------------------------------------------------
new_target ac12
for agent in desktop-reviewer mobile-reviewer functional-qa; do
  add_problems "$(python3 "$helper" frontmatter "$target/.claude/agents/$agent.md" 2>&1)"
done
finish "AC-12: no installed tester agent (desktop-reviewer, mobile-reviewer, functional-qa) declares hooks: in its frontmatter"

add_problems "$(python3 "$helper" skill "$target/.claude/skills/quality-loop/SKILL.md" 2>&1)"
finish "AC-12: the quality-loop skill creates TESTING-LOCK before calling the testers and removes it after they return, also when a tester fails"

echo
total=$((passed + failed))
if [ "$fail" = 0 ]; then
  echo "All $total acceptance tests passed ($skipped skipped)."
else
  echo "$failed of $total acceptance tests FAILED ($skipped skipped)."
fi
exit "$fail"
