/* ==========================================================
   오름 별자리 — 별자리 이야기 AI 자리 (story-ai.js)
   ----------------------------------------------------------
   하는 일
   1. 요청 만들기  buildRequest(record)  : 가족 기록 + 읽는 사람 + 재료(data/story-sources.json)
   2. 보내기       generate(record)      : config.js가 '연결'일 때만 서버로 보내요
   3. 검사하기     check(story, record)  : 오름 이름·순서, 길이, 금지 표현, 형식
   4. 대신하기     실패하면 {ok:false}를 돌려줘요 → 화면이 기본 이야기를 보여 줘요

   이 파일은 화면을 직접 바꾸지 않아요. 결과만 돌려줘요.
   어떤 경우에도 예외를 밖으로 던지지 않아요 (이야기가 안 열리는 일은 없게).
   ========================================================== */
(function(){
"use strict";

var CFG = window.AI_CONFIG || { enabled:false };
var materials = null, materialsTried = null;

/* 재료 파일 읽기 (한 번만) */
function loadMaterials(){
  if(materialsTried) return materialsTried;
  materialsTried = fetch(CFG.sourcesPath || "data/story-sources.json", {cache:"no-cache"})
    .then(function(r){ if(!r.ok) throw new Error("HTTP "+r.status); return r.json(); })
    .then(function(j){ materials = j; return j; })
    .catch(function(){ materials = null; return null; });
  return materialsTried;
}

/* 1. 요청 만들기
   record = { constellation:{id,name}, oreums:[{order,id,name,day}], lastDay:{weather, starMethod, postponed} } */
function buildRequest(record, mats){
  return {
    feature: "constellation_story",
    formatVersion: CFG.formatVersion || 1,
    model: CFG.model,
    input: {
      family_record: {
        constellation: record.constellation,
        oreums: record.oreums,
        last_day: {
          weather: record.lastDay.weather,          // sun | after | rain
          star_method: record.lastDay.starMethod,   // gps | qr
          postponed: record.lastDay.postponed       // null | afternoon | tomorrow
        }
      },
      readers: ["parent", "kid"],
      materials: mats   // data/story-sources.json 그대로 (못 읽으면 null)
    }
    // system(고정 지시)은 보내지 않아요. 서버가 prompts/system-prompt.md를 붙여요.
  };
}

/* 3. 검사하기 — 통과하면 "" , 걸리면 이유 한 줄 */
function bodyLen(v){ return v.paragraphs.join(" ").replace(/\s+/g," ").trim().length; }   // 공백 포함 글자 수
function inOrder(text, names){
  var at = 0;
  for(var i=0;i<names.length;i++){ var p = text.indexOf(names[i], at); if(p<0) return false; at = p + names[i].length; }
  return true;
}
/* 같은 말 덩어리(띄어쓰기 포함 REPEAT_LEN자 이상)가 두 번 나오면 그 말을 돌려줘요. 없으면 "" */
var REPEAT_LEN = 14;
function repeated(text){
  var t = String(text).replace(/\s+/g," ");
  for(var i=0; i+REPEAT_LEN<=t.length; i++){
    var piece = t.substr(i, REPEAT_LEN);
    if(piece.trim().length < REPEAT_LEN) continue;            // 앞뒤 띄어쓰기만 다른 조각은 건너뛰어요
    if(t.indexOf(piece, i+REPEAT_LEN) >= 0) return piece.trim();
  }
  return "";
}

function check(s, record){
  if(!s || typeof s!=="object") return "JSON이 아니에요";
  if(s.cannot_answer) return "AI가 만들 수 없다고 했어요: "+(s.reason||"");
  if(typeof s.title!=="string" || !s.title || s.title.length>25) return "제목이 없거나 25자를 넘어요";
  if(["old","banjjak","lastday"].indexOf(s.opening)<0) return "시작 방식(opening)이 없거나 달라요";
  var names = record.oreums.map(function(o){ return o.name; });
  var LIM = { parent:[400,600], kid:[250,400] };
  for(var who in LIM){
    var v = s[who];
    if(!v || !Array.isArray(v.paragraphs) || v.paragraphs.length<2 || v.paragraphs.length>4 || typeof v.banjjak!=="string")
      return who+" 버전 모양이 달라요";
    if(v.paragraphs.some(function(p){ return typeof p!=="string" || /[<>]/.test(p); })) return who+" 문단에 글이 아닌 것이 있어요";
    var n = bodyLen(v);
    // 짧은 쪽은 10% 넉넉하게 봐요 (부모 360자, 아이 225자부터)
    if(n < LIM[who][0]*0.9 || n > LIM[who][1]) return who+" 본문 길이가 범위 밖이에요 ("+n+"자)";
    if(!inOrder(v.paragraphs.join(" "), names)) return who+" 버전에 오른 오름이 다 없거나 순서가 달라요";
    var rep = repeated(v.paragraphs.concat([v.banjjak]).join(" "));
    if(rep) return who+" 버전에 같은 말이 두 번 나와요: \""+rep+"\"";
  }
  // 끝에 말 걸기: 아이 질문은 꼭, 부모 '더 알아보기'는 없으면 ""
  var q = s.kid.question, more = s.parent.more;
  if(typeof q!=="string" || q.length<5 || q.length>60 || !/\?$/.test(q.trim()) || /[<>]/.test(q)) return "아이에게 묻는 질문이 없거나 모양이 달라요";
  if(typeof more!=="string" || more.length>120 || /[<>]/.test(more)) return "더 알아보기 모양이 달라요";
  var all = [s.title, s.parent.paragraphs.join(" "), s.parent.banjjak, more, s.kid.paragraphs.join(" "), s.kid.banjjak, q, s.next||""].join(" ");
  var bad = ((materials && materials.forbidden) || []).filter(function(w){ return all.indexOf(w)>=0; });
  if(bad.length) return "쓰지 않는 표현이 있어요: "+bad.join(", ");
  if(materials && materials.next && String(s.next||"").indexOf(materials.next.name)<0) return "다음 별자리 예고가 달라요";
  // 기록에 없는 날씨 변화 막기: '비 그침(after)'이 아닌 날에 날씨가 바뀐 말이 나오면 돌려보내요
  if(record.lastDay && record.lastDay.weather!=="after"){
    var turned = ["맑게 갠","날이 개","하늘이 갰","하늘이 개","비가 그치","비가 그쳤","구름이 걷"].filter(function(w){ return all.indexOf(w)>=0; });
    if(turned.length) return "기록에 없는 날씨 변화가 있어요: "+turned.join(", ");
  }
  return "";
}

/* 2. 보내기 (시간이 넘으면 멈춰요) */
function send(body){
  var ctl = ("AbortController" in window) ? new AbortController() : null;
  var timer = setTimeout(function(){ if(ctl) ctl.abort(); }, CFG.timeoutMs || 8000);
  return fetch(CFG.endpoint, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body),
    signal: ctl ? ctl.signal : undefined
  }).then(function(r){
    if(!r.ok) throw new Error("서버 응답 "+r.status);
    return r.json();
  }).finally(function(){ clearTimeout(timer); });
}

/* 전체 흐름. 늘 이 모양으로 끝나요:
   { ok:true,  story, request }                 → AI 이야기
   { ok:false, reason:"off"|"no-materials"|"failed", detail, request } → 기본 이야기 */
function generate(record){
  return loadMaterials().then(function(mats){
    var request = buildRequest(record, mats);
    if(!CFG.enabled || !CFG.endpoint) return { ok:false, reason:"off", detail:"config.js에서 연결 안 함", request:request };
    if(!mats) return { ok:false, reason:"no-materials", detail:"재료 파일을 못 읽었어요", request:request };
    var tries = 1 + Math.max(0, CFG.retries|0), lastWhy = "";
    function attempt(n){
      return send(request).then(function(story){
        var why = check(story, record);
        if(!why) return { ok:true, story:story, request:request };
        lastWhy = why;
        if(story && story.cannot_answer) throw new Error(why); // 다시 물어도 같아요
        if(n+1 < tries) return attempt(n+1);
        throw new Error(why);
      }, function(err){
        lastWhy = err && err.name==="AbortError" ? "너무 오래 걸렸어요" : String(err && err.message || err);
        throw new Error(lastWhy);   // 연결 문제는 다시 보내지 않고 바로 기본 이야기로
      });
    }
    return attempt(0).catch(function(){ return { ok:false, reason:"failed", detail:lastWhy, request:request }; });
  }).catch(function(e){
    return { ok:false, reason:"failed", detail:String(e && e.message || e), request:null };
  });
}

/* 재료가 모두 감수를 마쳤는지 (status가 전부 "감수"일 때만 true) — 화면 아래 안내 문구를 고를 때 써요 */
function reviewed(){
  if(!materials) return false;
  var items = (materials.myth || []).concat(Object.keys(materials.oreums || {}).map(function(k){ return materials.oreums[k]; }));
  return items.length > 0 && items.every(function(x){ return x && x.status === "감수"; });
}

window.StoryAI = { generate:generate, buildRequest:buildRequest, check:check, loadMaterials:loadMaterials, reviewed:reviewed, config:CFG };
})();
