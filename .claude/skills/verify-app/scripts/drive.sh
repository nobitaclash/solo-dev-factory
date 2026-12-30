#!/usr/bin/env bash
# Drive one feature of solo-dev-factory in a throwaway repo and capture evidence.
#   drive.sh install | install-merge | push-guard | test-lock
set -uo pipefail

feature="${1:-}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
stamp="$(date +%Y%m%d-%H%M%S)"
evidence="$root/verify-evidence/$feature-$stamp"
target="$(mktemp -d)"
trap 'rm -r "$target"' EXIT
failed=0

case "$feature" in
  install|install-merge|push-guard|test-lock) ;;
  *) echo "Usage: drive.sh install | install-merge | push-guard | test-lock" >&2; exit 64 ;;
esac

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

run "$root/install.sh" "$target"
expect "installer exits 0" "$?"

case "$feature" in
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
    hook protect-acceptance-tests.sh file_path "tests/acceptance/login.spec.ts" 2
    hook protect-acceptance-tests.sh file_path "src/login.ts" 0
    mkdir -p "$target/product"
    printf '# Product state\n\nacceptance_dir: e2e/ac\n' > "$target/product/STATE.md"
    echo "# product/STATE.md now sets acceptance_dir: e2e/ac" >> "$log"
    hook protect-acceptance-tests.sh file_path "e2e/ac/login.spec.ts" 2
    hook protect-acceptance-tests.sh file_path "tests/acceptance/login.spec.ts" 0
    ;;
esac

(cd "$target" && find . -path ./.git -prune -o -type f -print | sort) > "$evidence/tree.txt"

if [ "$failed" = 0 ]; then echo "RESULT: all expectations held" >> "$log"; else echo "RESULT: an expectation FAILED" >> "$log"; fi
echo "Evidence: $evidence"
grep -E "^(PASS|FAIL|RESULT)" "$log"
exit "$failed"
