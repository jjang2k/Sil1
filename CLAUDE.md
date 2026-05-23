# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## 프로젝트 개요

랜덤 식단 룰렛 MVP — "오늘 뭐 먹지?"를 해결하는 단일 HTML 웹 앱. 점심 메뉴 고민하는 직장인을 타겟으로 한 30분 타임박스 프로토타입.

핵심 제약:
- **단일 파일**: 모든 코드는 `index.html` 하나에 인라인. CSS/JS 분리 X, 빌드 도구 X, 외부 의존성 X.
- **백엔드 없음**: 상태는 전부 `localStorage` (키: `menu-roulette-v1`).
- **MVP 기준**: production-grade 추상화/테스트/타입 시스템을 도입하지 말 것. 30분 안에 데모 가능한 수준 유지가 우선.

## 실행 & 검증

```bash
# 실행: 브라우저에서 바로 열기 (서버 불필요)
open index.html

# Lint (Claude의 pre-commit 훅이 자동 호출하는 명령)
npx --yes html-validate index.html        # HTML 구조 검증 (.htmlvalidate.json 적용)
# 인라인 JS 문법 체크는 .claude/hooks/pre-commit-check.sh가 <script> 추출 후 `node --check` 수행
```

빌드/테스트 단계는 없음 (단일 HTML, 자동 테스트 스위트 미구성).

## 아키텍처

### 상태 모델 (`localStorage["menu-roulette-v1"]`)

```js
{
  menus:   [{ id, name, category: "한식"|"일식"|"양식" }, ...],
  recent:  [{ id, name, ts }, ...],   // 최신순, 최대 50개
  settings: {
    categories: { 한식: bool, 일식: bool, 양식: bool },
    excludeRecentN: 0..10
  }
}
```

`loadState()`가 빈 storage일 때 `SAMPLE_MENUS`로 시드. 모든 mutation은 직접 `state`를 수정하고 `saveState()`를 호출 — 불변성/리듀서 없음.

### 룰렛 회전 로직 (index.html, `spin()` 함수)

- 후보 = `state.menus` → 카테고리 필터 + 최근 N개 제외
- SVG `<path>`로 N개 섹터 그림 (`describeSector()`), 카테고리별 색상 채움
- 회전: `currentRotation`을 누적하면서 `360 * 5 + (360 - winnerCenter) + jitter`만큼 더함. **`currentRotation`을 0으로 리셋하면 시각적으로 거꾸로 도는 현상이 생기므로 누적 유지가 중요**.
- `transitionend` 이벤트로 결과 표시 → `lastResult` 저장 → 사용자가 [먹었어요] 클릭 시에만 `recent`에 push.

### 렌더링 함수

`renderWheel()` / `renderMenuGroups()` / `renderRecent()` 세 함수가 각자 담당 영역을 통째로 다시 그림. state 변경 후 관련 render 함수를 직접 호출하는 단순 구조 (가상 DOM 없음).

## 프로젝트 단위 Claude 설정 (`.claude/`)

이 저장소는 자체 스킬·에이전트·훅을 가지고 있다:

- **`.claude/skills/code-review/SKILL.md`** — MVP 코드 리뷰 체크리스트 (6개 카테고리, 심각도 🔴/🟡/🔵, 결과 포맷). 사용자가 "리뷰", "검증", "이거 괜찮은지" 등을 요청하면 이 스킬을 따른다.
- **`.claude/agents/code-reviewer.md`** — 서브 에이전트. `Agent(subagent_type: "code-reviewer", ...)`로 호출. 시작 시 위 스킬 파일을 Read해서 그 형식에 맞춰 리뷰.
- **`.claude/hooks/pre-commit-check.sh`** + **`.claude/settings.json`** — PreToolUse 훅. Claude가 `Bash` 도구로 `git commit ...`을 실행하려 하면 자동 트리거 → html-validate + 인라인 JS 문법 체크 수행. 실패 시 exit 2로 차단. 단일 HTML 프로젝트라 build/test는 의도적으로 no-op.

훅 스크립트는 `tool_input.command`를 정규식으로 검사해서 `git commit`이 포함된 경우에만 검사를 돌림. 다른 Bash 명령은 통과.

## 작업 시 유의사항

- **추상화 도입 금지**: 함수 분리, 모듈 분리, 빌드 도구 도입 같은 변경을 자발적으로 하지 말 것. MVP 형태(단일 파일/인라인) 유지가 명시적 요구사항.
- **카테고리 색상 상수**: 한식 `#E74C3C` / 일식 `#3498DB` / 양식 `#F39C12`. CSS와 JS(`CAT_COLORS`)에 중복되어 있으므로 변경 시 둘 다 수정.
- **메뉴 삭제 시 `state.recent`에 남은 stale id**: 현재 코드는 정리하지 않는다. "최근 N개 제외" 필터는 id 비교라서, 삭제된 메뉴의 id가 recent에 있어도 필터에 영향은 없다(이미 menus에 없으므로 후보 자체가 아님). 다만 recent UI에는 표시되므로, 향후 메뉴 삭제 시 recent도 함께 cleanup할지 결정 필요.
- **html-validate 규칙 완화**: `.htmlvalidate.json`에서 `no-implicit-button-type`, `no-inline-style`, `void-style`을 off. MVP에는 과한 경고라 의도적으로 끔.
