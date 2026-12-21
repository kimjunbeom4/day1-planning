[← 첫 화면](./) · [AI 기능 명세](AI_별자리이야기.html) · [참고 자료 모음](AI_별자리이야기_참고자료.html) · [화면 목록](화면목록.html) · [앱 시제품](app/)

# 오름 별자리 — AI 자리 파일 지도 (별자리 이야기)

> - **만든 날**: 2026-12-17. [AI 기능 명세](AI_별자리이야기.html)에서 정한 '별자리 이야기'에 AI가 들어올 자리를 만들었어요.
> - **지금 상태: 연결 안 함.** 그래서 앱 시제품은 늘 **기본 이야기**(정해 둔 틀에 가족 기록을 끼운 것)를 보여 줘요.
> - 연결하려면 중계 서버를 하나 만들고 `config.js` 두 줄만 바꾸면 돼요 (아래 5번).

## 1. 한눈에 보기 — 파일과 하는 일

모든 파일은 `docs/app/` 안에 있어요.

```
docs/app/
├─ index.html ················ 앱 화면. 별자리를 다 채우면 이야기 화면을 열고, 결과를 그려요
├─ config.js ················· ⚙ AI 연결 설정 한 곳. 지금 enabled: false (연결 안 함)
├─ story-ai.js ··············· 🧩 AI 자리 ①. 별자리 이야기: 요청 → 보내기 → 검사 → 실패하면 "기본 이야기로" 신호
├─ pick-ai.js ················ 🧩 AI 자리 ②. 오늘의 오름 고르기: 반짝이 추천 한마디. 실패하면 규칙 추천 1순위
├─ data/
│   └─ story-sources.json ···· 📚 재료. 할망 이야기 대목, 오름 메모, 다음 별자리, 말투, 쓰지 않는 표현
└─ prompts/
    └─ system-prompt.md ······ 📜 고정 지시. 세 기능(별자리 이야기, 오름 고르기, 길잡이 대화창)의 역할·규칙·말투·답 형식이 feature 표시로 나뉘어 있어요 (서버가 매번 붙여요)
```

| 파일 | 하는 일 | 누가 고치나요 | 자주 바뀌나요 |
|---|---|---|---|
| `config.js` | 연결 스위치, 서버 주소, 모델 이름, 기다리는 시간, 다시 묻는 횟수, 다른 파일 위치 | 개발 | 연결할 때 한 번 |
| `prompts/system-prompt.md` | AI가 맡을 역할(반짝이), 재료 안에서만 답하기, 말투, 짜임, 답 형식, 못 만들 때 답. `<!-- feature: constellation_story -->`와 `<!-- feature: today_oreum_pick -->` 두 부분 | 기획팀 | 이야기·추천 품질을 다듬을 때 |
| `pick-ai.js` | 고르기 결과로 요청 만들기 → 보내기 → 검사 7가지 → 실패하면 규칙 추천 1순위 | 개발 | 답 형식을 바꿀 때 |
| `data/pick-sources.json` | 고르기 추천 재료: 말투, 화면 문구, AI 규칙, 금지어, 초안 P1~P24 | 기획팀 | 감수가 끝날 때 |
| `data/chat-sources.json` | 대화(오늘 일정 길잡이) 일반 안내 27개: 준비물, 에티켓, 앱 사용법 (18개 확인 필요) | 기획팀 | 감수가 끝날 때 |
| `chat.js` | 길잡이 대화창: 안전 낱말 → (AI 연결이 있고 검사 6가지를 통과하면 AI 답) → 아니면 규칙 답 (고르기 결과 → 일반 안내 → 모르면 '저장된 정보에는 없어요'). 질문 버튼으로 이어져요 | 개발 | AI 연결·검사 규칙을 바꿀 때 |
| `data/story-sources.json` | 이야기에 쓸 재료. 지금은 **감수 전 초안**이라 모두 `"status": "확인 필요"` | 기획팀 + 민속학자 감수 | 별자리가 늘 때, 감수가 끝날 때 |
| `story-ai.js` | 요청 모양 만들기, 서버에 보내기(시간 제한), 답 검사, 결과를 한 가지 모양으로 돌려주기 | 개발 | 거의 안 바뀜 |
| `index.html` | 가족 기록 모으기(`storyRecord`), 기다리는 화면, AI 이야기 또는 **기본 이야기** 그리기 | 개발 | 화면을 바꿀 때 |

## 2. 그림 — 이야기가 만들어지는 길

```
  ── 앱 (브라우저 · GitHub Pages) ──────────────────────────

  [마지막 별이 켜짐]
        │
        ▼
  index.html · storyRecord()      가족 기록을 모아요
        │
        ▼
  story-ai.js  ◀── config.js                 연결할까? 어디로?
        │      ◀── data/story-sources.json   재료
        │
  config.js 의 enabled 는?
        ├─ 아니요 (지금) ─────────────────────▶ ★ 기본 이야기
        │
        └─ 예
            │
  ── 서버 (아직 없음) ──────────────────────────────────────
            ▼
       우리 중계 서버
         + prompts/system-prompt.md   고정 지시
         + API 키                      서버에만 둬요
            │
            ▼
       Claude API
            │ 답 (JSON)
  ── 다시 앱 ───────────────────────────────────────────────
            ▼
       story-ai.js 검사
         ├─ 통과 ──────────────────────────────▶ ★ AI 이야기 (부모용 · 아이용)
         └─ 불통과 2번 · 시간 초과 · 서버 오류
            · AI가 cannot_answer ─────────────▶ ★ 기본 이야기
```

**어떤 경우에도 이야기 화면은 열려요.** AI가 없거나 실패하면 기본 이야기가 나오고, 화면 아래 한 줄로 알려 줘요.

| 상황 | 화면 아래 한 줄 |
|---|---|
| AI 이야기 (재료 감수 전 · 지금) | AI가 아직 감수 전인 재료(시험용 초안)와 우리 가족 기록으로 만든 시험용 이야기예요. 재료 자체는 사실과 다를 수 있어요. + 쓴 재료 |
| AI 이야기 (`story-sources.json`의 재료가 모두 `"status": "감수"`일 때) | AI가 감수받은 설문대할망 이야기와 우리 가족 기록으로 만든 이야기예요. + 쓴 재료 |
| 연결 안 함 (지금) | 지금은 AI를 연결하지 않아서 기본 이야기를 보여 드려요. |
| 실패 | AI 이야기를 만들지 못해서 기본 이야기를 보여 드려요. |

## 3. AI에게 보내는 요청

앱 → 중계 서버. **사용자가 고른 것**(읽는 사람은 두 버전을 모두 만들어서 화면에서 고름)과 **앱이 모은 가족 기록**, **재료**가 들어가요. 고정 지시는 앱이 보내지 않아요.

```json
{
  "feature": "constellation_story",
  "formatVersion": 1,
  "model": "claude-opus-5-5",
  "input": {
    "family_record": {
      "constellation": { "id": "east-field", "name": "동쪽 들판 별자리" },
      "oreums": [
        { "order": 1, "id": "sonji",    "name": "손지오름",   "day": "그저께" },
        { "order": 2, "id": "yongnuni", "name": "용눈이오름", "day": "어제" },
        { "order": 3, "id": "baekyak",  "name": "백약이오름", "day": "오늘 오전" },
        { "order": 4, "id": "abu",      "name": "아부오름",   "day": "오늘" }
      ],
      "last_day": { "weather": "after", "star_method": "gps", "postponed": "afternoon" }
    },
    "readers": ["parent", "kid"],
    "materials": "… data/story-sources.json 내용 그대로 …"
  }
}
```

| 칸 | 값 | 어디서 |
|---|---|---|
| `last_day.weather` | `sun` 맑음 · `after` 비 그친 뒤 · `rain` 비 | 체험 설정의 날씨 → 마지막 별 켤 때 저장 |
| `last_day.star_method` | `gps` · `qr` | 걷다가 QR 코드로 켰는지 |
| `last_day.postponed` | `null` · `afternoon` · `tomorrow` | 첫 화면에서 미룬 적 (이번에 새로 넘겨요) |
| 보내지 않는 것 | 아이 이름, 사진, 위치 좌표, 연락처 | — |

시제품 오른쪽 체험 설정의 **[AI 연결: 연결 안 함]**을 펼치면, 이야기를 열 때 실제로 만들어진 요청을 볼 수 있어요.

## 4. AI에게 받는 답

AI는 JSON 하나만 돌려줘요 (형식은 `prompts/system-prompt.md`에 적혀 있어요).

```json
{
  "title": "25자 안의 제목",
  "opening": "lastday",
  "parent": { "paragraphs": ["옛이야기", "우리 오름", "우리 가족의 날"], "banjjak": "반짝이 한마디 (존댓말)", "more": "더 알아보기 한 줄 (없으면 \"\")" },
  "kid":    { "paragraphs": ["…", "…", "…"], "banjjak": "반짝이 한마디 (반말)", "question": "네 오름 중에 어디가 제일 동글동글했어?" },
  "next": "바다로 가는 다리 — 할망이 육지까지 다리를 놓으려던 이야기가 기다려요. 다음 여행에 이어서 채워요.",
  "sources": ["H1", "oreums.abu"]
}
```

못 만들 때: `{ "cannot_answer": true, "reason": "…" }` → 바로 기본 이야기.

**story-ai.js가 하는 검사** (하나라도 걸리면 한 번 다시 묻고, 또 걸리면 기본 이야기)

| 검사 | 기준 |
|---|---|
| 모양 | 제목·두 버전·문단 2~4개·반짝이 한마디가 있는지, 문단에 HTML이 없는지 |
| 제목 길이 | 25자 안 |
| 시작 방식 | `opening`이 `old`(옛이야기로) · `banjjak`(반짝이 소개로) · `lastday`(마지막 날 장면으로) 중 하나인지 |
| 끝에 말 걸기 | 아이 질문 `kid.question`이 5~60자이고 물음표로 끝나는지 · 부모 `parent.more`가 120자 안인지 (없으면 "") |
| 본문 길이 (공백 포함 글자) | 부모용 360~600자, 아이용 225~400자 (명세 범위에서 짧은 쪽만 10% 넉넉하게) |
| 오름 이름 | 오른 오름이 **모두, 순서대로** 나오는지 (두 버전 다) |
| 쓰지 않는 표현 | `story-sources.json`의 `forbidden` 낱말이 없는지 (질문·더 알아보기 포함) |
| 같은 말 되풀이 | 한 버전(문단 + 반짝이 한마디) 안에 같은 말 덩어리(띄어쓰기 포함 14자 이상)가 두 번 나오지 않는지 |
| 다음 별자리 | 재료의 다음 별자리 이름이 들어 있는지 |

서버 연결이 안 되거나 8초가 넘으면 다시 묻지 않고 바로 기본 이야기를 보여 줘요. 화면에 넣을 때는 AI 글을 그대로 HTML로 넣지 않고 글자로만 넣어요.

## 5. 연결하려면 (나중에 할 일)

1. **중계 서버 만들기.** 브라우저에 API 키를 둘 수 없어서 꼭 필요해요. 서버가 하는 일:
   - 앱 요청의 `input`을 받아요.
   - `prompts/system-prompt.md`에서 요청의 `feature`와 같은 `<!-- feature: … -->` 표시 아래부터 다음 표시 전까지를 **고정 지시(system)**로 붙여요.
   - Claude API(Messages API)에 공식 SDK로 보내요. 모델은 `claude-opus-5-5`, 답은 JSON 모양으로 고정(structured outputs)해요.
   - 받은 JSON을 앱에 그대로 돌려줘요. 우리 사이트 주소에서 온 요청만 받아요.
2. **`config.js` 바꾸기.** `endpoint`에 서버 주소, `enabled: true`.
3. **감수 받기.** `story-sources.json`의 `"확인 필요"` 재료를 민속학자 감수 뒤 고치고 `"감수"`로 바꿔요 ([참고 자료 모음](AI_별자리이야기_참고자료.html) 확인 목록).
4. **시험하기.** 참고 자료 H27의 가상 가족 3팀 기록으로 이야기를 만들어 기획팀과 함께 읽어요.

## 6. 고칠 때 어디를 보나요

| 바꾸고 싶은 것 | 고칠 파일 |
|---|---|
| AI를 켜고 끄기, 서버 주소, 기다리는 시간 | `docs/app/config.js` |
| 말투, 규칙, 이야기 짜임, 답 형식, 이야기를 풍부하게 하는 규칙(시작 고르기 · 오름마다 한 가지 · 끝에 말 걸기) | `docs/app/prompts/system-prompt.md` (형식을 바꾸면 `story-ai.js` 검사도 같이) |
| 할망 이야기 대목, 오름 메모, 다음 별자리, 쓰지 않는 표현 | `docs/app/data/story-sources.json` |
| 검사 기준(길이 등) | `docs/app/story-ai.js`의 `check()` |
| 기본 이야기 문장, 화면 모양 | `docs/app/index.html`의 `rStory()`, `lastDay()` |

## 7. 내 컴퓨터에서 AI 답 시험하기 (테스트 서버)

진짜 Claude API 대신 **Claude Code의 하위 에이전트**가 AI 역할을 맡아요. API 키는 쓰지 않아요.

```
 브라우저  http://127.0.0.1:8765/app/?ai=local
    │  ?ai=local 이면 config.js가 테스트 연결로 바꿔요 (공개 사이트에서는 늘 '연결 안 함')
    │  POST /api/story  (가족 기록 + 재료)
    ▼
 tools/ai-test-server/server.ps1     ── 요청을 queue/req-<id>.json 으로 저장하고 답을 기다려요 (최대 5분)
    │
    ▼
 tools/ai-test-server/wait-request.ps1
    │  prompts/system-prompt.md 의 feature 부분 ──▶ [SYSTEM]
    │  요청의 input                         ──▶ [USER]
    │  둘을 합쳐 queue/work-<id>.txt 로 만들어요 (진짜 서버가 AI에 보낼 모양)
    ▼
 하위 에이전트 (AI 역할)
    │  [SYSTEM]을 지시로 받아 반짝이 말투로, 재료 안에서만 이야기를 써요
    │  queue/draft-<id>.json 에 저장
    ▼
 tools/ai-test-server/validate.ps1   ── 앱과 같은 검사. 통과하면 queue/res-<id>.json
    │
    ▼
 server.ps1 → 브라우저 → story-ai.js 검사 → AI 이야기 (기다리는 동안은 로딩 표시와 지난 시간)
```

| 파일 | 하는 일 |
|---|---|
| `tools/ai-test-server/server.ps1` | `docs/`를 보여 주고, `/api/story` 요청을 줄 세워 하위 에이전트의 답을 돌려줘요. 내 컴퓨터(127.0.0.1)에서만 열려요 |
| `tools/ai-test-server/wait-request.ps1` | 하위 에이전트가 다음 요청을 기다릴 때 써요. 시스템 프롬프트와 사용자 입력을 합쳐 줘요 |
| `tools/ai-test-server/validate.ps1` | 하위 에이전트가 답을 보내기 전에 검사해요 (`story-ai.js`의 `check()`와 같은 기준) |
| `tools/ai-test-server/validate-pick.ps1` | 오름 고르기 반짝이 추천 답을 보내기 전에 검사해요 (`pick-ai.js`의 `check()`와 같은 기준). 테스트 서버 주소는 `/api/pick` |
| `tools/ai-test-server/queue/` | 주고받은 파일. 가족 기록이 들어 있어서 GitHub에 올리지 않아요 (`.gitignore`) |

**시험하는 법**: 테스트 서버를 열고 하위 에이전트를 띄운 뒤, 위 주소에서 체험 설정의 날씨·위치를 바꾸고 **[다 채우고 이야기 열기]**를 눌러요. 답은 1~3분쯤 걸려요. 하위 에이전트는 2분 30초씩 요청을 기다리고, 약 25분 동안 요청이 없으면 스스로 끝나요. 다시 시험하려면 Claude에게 "AI 테스트 서버 다시 켜 줘"라고 말해요.