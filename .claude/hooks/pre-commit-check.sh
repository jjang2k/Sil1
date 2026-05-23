#!/bin/bash
# Claude Code PreToolUse hook
# Bash 도구로 `git commit`이 실행되기 전에 lint/build/test를 수행한다.
# 단일 HTML 프로젝트라 build는 no-op, test도 no-op.
# lint: html-validate (HTML 구조) + node --check (인라인 JS 문법)

set -u

INPUT=$(cat)
TOOL_NAME=$(printf '%s' "$INPUT" | /usr/bin/python3 -c 'import sys,json;d=json.load(sys.stdin);print(d.get("tool_name",""))' 2>/dev/null || echo "")
COMMAND=$(printf '%s' "$INPUT" | /usr/bin/python3 -c 'import sys,json;d=json.load(sys.stdin);print(d.get("tool_input",{}).get("command",""))' 2>/dev/null || echo "")

# Bash가 아니거나 git commit이 아니면 통과
if [ "$TOOL_NAME" != "Bash" ]; then
  exit 0
fi
if ! printf '%s' "$COMMAND" | grep -qE '(^|[[:space:]]|;|&&|\|\|)git[[:space:]]+commit([[:space:]]|$)'; then
  exit 0
fi

PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$(pwd)}"
cd "$PROJECT_DIR" || { echo "❌ pre-commit: cannot cd to $PROJECT_DIR" >&2; exit 2; }

# stderr 출력을 결과 파일에도 함께 기록 → commit 후 cat /tmp/claude-hook-last-run.log 로 확인
LOG_FILE="/tmp/claude-hook-last-run.log"
: > "$LOG_FILE"
exec 2> >(tee -a "$LOG_FILE" >&2)

echo "🔍 Pre-commit checks running in $PROJECT_DIR" >&2

# 변경 대상 HTML 파일 찾기 (스테이지된 + 워킹트리, 단순화)
HTML_FILES=$(ls *.html 2>/dev/null)
if [ -z "$HTML_FILES" ]; then
  echo "ℹ️  HTML 파일이 없어 lint/build/test 건너뜀" >&2
  exit 0
fi

FAILED=0

# 1) Lint: html-validate
echo "→ [lint] html-validate" >&2
if ! command -v npx >/dev/null 2>&1; then
  echo "⚠️  npx 미설치 — html-validate 건너뜀" >&2
else
  for f in $HTML_FILES; do
    if ! npx --yes html-validate "$f" >&2; then
      echo "❌ html-validate 실패: $f" >&2
      FAILED=1
    fi
  done
fi

# 2) Lint: 인라인 JS 문법 체크 (node --check)
echo "→ [lint] inline JS syntax (node --check)" >&2
if ! command -v node >/dev/null 2>&1; then
  echo "⚠️  node 미설치 — JS 문법 체크 건너뜀" >&2
else
  TMP_JS="${TMPDIR:-/tmp}/pre-commit-js-$$.js"
  trap 'rm -f "$TMP_JS"' EXIT
  for f in $HTML_FILES; do
    /usr/bin/python3 - "$f" >"$TMP_JS" <<'PY'
import re, sys
html = open(sys.argv[1], encoding="utf-8").read()
blocks = re.findall(r"<script\b[^>]*>(.*?)</script>", html, re.DOTALL | re.IGNORECASE)
print("\n;\n".join(blocks))
PY
    if [ -s "$TMP_JS" ]; then
      if ! node --check "$TMP_JS" >&2; then
        echo "❌ JS 문법 오류: $f" >&2
        FAILED=1
      fi
    fi
  done
fi

# 3) Build: 단일 HTML이라 no-op
echo "→ [build] no-op (단일 HTML, 빌드 단계 없음)" >&2

# 4) Test: 자동 테스트 스위트 없음
echo "→ [test] no-op (테스트 스위트 미구성)" >&2

if [ "$FAILED" -ne 0 ]; then
  cat >&2 <<EOF
❌ Pre-commit 검사 실패. 위 오류를 수정한 뒤 다시 시도하세요.
   (필요 시 이 검사를 우회해야 할 명확한 이유가 있을 때만 사용자가 명시적으로 요청해야 합니다.)
EOF
  exit 2  # exit 2: Claude에게 차단 사실을 stderr와 함께 전달
fi

echo "✅ Pre-commit 검사 통과" >&2
exit 0
