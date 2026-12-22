/* ==========================================================
   오름 별자리 — AI 연결 설정 (이 파일 한 곳에서만 바꿔요)
   ----------------------------------------------------------
   지금 상태: 연결 안 함 (enabled: false)
   → 별자리 이야기는 정해 둔 틀에 가족 기록을 끼운 '기본 이야기'로 나와요.

   연결하는 방법 (나중에)
   1. 우리 서버(중계 서버)를 하나 만들어요. 서버가 prompts/system-prompt.md를
      고정 지시로 붙이고, Claude API에 요청을 보내요.
   2. 아래 endpoint에 그 서버 주소를 넣고 enabled를 true로 바꿔요.

   ⚠ API 키는 절대 이 파일에 넣지 않아요.
     이 사이트는 누구나 소스를 볼 수 있는 정적 사이트라서, 키는 서버에만 둬요.
   ========================================================== */
window.AI_CONFIG = {
  // 연결 스위치. false = 연결 안 함 (지금)
  enabled: false,

  // 우리 중계 서버 주소. 예: "https://api.example.com/story"
  // 비어 있으면 enabled가 true여도 연결하지 않아요.
  endpoint: "",

  // 서버에 알려 줄 모델 이름 (실제로 고르는 건 서버예요)
  model: "claude-opus-5-5",

  // 기다리는 최대 시간(밀리초). 넘으면 기본 이야기로 바꿔요.
  timeoutMs: 8000,

  // 답이 검사에 걸리면 다시 요청하는 횟수
  retries: 1,

  // 이야기 재료(감수 자료) 파일 — 앱이 읽어서 요청에 넣어요
  sourcesPath: "data/story-sources.json",

  // 고정 지시(시스템 프롬프트) 파일 — 서버가 읽어서 붙여요 (앱은 보내지 않아요)
  promptPath: "prompts/system-prompt.md",

  // 요청·응답 모양의 판 번호. 모양을 바꾸면 서버와 함께 올려요.
  formatVersion: 1,

  /* --- 오늘의 오름 고르기: 반짝이 추천 한마디 (pick-ai.js) ---
     지금 상태: 연결 안 함 → 결과 화면은 규칙 추천(pick.js)의 1순위와 '이유 한 줄'을 보여 줘요.
     고정 지시는 위 promptPath 파일의 'today_oreum_pick' 부분을 서버가 붙여요. */
  pick: {
    enabled: false,                       // 연결 스위치. false = 연결 안 함 (지금)
    endpoint: "",                         // 우리 중계 서버 주소. 예: "https://api.example.com/pick"
    timeoutMs: 6000,                      // 결과 화면이라 이야기보다 짧게 기다려요
    retries: 1,                           // 답이 검사에 걸리면 다시 묻는 횟수
    sourcesPath: "data/pick-sources.json",// 말투·화면 문구·금지어 재료
    formatVersion: 1
  },

  /* --- 길잡이 대화창 챗봇 (chat.js) ---
     지금 상태: 연결 안 함 → 대화창은 규칙으로 답해요 (질문 버튼도 그대로 이어져요).
     연결하면: AI 답이 검사를 통과할 때만 AI 답을 보이고, 늦거나 검사에 걸리면 규칙 답을 대신 보여 줘요.
     안전 질문(입산 가능 여부·응급·안개)은 연결해도 AI를 거치지 않고 고정 문구만 보여요.
     고정 지시는 위 promptPath 파일의 'guide_chat' 부분을 서버가 붙여요. */
  chat: {
    enabled: false,                       // 연결 스위치. false = 연결 안 함 (지금)
    endpoint: "",                         // 우리 중계 서버 주소. 예: "https://api.example.com/chat"
    timeoutMs: 6000,                      // 대화는 빨라야 해서 짧게 기다려요
    retries: 0,                           // 대화는 다시 묻지 않고 바로 규칙 답으로 바꿔요
    formatVersion: 1
  }
};

/* ----------------------------------------------------------
   내 컴퓨터 테스트 (tools/ai-test-server)
   주소가 127.0.0.1 또는 localhost이고 끝에 ?ai=local 이 붙었을 때만 켜져요.
   예: http://127.0.0.1:8765/app/?ai=local
   GitHub Pages(공개 사이트)에서는 절대 켜지지 않아요 → 늘 '연결 안 함'.
   테스트 서버의 AI는 하위 에이전트가 맡아서 답이 1~3분 걸려요.
   ---------------------------------------------------------- */
(function(){
  var local = /^(127\.0\.0\.1|localhost)$/.test(location.hostname);
  if(local && /[?&]ai=local\b/.test(location.search)){
    var c = window.AI_CONFIG;
    c.enabled = true;
    c.endpoint = "/api/story";   // 테스트 서버의 이야기 주소
    c.timeoutMs = 300000;        // 5분까지 기다려요
    c.retries = 0;               // 에이전트가 미리 검사하니 다시 묻지 않아요
    c.localTest = true;
    // 오늘의 오름 고르기 — 반짝이 추천도 테스트 서버로
    c.pick.enabled = true;
    c.pick.endpoint = "/api/pick";
    c.pick.timeoutMs = 300000;   // 하위 에이전트가 답을 쓰는 1~3분을 기다려요
    c.pick.retries = 0;          // 에이전트가 validate-pick.ps1로 미리 검사해요
    c.pick.localTest = true;
    // 길잡이 대화창 챗봇도 테스트 서버로 (질문 한 번에 1~3분)
    c.chat.enabled = true;
    c.chat.endpoint = "/api/chat";
    c.chat.timeoutMs = 300000;   // 하위 에이전트가 답을 쓰는 시간을 기다려요
    c.chat.retries = 0;          // 에이전트가 validate-chat.ps1로 미리 검사해요
    c.chat.localTest = true;
  }
})();

/* ==========================================================
   Supabase (가입·로그인·기록·서비스 데이터)
   ----------------------------------------------------------
   ✔ 여기에는 '공개용 키(publishable)'만 넣어요. 공개용 키는 브라우저에 보여도 안전하게 만든 키이고,
     누가 무엇을 읽고 고칠 수 있는지는 DB의 접근 규칙(RLS, supabase/schema.sql)이 정해요.
   ⛔ 관리자용 키(service_role / sb_secret_…)는 이 파일을 포함해 어디에도 넣지 않아요.
   ★ 저장하는 것이 바뀌거나 AI를 연결하면 index.html의 rPrivacy()(개인정보 안내)도 같이 고쳐요.
   url 이나 publishableKey 가 비어 있으면 Supabase를 쓰지 않아요 → 로그인은 꺼지고, 오름은 data/oreums.json을 읽어요.
   ========================================================== */
window.SUPABASE_CONFIG = {
  url: "https://yytfccljqulinwrimuln.supabase.co",
  publishableKey: "sb_publishable_rvD8BBMF39vwKR7V8V4Z5A_sUsjnrfu"
};
