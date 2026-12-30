#!/usr/bin/env bash
# Tests for the hooks and the installer. Run from anywhere: ./tests/run.sh
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -r "$work"' EXIT
fail=0

check() { # check <description> <expected exit code> <actual exit code>
  if [ "$2" = "$3" ]; then
    echo "  ok    $1"
  else
    echo "  FAIL  $1 (expected exit $2, got $3)"
    fail=1
  fi
}

payload() { # payload <key> <value> [cwd]
  python3 -c 'import json,sys; print(json.dumps({"tool_input": {sys.argv[1]: sys.argv[2]}, "cwd": sys.argv[3]}))' "$1" "$2" "${3:-$work}"
}

push_case() { # push_case <expected> <command>
  payload command "$2" | "$root/core/hooks/block-main-push.sh" 2>/dev/null
  check "push guard: $2" "$1" "$?"
}

echo "block-main-push.sh"
mkdir -p "$work/repo" && git -C "$work/repo" init -q -b work-branch
cd "$work/repo"
push_case 0 "git push -u origin feature/otp-login"
push_case 0 "git push origin fix-main-menu"
push_case 0 "ls -la"
push_case 0 "test -f a && git push origin quality/round-02"
push_case 0 "echo 'git push -f origin main' > notes.txt"
push_case 0 "git push"
push_case 2 "git push origin main"
push_case 2 "git push origin HEAD:main"
push_case 2 "git push origin master"
push_case 2 "git push -f origin feature/otp-login"
push_case 2 "git push --force-with-lease origin feature/otp-login"
push_case 2 "git push origin +feature/otp-login"
push_case 2 "cd x && git -C . push origin master"
git -C "$work/repo" checkout -q -b main
push_case 2 "git push"

echo "protect-acceptance-tests.sh"
project="$work/project"
mkdir -p "$project/product"
lock_case() { # lock_case <expected> <file path>
  payload file_path "$2" "$project" | CLAUDE_PROJECT_DIR="$project" "$root/core/hooks/protect-acceptance-tests.sh" 2>/dev/null
  check "test lock: $2" "$1" "$?"
}
lock_case 2 "tests/acceptance/login.spec.ts"
lock_case 2 "$project/tests/acceptance/a/b.ts"
lock_case 2 "/some/worktree/tests/acceptance/x.ts"
lock_case 0 "src/login.ts"
lock_case 0 "tests/unit/x.test.ts"
lock_case 0 "tests/acceptance-notes.md"
printf '# Product state\n\nacceptance_dir: e2e/ac\n' > "$project/product/STATE.md"
lock_case 2 "e2e/ac/x.spec.ts"
lock_case 0 "tests/acceptance/x.ts"
lock_case 0 "e2e/other/x.ts"

echo "reports-only-write.sh"
report_case() { # report_case <expected> <file path>
  payload file_path "$2" "$project" | "$root/packs/web/hooks/reports-only-write.sh" 2>/dev/null
  check "tester write: $2" "$1" "$?"
}
report_case 0 "reports/quality-review/round-01/desktop-review.md"
report_case 0 "$project/reports/quality-review/STATUS.md"
report_case 2 "src/app.tsx"
report_case 2 "reports/other.md"
report_case 2 "reports/quality-review-fake/a.md"

echo "resume-status.sh"
out="$(CLAUDE_PROJECT_DIR="$work/empty" "$root/core/hooks/resume-status.sh")"
check "silent without state" 0 "$([ -z "$out" ] && echo 0 || echo 1)"
out="$(CLAUDE_PROJECT_DIR="$project" "$root/core/hooks/resume-status.sh")"
check "prints saved state" 0 "$(printf '%s' "$out" | grep -q 'acceptance_dir: e2e/ac' && echo 0 || echo 1)"

echo "install.sh"
app="$work/app"
mkdir -p "$app/.claude"
printf '{"permissions":{"deny":["Bash(curl *)"],"allow":["Bash(npm test)"]},"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"./mine.sh"}]}]}}' > "$app/.claude/settings.json"
"$root/install.sh" "$app" >/dev/null; check "installs core + web" 0 "$?"
"$root/install.sh" "$app" >/dev/null; check "runs a second time" 0 "$?"
python3 - "$app" <<'PY'
import json, os, sys
app = sys.argv[1]
s = json.load(open(os.path.join(app, ".claude", "settings.json")))
deny = s["permissions"]["deny"]
pre = [h["command"] for g in s["hooks"]["PreToolUse"] for h in g["hooks"]]
assert "Bash(curl *)" in deny and "Bash(sudo *)" in deny, "deny rules not merged"
assert len(deny) == len(set(deny)), "duplicate deny rules"
assert s["permissions"]["allow"] == ["Bash(npm test)"], "existing allow rules lost"
assert "./mine.sh" in pre, "existing hook lost"
assert sum("block-main-push.sh" in c for c in pre) == 1, "hook duplicated or missing"
assert len(s["hooks"]["SessionStart"]) == 1, "session hook duplicated or missing"
for path in ["skills/spec/SKILL.md", "skills/build/SKILL.md", "skills/mockup/SKILL.md",
             "skills/quality-loop/rounds.md", "agents/feature-builder.md", "agents/functional-qa.md",
             "hooks/reports-only-write.sh", "SOLO-DEV-FACTORY.md", "SOLO-DEV-FACTORY-web.md"]:
    assert os.path.exists(os.path.join(app, ".claude", path)), "missing " + path
assert os.access(os.path.join(app, ".claude", "hooks", "block-main-push.sh"), os.X_OK), "hook not executable"
PY
check "settings merged, files in place" 0 "$?"
bare="$work/bare"; mkdir -p "$bare"
"$root/install.sh" "$bare" --pack none >/dev/null; check "installs core only" 0 "$?"
check "core-only has no web skill" 0 "$([ ! -e "$bare/.claude/skills/mockup" ] && echo 0 || echo 1)"
"$root/install.sh" "$bare" --pack nope >/dev/null 2>&1; check "rejects unknown pack" 1 "$?"

echo "self-install"
# This repo uses its own core. The copy under .claude/ must match core/, or agents here run stale skills.
stale=0
if [ -d "$root/.claude" ]; then
  for part in skills agents hooks; do
    while IFS= read -r file; do
      rel="${file#"$root/core/"}"
      if ! cmp -s "$file" "$root/.claude/$rel"; then
        echo "  FAIL  .claude/$rel differs from core/$rel (run: ./install.sh . --pack none)"
        stale=1
      fi
    done < <(find "$root/core/$part" -type f)
  done
  cmp -s "$root/core/SOLO-DEV-FACTORY.md" "$root/.claude/SOLO-DEV-FACTORY.md" || { echo "  FAIL  .claude/SOLO-DEV-FACTORY.md is stale"; stale=1; }
fi
check "installed copy matches core" 0 "$stale"

echo "frontmatter"
python3 - "$root" <<'PY'
import glob, os, re, sys
root = sys.argv[1]
bad = 0
files = glob.glob(os.path.join(root, "**", "SKILL.md"), recursive=True) + glob.glob(os.path.join(root, "**", "agents", "*.md"), recursive=True)
for path in sorted(files):
    text = open(path, encoding="utf-8").read()
    m = re.match(r"---\n(.*?)\n---\n", text, re.S)
    keys = set(re.findall(r"^([A-Za-z-]+):", m.group(1), re.M)) if m else set()
    if not {"name", "description"} <= keys:
        print("  FAIL  missing name/description:", os.path.relpath(path, root)); bad = 1
    name = re.search(r"^name:\s*(\S+)", m.group(1), re.M).group(1) if m else ""
    expected = os.path.basename(os.path.dirname(path)) if path.endswith("SKILL.md") else os.path.basename(path)[:-3]
    if name != expected:
        print("  FAIL  name does not match path:", os.path.relpath(path, root)); bad = 1
print("  ok    %d skill and agent files" % len(files) if not bad else "")
sys.exit(bad)
PY
[ "$?" = 0 ] || fail=1

echo
if [ "$fail" = 0 ]; then echo "All tests passed."; else echo "Some tests FAILED."; fi
exit "$fail"
