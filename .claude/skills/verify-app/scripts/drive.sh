#!/usr/bin/env bash
# Drive one feature of solo-dev-factory in a throwaway repo and capture evidence.
#   drive.sh install | install-merge | uninstall | push-guard | test-lock | tester-lock
set -uo pipefail

feature="${1:-}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
stamp="$(date +%Y%m%d-%H%M%S)"
evidence="$root/verify-evidence/$feature-$stamp"
target="$(mktemp -d)"
trap 'rm -r "$target"' EXIT
failed=0

case "$feature" in
  install|install-merge|uninstall|push-guard|test-lock|tester-lock) ;;
  *) echo "Usage: drive.sh install | install-merge | uninstall | push-guard | test-lock | tester-lock" >&2; exit 64 ;;
esac

snapshot() { # snapshot <folder>: path and checksum of every file outside .git
  (cd "$1" && find . -path ./.git -prune -o -type f -print | sort | while IFS= read -r f; do
    printf '%s  %s\n' "$(python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$f")" "$f"
  done)
}

mkdir -p "$evidence"
log="$evidence/transcript.txt"

run() { # run <command...>: record the command, its output and exit code
  echo "\$ $*" >> "$log"
  "$@" >> "$log" 2>&1
  local code=$?
  echo "[exit $code]" >> "$log"
  return $code
}

expect() { # expect <description> <condition exit code>
  if [ "$2" = 0 ]; then echo "PASS  $1" >> "$log"; else echo "FAIL  $1" >> "$log"; failed=1; fi
}

hook() { # hook <script> <key> <value> <expected exit>
  echo "\$ echo '{\"tool_input\":{\"$2\":\"$3\"}}' | .claude/hooks/$1" >> "$log"
  python3 -c 'import json,sys; print(json.dumps({"tool_input": {sys.argv[1]: sys.argv[2]}, "cwd": sys.argv[3]}))' "$2" "$3" "$target" \
    | (cd "$target" && CLAUDE_PROJECT_DIR="$target" ".claude/hooks/$1") >> "$log" 2>&1
  local code=$?
  echo "[exit $code]" >> "$log"
  expect "$1 <- $3 (want exit $4)" "$([ "$code" = "$4" ] && echo 0 || echo 1)"
}

git -C "$target" init -q -b work-branch

if [ "$feature" = "install-merge" ]; then
  mkdir -p "$target/.claude"
  printf '{"permissions":{"allow":["Bash(npm test)"],"deny":["Bash(curl *)"]}}\n' > "$target/.claude/settings.json"
  echo "# settings.json before install" >> "$log"; cat "$target/.claude/settings.json" >> "$log"
fi

if [ "$feature" = "uninstall" ]; then
  # A repo that already has the user's own skill, hook and settings, one deny rule shared with the installer.
  mkdir -p "$target/.claude/skills/my-skill" "$target/.claude/hooks"
  printf '# Working rules\n\nRun the tests before you commit.\n' > "$target/AGENTS.md"
  printf -- '---\nname: my-skill\ndescription: mine\n---\nMine.\n' > "$target/.claude/skills/my-skill/SKILL.md"
  printf '#!/usr/bin/env bash\nexit 0\n' > "$target/.claude/hooks/my-hook.sh"
  printf '{"permissions":{"allow":["Bash(npm test)"],"deny":["Bash(curl *)","Bash(sudo *)"]},"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"./mine.sh"}]}]}}\n' > "$target/.claude/settings.json"
  snapshot "$target" > "$evidence/before-install.txt"
  cp "$target/.claude/settings.json" "$evidence/settings-before-install.json"
fi

run "$root/install.sh" "$target"
expect "installer exits 0" "$?"

case "$feature" in
  uninstall)
    expect "install wrote a manifest" "$([ -f "$target/.claude/solo-dev-factory.manifest.json" ] && echo 0 || echo 1)"
    expect "install added the pointer block to the user's AGENTS.md" "$(grep -q -x -F '<!-- solo-dev-factory:begin -->' "$target/AGENTS.md" && echo 0 || echo 1)"
    printf '\nMy own note.\n' >> "$target/.claude/skills/spec/template.md"
    echo "# the user edits .claude/skills/spec/template.md after installing" >> "$log"
    snapshot "$target" > "$evidence/before-dry-run.txt"
    run "$root/install.sh" --uninstall --dry-run "$target"
    expect "dry run exits 0" "$?"
    snapshot "$target" > "$evidence/after-dry-run.txt"
    expect "dry run changed no file" "$(cmp -s "$evidence/before-dry-run.txt" "$evidence/after-dry-run.txt" && echo 0 || echo 1)"
    run "$root/install.sh" --uninstall "$target"
    expect "uninstall exits 0" "$?"
    expect "manifest is gone" "$([ ! -e "$target/.claude/solo-dev-factory.manifest.json" ] && echo 0 || echo 1)"
    expect "an installed skill is gone" "$([ ! -e "$target/.claude/skills/build/SKILL.md" ] && echo 0 || echo 1)"
    expect "installed agents folder is gone" "$([ ! -e "$target/.claude/agents" ] && echo 0 || echo 1)"
    expect "the edited file is kept" "$(grep -q 'My own note.' "$target/.claude/skills/spec/template.md" 2>/dev/null && echo 0 || echo 1)"
    expect "the edited file is named as modified" "$(grep -q 'template.md (modified since install)' "$log" && echo 0 || echo 1)"
    python3 -c 'import json,sys; sys.exit(0 if json.load(open(sys.argv[1])) == json.load(open(sys.argv[2])) else 1)' \
      "$evidence/settings-before-install.json" "$target/.claude/settings.json"
    expect "settings.json equals its pre-install content" "$?"
    # settings.json is compared as JSON above: the installer rewrites it with its own indentation.
    snapshot "$target" | grep -v -e 'skills/spec/template.md$' -e '\.claude/settings\.json$' > "$evidence/after-uninstall.txt"
    grep -v '\.claude/settings\.json$' "$evidence/before-install.txt" > "$evidence/before-install-without-settings.txt"
    expect "no other file differs from before the install, except the edited one" "$(cmp -s "$evidence/before-install-without-settings.txt" "$evidence/after-uninstall.txt" && echo 0 || echo 1)"
    run "$root/install.sh" --uninstall "$target"
    expect "a second uninstall fails: no manifest" "$([ "$?" != 0 ] && echo 0 || echo 1)"
    cp "$target/.claude/settings.json" "$evidence/settings.json"
    ;;
  install|install-merge)
    run "$root/install.sh" "$target"
    expect "second run exits 0" "$?"
    for path in skills/spec/SKILL.md skills/build/SKILL.md skills/mockup/SKILL.md agents/feature-builder.md hooks/block-main-push.sh SOLO-DEV-FACTORY.md; do
      expect "installed: .claude/$path" "$([ -e "$target/.claude/$path" ] && echo 0 || echo 1)"
    done
    expect "hooks are executable" "$([ -x "$target/.claude/hooks/block-main-push.sh" ] && echo 0 || echo 1)"
    python3 - "$target/.claude/settings.json" "$feature" >> "$log" 2>&1 <<'PY'
import json, sys
s = json.load(open(sys.argv[1]))
deny = s["permissions"]["deny"]
pre = [h["command"] for g in s["hooks"]["PreToolUse"] for h in g["hooks"]]
assert "Bash(sudo *)" in deny, "deny rules missing"
assert len(deny) == len(set(deny)), "duplicate deny rules after two runs"
assert sum("block-main-push.sh" in c for c in pre) == 1, "push hook missing or duplicated"
if sys.argv[2] == "install-merge":
    assert "Bash(curl *)" in deny, "the user's own deny rule was lost"
    assert s["permissions"]["allow"] == ["Bash(npm test)"], "the user's allow rules were lost"
print("settings.json checks held")
PY
    expect "settings.json is merged correctly" "$?"
    cp "$target/.claude/settings.json" "$evidence/settings.json"
    ;;
  push-guard)
    hook block-main-push.sh command "git push -u origin feature/x" 0
    hook block-main-push.sh command "git push origin main" 2
    hook block-main-push.sh command "git push origin HEAD:main" 2
    hook block-main-push.sh command "git push --force origin feature/x" 2
    hook block-main-push.sh command "echo 'git push origin main' > notes.txt" 0
    ;;
  test-lock)
    hook protect-acceptance-tests.sh file_path "tests/acceptance/login.spec.ts" 0
    mkdir -p "$target/product"
    printf 'otp-login\nabc1234\n' > "$target/product/TEST-LOCK"
    echo "# product/TEST-LOCK now exists: the lock is on" >> "$log"
    hook protect-acceptance-tests.sh file_path "tests/acceptance/login.spec.ts" 2
    hook protect-acceptance-tests.sh file_path "src/login.ts" 0
    printf '# Product state\n\nacceptance_dir: e2e/ac\n' > "$target/product/STATE.md"
    echo "# product/STATE.md now sets acceptance_dir: e2e/ac" >> "$log"
    hook protect-acceptance-tests.sh file_path "e2e/ac/login.spec.ts" 2
    hook protect-acceptance-tests.sh file_path "tests/acceptance/login.spec.ts" 0
    rm "$target/product/TEST-LOCK"
    echo "# product/TEST-LOCK removed: the lock is off" >> "$log"
    hook protect-acceptance-tests.sh file_path "e2e/ac/login.spec.ts" 0
    python3 -c 'import json,sys; s=json.load(open(sys.argv[1])); sys.exit(0 if any("protect-acceptance-tests.sh" in h.get("command","") and "Write" in g.get("matcher","") for g in s["hooks"]["PreToolUse"] for h in g["hooks"]) else 1)' "$target/.claude/settings.json"
    expect "the lock hook is registered for Edit/Write in the installed settings.json" "$?"
    ;;
  tester-lock)
    hook tester-write-lock.sh file_path "src/app.tsx" 0
    run env CLAUDE_PROJECT_DIR="$target" "$target/.claude/hooks/tester-lock.sh" on 1
    expect "tester-lock.sh on 1 exits 0 and creates the marker and round-01/work/" "$([ "$?" = 0 ] && [ -f "$target/reports/quality-review/TESTING-LOCK" ] && [ -d "$target/reports/quality-review/round-01/work" ] && echo 0 || echo 1)"
    run env CLAUDE_PROJECT_DIR="$target" "$target/.claude/hooks/tester-lock.sh" status
    expect "status says the lock is on for round-01" "$(grep -q 'lock is on for round-01 (' "$log" && echo 0 || echo 1)"
    hook tester-write-lock.sh file_path "src/app.tsx" 2
    expect "the refusal names the file and the marker" "$(grep -q 'Blocked: .*src/app.tsx.*reports/quality-review/TESTING-LOCK' "$log" && echo 0 || echo 1)"
    hook tester-write-lock.sh file_path "reports/other.md" 2
    hook tester-write-lock.sh file_path "reports/quality-review-notes/a.md" 2
    hook tester-write-lock.sh file_path "reports/quality-review/round-01/desktop-review.md" 0
    hook tester-write-lock.sh file_path "reports/quality-review/STATUS.md" 0
    hook tester-write-lock.sh file_path "reports/quality-review/round-01/work/drive.mjs" 0
    printf '# Desktop review\n' > "$target/reports/quality-review/round-01/desktop-review.md"
    printf 'console.log(1);\n' > "$target/reports/quality-review/round-01/work/drive.mjs"
    echo "\$ git status --porcelain --untracked-files=all -- reports" >> "$log"
    git -C "$target" status --porcelain --untracked-files=all -- reports >> "$log" 2>&1
    expect "git lists the report, and neither the working file nor the marker" "$(grep -q '^?? reports/quality-review/round-01/desktop-review.md' "$log" && ! grep -q -e '^?? .*work/' -e '^?? .*TESTING-LOCK' "$log" && echo 0 || echo 1)"
    run env CLAUDE_PROJECT_DIR="$target" "$target/.claude/hooks/tester-lock.sh" on 2
    expect "a second on is refused and leaves the marker on round-01" "$([ "$?" = 1 ] && [ "$(cat "$target/reports/quality-review/TESTING-LOCK")" = "round-01" ] && echo 0 || echo 1)"
    run env CLAUDE_PROJECT_DIR="$target" "$target/.claude/hooks/resume-status.sh"
    expect "the session-start hook says a tester write lock is active and names the marker" "$(grep -q 'tester write lock is active: reports/quality-review/TESTING-LOCK' "$log" && echo 0 || echo 1)"
    run env CLAUDE_PROJECT_DIR="$target" "$target/.claude/hooks/tester-lock.sh" off
    expect "tester-lock.sh off exits 0, removes the marker and keeps the working file" "$([ "$?" = 0 ] && [ ! -e "$target/reports/quality-review/TESTING-LOCK" ] && [ -f "$target/reports/quality-review/round-01/work/drive.mjs" ] && echo 0 || echo 1)"
    hook tester-write-lock.sh file_path "src/app.tsx" 0
    python3 -c 'import json,sys; s=json.load(open(sys.argv[1])); sys.exit(0 if sum("tester-write-lock.sh" in h.get("command","") and "Write" in g.get("matcher","") for g in s["hooks"]["PreToolUse"] for h in g["hooks"]) == 1 else 1)' "$target/.claude/settings.json"
    expect "the tester lock hook is registered for Edit/Write exactly once in the installed settings.json" "$?"
    cp "$target/.claude/settings.json" "$evidence/settings.json"
    ;;
esac

(cd "$target" && find . -path ./.git -prune -o -type f -print | sort) > "$evidence/tree.txt"

if [ "$failed" = 0 ]; then echo "RESULT: all expectations held" >> "$log"; else echo "RESULT: an expectation FAILED" >> "$log"; fi
echo "Evidence: $evidence"
grep -E "^(PASS|FAIL|RESULT)" "$log"
exit "$failed"
