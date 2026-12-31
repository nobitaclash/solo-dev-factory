#!/usr/bin/env bash
# Acceptance tests for product/specs/project-rules.md (AC-1 .. AC-11; AC-11 is a live check).
# Run from anywhere: ./tests/acceptance/project-rules.sh
#
# Every scenario builds its own fresh Git repo under one mktemp -d folder, which is removed on exit.
# Nothing in this repository is written to. Requirements: bash, python3, git.
#
# The spec fixes the script path .claude/hooks/project-rules.sh, its one argument (always, spec,
# direction, build, quality, verify), the file product/RULES.md and its six headings. The tests rely
# on nothing else: every section of a fixture holds one unique marker sentence, and the tests look
# for the presence, absence and order of those markers in what the script prints, never for a
# layout. The session-start hook is found through the installed .claude/settings.json and run the
# way Claude Code runs it.
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
work="$(mktemp -d)"
trap 'rm -r "$work"' EXIT
install="$root/install.sh"
settings_rel=".claude/settings.json"
script_rel=".claude/hooks/project-rules.sh"
rules_rel="product/RULES.md"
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
s_stage=""

# One marker sentence per section. None of them holds a stage name, a path or a backtick.
m_always="Marker KESTREL-4417 belongs to this project."
m_spec="Marker WREN-2093 belongs to this project."
m_direction="Marker PLOVER-6152 belongs to this project."
m_build="Marker OSPREY-5528 belongs to this project."
m_quality="Marker HERON-7731 belongs to this project."
m_verify="Marker DUNLIN-3306 belongs to this project."
m_notes="Marker MAGPIE-8864 belongs to this project."

# ---------------------------------------------------------------- helper (python)

cat > "$helper" <<'PY'
"""Runs the installed rules script and the session-start hook, and reads what they print."""
import json, os, re, subprocess, sys

STAGES = ("always", "spec", "direction", "build", "quality", "verify")


def load(repo):
    with open(os.path.join(repo, ".claude", "settings.json"), encoding="utf-8") as fh:
        data = json.load(fh)
    if not isinstance(data, dict):
        raise ValueError("settings.json is not a JSON object")
    return data


def commands(settings, event):
    found = []
    for group in (settings.get("hooks") or {}).get(event) or []:
        if not isinstance(group, dict):
            continue
        for hook in group.get("hooks") or []:
            if isinstance(hook, dict) and hook.get("type", "command") == "command" and hook.get("command"):
                found.append(hook["command"])
    return found


def cmd_session(repo):
    """Prints what the registered SessionStart hooks print. Exit 3 when none is registered."""
    registered = commands(load(repo), "SessionStart")
    if not registered:
        sys.exit(3)
    payload = json.dumps({"hook_event_name": "SessionStart", "source": "startup", "cwd": repo})
    env = dict(os.environ)
    env["CLAUDE_PROJECT_DIR"] = repo
    for command in registered:
        try:
            done = subprocess.run(["bash", "-c", command], input=payload, capture_output=True, text=True,
                                  env=env, cwd=repo, timeout=30)
            sys.stdout.write(done.stdout)
        except subprocess.TimeoutExpired:
            pass


def cmd_runscript(repo, script, out_path, err_path, *args):
    """Runs the script in <repo> with <args>; stdout and stderr go to the two files; prints the exit code."""
    env = dict(os.environ)
    env["CLAUDE_PROJECT_DIR"] = repo
    try:
        done = subprocess.run([script] + list(args), stdin=subprocess.DEVNULL, capture_output=True,
                              env=env, cwd=repo, timeout=30)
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


def read(path):
    with open(path, encoding="utf-8", errors="replace", newline="") as fh:
        return fh.read()


def word(name):
    return re.compile(r"(?<![A-Za-z0-9_])%s(?![A-Za-z0-9_])" % re.escape(name), re.IGNORECASE)


def cmd_order(path, first, second):
    """Prints one line when both texts are in the file and <first> does not come before <second>."""
    text = read(path)
    a, b = text.find(first), text.find(second)
    if a >= 0 and b >= 0 and a > b:
        print("the Always section is printed after the section of the stage, expected Always first")


def cmd_stages(path):
    """Prints one line per valid stage name the message does not hold as a word."""
    text = read(path)
    for stage in STAGES:
        if not word(stage).search(text):
            print("the message does not list the valid stage %s: %s" % (stage, " ".join(text.split())[:200] or "(no output)"))


def cmd_rulesline(path):
    """Session-start output: a line naming product/RULES.md with Always and Quality, and not Build, on it or the next two."""
    lines = read(path).splitlines()
    hits = [i for i, line in enumerate(lines) if "product/RULES.md" in line]
    if not hits:
        print("the session-start output does not mention product/RULES.md: %s" % (" ".join(" ".join(lines).split())[:200] or "(empty)"))
        return
    seen = []
    for i in hits:
        window = " ".join(lines[i:i + 3])
        missing = [name for name in ("always", "quality") if not word(name).search(window)]
        extra = [name for name in ("build",) if word(name).search(window)]
        if not missing and not extra:
            return
        seen.append((missing, extra, window))
    missing, extra, window = seen[0]
    if missing:
        print("the line that mentions product/RULES.md, and the two after it, do not name the stage(s) %s: %s"
              % (", ".join(missing), " ".join(window.split())[:200]))
    if extra:
        print("the line that mentions product/RULES.md, or the two after it, name the stage Build, which the file does not have: %s"
              % " ".join(window.split())[:200])


def cmd_names(path, shown, *stages):
    """Installed document: must contain project-rules.sh, and one of <stages> as a word on a line that contains it."""
    if not os.path.isfile(path):
        print("%s is not installed" % shown)
        return
    lines = [line for line in read(path).splitlines() if "project-rules.sh" in line]
    if not lines:
        print("%s does not mention project-rules.sh" % shown)
        return
    if not any(word(stage).search(line.replace("project-rules.sh", " ")) for line in lines for stage in stages):
        wanted = stages[0] if len(stages) == 1 else "any of " + ", ".join(stages)
        print("%s mentions project-rules.sh, but no line that does so names the stage %s: %s"
              % (shown, wanted, lines[0].strip()[:140]))


def cmd_precedence(path, shown):
    """Pipeline guide: product/RULES.md, and within 12 lines the precedence rule and its exceptions."""
    if not os.path.isfile(path):
        print("%s is not installed" % shown)
        return
    lines = read(path).splitlines()
    hits = [i for i, line in enumerate(lines) if "product/RULES.md" in line]
    if not hits:
        print("%s does not mention product/RULES.md" % shown)
        return
    near = "\n".join(lines[hits[0]:hits[0] + 13]).lower()
    if not re.search(r"win|preceden|override", near):
        print("%s: the 12 lines after the first mention of product/RULES.md do not say which side wins (win, precedence or override)" % shown)
    if "lock" not in near:
        print("%s: the 12 lines after the first mention of product/RULES.md do not name the locks as an exception" % shown)
    if "approv" not in near:
        print("%s: the 12 lines after the first mention of product/RULES.md do not name the user's approval as an exception" % shown)


if __name__ == "__main__":
    {"session": cmd_session, "runscript": cmd_runscript, "order": cmd_order, "stages": cmd_stages,
     "rulesline": cmd_rulesline, "names": cmd_names, "precedence": cmd_precedence}[sys.argv[1]](*sys.argv[2:])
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

project_files() { # project_files <repo>: the two files the rules of AC-2 name
  mkdir -p "$1/docs"
  printf '# Agents\n\nRules for agents working in this repo.\n' > "$1/AGENTS.md"
  printf '# Code rules\n\nKeep functions short.\n' > "$1/docs/code-rules.md"
}

# rules_basic <repo>: the product/RULES.md of AC-2 and AC-3: Always, Build and Quality; no Spec section.
rules_basic() {
  mkdir -p "$1/product"
  {
    printf '# Project rules\n\n'
    printf '## Always\n\n'
    printf -- '- Read `AGENTS.md` before any work.\n'
    printf -- '- %s\n\n' "$m_always"
    printf '## Build\n\n'
    printf -- '- Follow `docs/code-rules.md`.\n'
    printf -- '- Run `pnpm ui:verify final` before opening the PR.\n'
    printf -- '- %s\n\n' "$m_build"
    printf '## Quality\n\n'
    printf -- '- %s\n' "$m_quality"
  } > "$1/$rules_rel"
}

# rules_run <repo> <stage>: run the installed project-rules.sh <stage> with CLAUDE_PROJECT_DIR and the
# working folder set to <repo>. Sets $s_ran (1 when the script exists and was run), $s_code and
# $s_stage; stdout and stderr are kept in $s_out and $s_err. A script that is not installed is one
# problem, and the expect_* helpers below then stay silent, so a missing feature reads as one line.
rules_run() {
  s_ran=0
  s_code=""
  s_stage="$2"
  : > "$s_out"
  : > "$s_err"
  if [ ! -f "$1/$script_rel" ]; then
    problem "$script_rel is not installed, so the project's rules cannot be read"
    return
  fi
  if [ ! -x "$1/$script_rel" ]; then
    problem "$script_rel is installed but not executable"
    return
  fi
  s_code="$(python3 "$helper" runscript "$1" "$1/$script_rel" "$s_out" "$s_err" "$2" 2>&1)"
  s_ran=1
  case "$s_code" in
    124|126|127) problem "project-rules.sh $2 could not be run to its end (exit $s_code): $(one_line "$(cat "$s_err")")"; s_ran=0 ;;
  esac
}

s_message() { cat "$s_out" "$s_err"; } # everything the script said, stdout then stderr

expect_ok() { # the script must have exited 0
  [ "$s_ran" = 1 ] || return 0
  [ "$s_code" = 0 ] || problem "project-rules.sh $s_stage: expected exit 0, got $s_code: $(one_line "$(s_message)")"
}

expect_refused() { # the script must have exited non-zero
  [ "$s_ran" = 1 ] || return 0
  [ "$s_code" != 0 ] || problem "project-rules.sh $s_stage: expected a non-zero exit, got 0: $(one_line "$(s_message)")"
}

expect_printed() { # expect_printed <text> <what it is>: stdout must contain the text
  [ "$s_ran" = 1 ] || return 0
  grep -q -F -- "$1" "$s_out" || problem "project-rules.sh $s_stage: stdout does not contain $2"
}

expect_not_printed() { # expect_not_printed <text> <what it is>: stdout must not contain the text
  [ "$s_ran" = 1 ] || return 0
  ! grep -q -F -- "$1" "$s_out" || problem "project-rules.sh $s_stage: stdout contains $2, which belongs to another section"
}

expect_always_first() { # expect_always_first <marker of the stage's section>
  [ "$s_ran" = 1 ] || return 0
  add_problems "$(python3 "$helper" order "$s_out" "$m_always" "$1" 2>&1 | sed "s|^|project-rules.sh $s_stage: |")"
}

expect_said() { # expect_said <fixed text> <what it is>: stdout or stderr must contain the text
  [ "$s_ran" = 1 ] || return 0
  s_message | grep -q -F -- "$1" || problem "project-rules.sh $s_stage: the message does not name $2: $(one_line "$(s_message)")"
}

expect_said_like() { # expect_said_like <pattern> <what the message should say>: grep -E, case-insensitive
  [ "$s_ran" = 1 ] || return 0
  s_message | grep -q -i -E -- "$1" || problem "project-rules.sh $s_stage: the message does not say $2: $(one_line "$(s_message)")"
}

session_start() { # session_start <repo>: sets $out to what the registered SessionStart hooks print
  out="$(python3 "$helper" session "$1" 2>/dev/null)"; code=$?
  [ "$code" != 3 ] || problem "settings.json registers no SessionStart hook"
}

# state_plain <repo>: a product/STATE.md that names none of the stages Always, Quality or Build
state_plain() {
  mkdir -p "$1/product"
  {
    printf '# Product state\n\n'
    printf '| Slug | Stage | Status | Risk | Branch / PR | Updated | Next action |\n'
    printf '|---|---|---|---|---|---|---|\n'
    printf '| otp-login | spec | draft | medium | none | 2026-12-31 | The owner reads the draft |\n'
  } > "$1/product/STATE.md"
}

# ---------------------------------------------------------------- scenarios

echo "project rules"

# AC-1 ------------------------------------------------------------------
new_target ac1
[ ! -e "$target/$rules_rel" ] || problem "setup: the install itself created $rules_rel"
rules_run "$target" build
expect_ok
if [ "$s_ran" = 1 ] && [ -s "$s_out" ]; then
  problem "project-rules.sh build: expected no output, got: $(one_line "$(cat "$s_out")")"
fi
finish "AC-1: with no product/RULES.md, project-rules.sh build exits 0 and prints nothing"

# AC-2 ------------------------------------------------------------------
new_target ac2
project_files "$target"
rules_basic "$target"
rules_run "$target" build
expect_ok
expect_printed "$m_always" "the text of the Always section"
expect_printed "$m_build" "the text of the Build section"
expect_printed 'AGENTS.md' "AGENTS.md, which the Always section names"
expect_printed 'docs/code-rules.md' "docs/code-rules.md, which the Build section names"
expect_printed 'pnpm ui:verify final' "the command pnpm ui:verify final of the Build section"
expect_always_first "$m_build"
expect_not_printed "$m_quality" "the text of the Quality section"
finish "AC-2: project-rules.sh build exits 0 and prints the Always section, then the Build section, and not the Quality section"

# AC-3 ------------------------------------------------------------------
new_target ac3-quality
project_files "$target"
rules_basic "$target"
rules_run "$target" quality
expect_ok
expect_printed "$m_always" "the text of the Always section"
expect_printed "$m_quality" "the text of the Quality section"
expect_always_first "$m_quality"
expect_not_printed "$m_build" "the text of the Build section"
finish "AC-3: project-rules.sh quality prints the Always section, then the Quality section, and not the Build section"

new_target ac3-spec
project_files "$target"
rules_basic "$target"
rules_run "$target" spec
expect_ok
expect_printed "$m_always" "the text of the Always section"
expect_not_printed "$m_build" "the text of the Build section"
expect_not_printed "$m_quality" "the text of the Quality section"
finish "AC-3: project-rules.sh spec, a stage with no section in the file, exits 0 and prints the Always section only"

new_target ac3-always
project_files "$target"
rules_basic "$target"
rules_run "$target" always
expect_ok
expect_printed "$m_always" "the text of the Always section"
expect_not_printed "$m_build" "the text of the Build section"
expect_not_printed "$m_quality" "the text of the Quality section"
finish "AC-3: project-rules.sh always prints the Always section only"

# AC-4 ------------------------------------------------------------------
new_target ac4
project_files "$target"
mkdir -p "$target/product"
{
  printf '# Project rules\n\n'
  printf '## Always\n\n'
  printf -- '- Read `AGENTS.md` before any work.\n'
  printf -- '- %s\n\n' "$m_always"
  printf '## Build\n\n'
  printf -- '- Follow `docs/moved.md`.\n'
  printf -- '- %s\n' "$m_build"
} > "$target/$rules_rel"
[ ! -e "$target/docs/moved.md" ] || problem "setup: docs/moved.md exists"
rules_run "$target" build
expect_refused
expect_said 'docs/moved.md' "the missing path docs/moved.md"
expect_said_like '(^|[^a-z0-9_])build([^a-z0-9_]|$)' "that the path is named in the section Build"
finish "AC-4: a Build section that names the missing docs/moved.md makes project-rules.sh build exit non-zero with a message naming docs/moved.md and Build"

rules_run "$target" spec
expect_ok
expect_printed "$m_always" "the text of the Always section"
finish "AC-4: with the same file, project-rules.sh spec still exits 0 and prints the Always section"

# AC-5 ------------------------------------------------------------------
new_target ac5
project_files "$target"
rules_basic "$target"
rules_run "$target" deploy
expect_refused
[ "$s_ran" = 1 ] && add_problems "$({ s_message > "$work/message.txt"; python3 "$helper" stages "$work/message.txt"; } 2>&1 | sed 's|^|project-rules.sh deploy: |')"
finish "AC-5: the unknown stage deploy is refused with a non-zero exit and a message that lists always, spec, direction, build, quality and verify"

# AC-6 ------------------------------------------------------------------
new_target ac6-edge
project_files "$target"
mkdir -p "$target/product"
{
  printf '# Project rules\r\n\r\n'
  printf '## Always\r\n\r\n'
  printf -- '- %s\r\n\r\n' "$m_always"
  printf '## build\r\n\r\n'
  printf -- '- Follow `docs/code-rules.md`.\r\n'
  printf -- '- Run `pnpm ui:verify final <contract>` for every screen the change touches.\r\n'
  printf -- '- The guide is at `https://example.com/guide`.\r\n'
  printf -- '- Read the screen patterns in `.ai/patterns/*.md`.\r\n'
  printf -- '- %s\r\n\r\n' "$m_build"
  printf '## Notes\r\n\r\n'
  printf -- '- %s\r\n\r\n' "$m_notes"
  printf '## Quality\r\n\r\n'
  printf -- '- %s\r\n' "$m_quality"
} > "$target/$rules_rel"
[ ! -e "$target/.ai" ] || problem "setup: the folder .ai exists"
rules_run "$target" build
expect_ok
expect_printed "$m_always" "the text of the Always section"
expect_printed "$m_build" "the text of the section under the heading ## build"
expect_not_printed "$m_notes" "the text of the unknown section Notes"
expect_not_printed "$m_quality" "the text of the Quality section"
finish "AC-6: with a lowercase ## build heading, Windows line endings, a ## Notes section and a backticked command, URL and glob, project-rules.sh build exits 0, prints the Build section and never Notes"

new_target ac6-words
mkdir -p "$target/product"
{
  printf '# Project rules\n\n'
  printf '## Always\n\n'
  printf -- '- Never commit on `main`.\n'
  printf -- '- This project uses `pnpm`, not npm.\n'
  printf -- '- %s\n' "$m_always"
} > "$target/$rules_rel"
rules_run "$target" always
expect_ok
expect_printed "$m_always" "the text of the Always section"
finish "AC-6: a backticked word that is not a path (main) and a backticked command name (pnpm) are not reported as missing paths"

# AC-7 ------------------------------------------------------------------
new_target ac7-parent
printf 'A file next to the repo, not in it.\n' > "$work/secrets.md"
mkdir -p "$target/product"
{
  printf '# Project rules\n\n'
  printf '## Always\n\n'
  printf -- '- Read `../secrets.md` first.\n'
  printf -- '- %s\n' "$m_always"
} > "$target/$rules_rel"
rules_run "$target" always
expect_refused
expect_said '../secrets.md' "the path ../secrets.md"
expect_said_like 'inside|within|outside' "that the path must be inside the repo"
finish "AC-7: an Always section that names ../secrets.md, a file that exists outside the repo, is refused with a non-zero exit and a message that names the path and says it must be inside the repo"

new_target ac7-absolute
mkdir -p "$target/product"
{
  printf '# Project rules\n\n'
  printf '## Always\n\n'
  printf -- '- Read `/etc/passwd` first.\n'
  printf -- '- %s\n' "$m_always"
} > "$target/$rules_rel"
rules_run "$target" always
expect_refused
expect_said '/etc/passwd' "the path /etc/passwd"
expect_said_like 'inside|within|outside' "that the path must be inside the repo"
finish "AC-7: an Always section that names the absolute path /etc/passwd is refused with a non-zero exit and a message that names the path and says it must be inside the repo"

# AC-8 ------------------------------------------------------------------
new_target ac8-rules
state_plain "$target"
{
  printf '# Project rules\n\n'
  printf '## Always\n\n'
  printf -- '- %s\n\n' "$m_always"
  printf '## Quality\n\n'
  printf -- '- %s\n' "$m_quality"
} > "$target/$rules_rel"
session_start "$target"
printf '%s\n' "$out" > "$work/session.txt"
add_problems "$(python3 "$helper" rulesline "$work/session.txt" 2>&1)"

new_target ac8-none
state_plain "$target"
session_start "$target"
[ -n "$out" ] || problem "without product/RULES.md: the session-start hook printed nothing at all, although product/STATE.md exists"
if printf '%s\n' "$out" | grep -q -F -- 'RULES.md'; then
  problem "without product/RULES.md, the session-start output still mentions RULES.md: $(one_line "$(printf '%s\n' "$out" | grep -m 1 -F -- 'RULES.md')")"
fi
finish "AC-8: the session-start hook says product/RULES.md is present and names its stages Always and Quality, not Build; without the file it says nothing about rules"

# AC-9 ------------------------------------------------------------------
new_target ac9
skills="$target/.claude/skills"
agents="$target/.claude/agents"
add_problems "$(python3 "$helper" names "$skills/spec/SKILL.md" "the /spec skill" spec 2>&1)"
add_problems "$(python3 "$helper" names "$skills/build/SKILL.md" "the /build skill" build 2>&1)"
add_problems "$(python3 "$helper" names "$skills/verify-setup/SKILL.md" "the /verify-setup skill" verify 2>&1)"
add_problems "$(python3 "$helper" names "$skills/next-step/SKILL.md" "the /next-step skill" always spec direction build quality verify 2>&1)"
add_problems "$(python3 "$helper" names "$skills/mockup/SKILL.md" "the /mockup skill" direction 2>&1)"
add_problems "$(python3 "$helper" names "$skills/quality-loop/SKILL.md" "the /quality-loop skill" quality 2>&1)"
finish "AC-9: the installed /spec, /build, /verify-setup, /next-step, /mockup and /quality-loop skills each name project-rules.sh with their own stage"

add_problems "$(python3 "$helper" names "$agents/acceptance-test-writer.md" "the agent acceptance-test-writer" build 2>&1)"
add_problems "$(python3 "$helper" names "$agents/feature-builder.md" "the agent feature-builder" build 2>&1)"
for agent in desktop-reviewer mobile-reviewer functional-qa quality-fixer; do
  add_problems "$(python3 "$helper" names "$agents/$agent.md" "the agent $agent" quality 2>&1)"
done
finish "AC-9: the installed agents (test writer, builder, the three testers, the fixer) each name project-rules.sh with their own stage"

add_problems "$(python3 "$helper" precedence "$skills/next-step/pipeline.md" "the pipeline guide (skills/next-step/pipeline.md)" 2>&1)"
finish "AC-9: the pipeline guide names product/RULES.md and states that the project's rules win, except over the locks and the user's approval"

# AC-10 -----------------------------------------------------------------
new_target ac10-script --pack none
if [ ! -f "$target/$script_rel" ]; then
  problem "after an install with --pack none, $script_rel does not exist"
elif [ ! -x "$target/$script_rel" ]; then
  problem "after an install with --pack none, $script_rel is not executable"
fi
run "$install" --uninstall "$target"
[ "$code" = 0 ] || problem "uninstall: expected exit 0, got $code: $(first_line)"
[ ! -e "$target/$script_rel" ] || problem "after the uninstall, $script_rel still exists"
finish "AC-10: an install with --pack none ships project-rules.sh, executable, and --uninstall removes it"

# The user's own rules file exists before the kit arrives. Its bytes (Windows line endings, no
# final newline) are compared with a copy kept outside the repo.
target="$work/ac10-rules"
mkdir -p "$target/src" "$target/product"
git -C "$target" init -q
printf 'export const app = 1;\n' > "$target/src/app.tsx"
printf '# Project rules\r\n\r\n## Always\r\n\r\n- %s\r\n\r\n## Quality\r\n\r\n- %s' "$m_always" "$m_quality" > "$target/$rules_rel"
cp "$target/$rules_rel" "$work/rules-before.md"
same_rules() { # same_rules <when>
  if [ ! -f "$target/$rules_rel" ]; then
    problem "$1, the user's $rules_rel is gone"
  elif ! cmp -s "$work/rules-before.md" "$target/$rules_rel"; then
    problem "$1, the user's $rules_rel is no longer byte-identical to what the user wrote"
  fi
}
run "$install" "$target" --pack none
[ "$code" = 0 ] || problem "install: expected exit 0, got $code: $(first_line)"
if [ ! -f "$target/$script_rel" ]; then
  problem "after the install, $script_rel does not exist, so this is not yet a kit that knows $rules_rel"
elif [ ! -x "$target/$script_rel" ]; then
  problem "after the install, $script_rel is not executable"
fi
same_rules "after the install"
run "$install" "$target" --pack none
[ "$code" = 0 ] || problem "second install: expected exit 0, got $code: $(first_line)"
same_rules "after the second install"
run "$install" --uninstall "$target"
[ "$code" = 0 ] || problem "uninstall: expected exit 0, got $code: $(first_line)"
same_rules "after the uninstall"
[ ! -e "$target/$script_rel" ] || problem "after the uninstall, $script_rel still exists"
finish "AC-10: a user's product/RULES.md is byte-identical after an install that ships project-rules.sh, after a second install and after --uninstall"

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
