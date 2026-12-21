/* 오늘 일정 길잡이 — 대화 시안 (챗봇: 받은 정보 안에서만 답해요)
   - answer()  : 규칙으로 답해요 (AI 연결이 없어도 늘 동작해요). 방금 나온 고르기 결과와 오름 정보, 일반 안내만 써요.
   - ask()     : config.js의 chat이 '연결'이면 AI 답을 받아 검사 6가지를 통과할 때만 보여 주고, 아니면 answer()의 규칙 답을 보여 줘요.
   - 안전 질문은 연결해도 AI를 거치지 않아요.
   - 흐름: 안전 질문이면 고정 문구 → 질문 종류 찾기 → 정보에 있으면 답하기 → 없으면 모른다고 하기
   - 나중에 AI를 붙일 때도 이 파일의 safety·unknown 길은 그대로 AI를 거치지 않아요.
   - 날씨·비 그치는 시각 같은 숫자는 만들어 말하지 않아요. */
(function(){
var SUGGEST = ["왜 1순위예요?", "2순위는 뭐가 달라요?", "비 오면 괜찮아요?", "화장실이랑 주차는요?"];
var SUGGEST_NOFIT = ["우비 챙겨요?", "아이가 힘들어해요", "해 지기 전에 내려와야 해요?", "정보가 정확해요?"];

var SAFETY = /입산|통제|출입|폐쇄|닫혀|닫힌|응급|119|다쳤|다치|다쳐|다친|구조|길을 잃|실종|번개|낙뢰|태풍|뱀|벌에/;
var SAFE_TEXT = "이 질문은 제가 대신 답하면 위험해요. 오늘 갈 수 있는지, 다치거나 길을 잃었을 때는 현장 안내판과 관리 기관에서 확인해 주세요. 급하면 119에 전화해요.";
var UNKNOWN_TEXT = "저장된 정보에는 없어요. 입력을 바꿔 다시 골라 보거나, 현장 안내판에서 확인해 주세요.";

/* 일반 안내 27개 (data/chat-sources.json). 못 불러와도 오름 정보 답은 그대로 돼요 */
var GUIDE = [];
function loadGuide(){
  return fetch("data/chat-sources.json").then(function(r){ if(!r.ok) throw new Error(r.status); return r.json(); })
    .then(function(j){ GUIDE = j.items || []; }).catch(function(){ GUIDE = []; });
}
function guideHit(q){
  var best=null, bs=0;
  GUIDE.forEach(function(g){ var n=0; g.keys.forEach(function(k){ if(q.indexOf(k)>-1) n+=k.length>1?2:1; }); if(n>bs){ bs=n; best=g; } });
  return bs>=2 ? best : null;
}
function guideAns(g){
  return {kind:g.safety?"safety":"ok", text:g.answer, basis: g.status==="확인 필요" ? "일반 안내(AI 초안) · 확인 필요" : "앱 시제품 기준"};
}
function pickNamed(q, R){
  for(var i=0;i<R.picks.length;i++){ if(q.indexOf(R.picks[i].o.name.replace("오름",""))>-1) return R.picks[i]; }
  return null;
}
function plus(p){ return p.hits.filter(function(h){ return h.points>0; }).map(function(h){ return h.text; }); }
function minus(p){ return p.hits.filter(function(h){ return h.points<0; }).map(function(h){ return h.text; }); }
function or(v, none){ return v ? v : none; }
function list(a){ return a.join(" · "); }
function only(a, b){ return a.filter(function(x){ return b.indexOf(x)<0; }); }

function answer(q, R){
  q = String(q||"").trim();
  if(!q) return null;
  if(SAFETY.test(q)) return {kind:"safety", text:SAFE_TEXT, basis:"안전 질문은 정해진 문구로만 안내해요"};
  var gs = guideHit(q); if(gs && gs.safety) return guideAns(gs);
  if(!gs && /일정|계획|스케줄|짜 ?줘|짜 ?주|코스 ?(좀 )?(만들|짜)/.test(q))
    return {kind:"unknown", text:"계획을 짜 드리는 일은 못 해요. 저장된 정보로는 왕복 시간, 주차·화장실, 비 올 때 점수 같은 것만 알려 드릴 수 있어요.", basis:"챗봇은 저장된 정보 안에서만 답해요"};
  var DATA = window.OreumPick && OreumPick.data && OreumPick.data(), inPicks = (R && R.picks || []).map(function(p){ return p.o.name; });
  var qRest = inPicks.reduce(function(t,n){ return t.split(n).join(" ").split(n.replace(/오름$/,"")).join(" "); }, q);
  var outside = ((DATA && DATA.oreums) || []).filter(function(o){ return inPicks.indexOf(o.name)<0 && qRest.indexOf(o.name.replace(/오름$/,""))>-1 && o.name.replace(/오름$/,"").length>1; })[0];
  if(outside && !gs) return {kind:"unknown", text:outside.name+"은 이번 고르기 결과에 없어서 답할 수 없어요. 입력을 바꿔 다시 고르거나, 현장 안내판에서 확인해 주세요.", basis:""};
  if(R && R.picks && !R.picks.length){
    if(gs) return guideAns(gs);
    return {kind:"unknown", text:"이번 입력에는 맞는 오름이 없었어요. 오름 이야기는 어려워서, 입력을 바꿔 다시 골라 주세요. 준비물이나 안전은 물어봐 주세요.", basis:"고르기 결과: 맞는 오름 0곳"};
  }
  if(!R || !R.picks || !R.picks.length){
    if(gs) return guideAns(gs);
    return {kind:"unknown", text:"아직 고른 결과가 없어서 오름 이야기는 어려워요. 준비물이나 안전은 물어봐 주세요. 오름은 '맞게 고르기'에서 먼저 골라 볼 수 있어요.", basis:""};
  }
  var P = R.picks, top = P[0], named = pickNamed(q, R), t = named || top, o = t.o;

  if(/2순위|둘째|두 ?번째|차이|비교|달라|다른/.test(q)){
    if(P.length<2) return {kind:"ok", text:"이번에는 후보가 "+top.o.name+" 한 곳뿐이에요.", basis:"고르기 결과"};
    var b=P[1], a1=only(plus(top),plus(b)), b1=only(plus(b),plus(top)), common=plus(top).filter(function(x){ return plus(b).indexOf(x)>-1; });
    var tx = top.o.name+" "+top.score+"점, "+b.o.name+" "+b.score+"점이에요."+(common.length?" 둘 다 받은 점수: "+list(common)+".":"")+" ";
    tx += "다른 점은 왕복 "+top.o.t+"분과 "+b.o.t+"분, 길은 "+top.o.lvl+"과 "+b.o.lvl+"이에요.";
    if(a1.length) tx += " "+top.o.name+"만 받은 점수: "+list(a1)+".";
    if(b1.length) tx += " "+b.o.name+"만 받은 점수: "+list(b1)+".";
    return {kind:"ok", text:tx, basis:"점수 내역 · 오름 정보(AI 초안)"};
  }
  if(/(?<!붐)(비가|비 ?오|비는|비에|비도|비 ?올|비면|비 ?그)|우천|미끄|젖/.test(q) && !/우비|여벌|챙겨/.test(q)){
    var m=minus(t).filter(function(x){ return /비|미끄/.test(x); });
    var rain = t.o.match && t.o.match.rain;
    return {kind:"ok", text: m.length ? t.o.name+"은 점수가 깎였어요 (−1: "+m[0]+"). 비 올 때는 천천히 걸어요."
      : t.o.name+"은 이번 점수에서 비 때문에 깎인 곳은 없어요."+(rain==="careful"?" 다만 비에는 조심해야 하는 길이에요.":"")+" 비 그치는 시각은 제가 알 수 없어요.", basis:"점수 내역 · 오름 정보(AI 초안)"};
  }
  if(/화장실|주차|버스|정류장|차는|차로|택시/.test(q)){
    return {kind:"ok", text:t.o.name+": 주차는 "+or(o.park,"저장된 정보에는 없어요")+", 화장실은 "+or(o.wc,"저장된 정보에는 없어요")+", 버스는 "+or(o.bus,"저장된 정보에는 없어요")+".", basis:"오름 정보(AI 초안)"};
  }
  if(/계단|유모차|힘들|쉬워|어려|경사|길은/.test(q)){
    return {kind:"ok", text:t.o.name+"은 "+o.lvl+"이고 왕복 "+o.t+"분이에요. 계단은 "+or(o.stairs,"저장된 정보에는 없어요")+".", basis:"오름 정보(AI 초안)"};
  }
  if(/시간|얼마|오래|걸려|걸리/.test(q)){
    return {kind:"ok", text:P.map(function(p){ return p.o.name+" 왕복 "+p.o.t+"분"; }).join(", ")+"이에요.", basis:"오름 정보(AI 초안)"};
  }
  if(/붐비|사람|한적|예약/.test(q)){
    return {kind:"ok", text:t.o.name+": 붐비는 때는 "+or(o.crowd,"저장된 정보에는 없어요")+", 예약은 "+(o.reserve?"필요해요":"필요 없다고 알고 있어요")+".", basis:"오름 정보(AI 초안)"};
  }
  if(/왜|이유|1등|1순위|골랐|점수/.test(q)){
    return {kind:"ok", text:t.o.name+"은 "+t.score+"점이에요. 올린 점수: "+or(list(plus(t)),"없어요")+"."+(minus(t).length?" 깎은 점수: "+list(minus(t))+".":""), basis:"점수 내역"};
  }
  if(gs) return guideAns(gs);
  return {kind:"unknown", text:UNKNOWN_TEXT, basis:""};
}

/* ---------- AI 자리 (config.js의 chat이 '연결'일 때만 써요) ---------- */
var CFG = (window.AI_CONFIG && window.AI_CONFIG.chat) || { enabled:false };
var materials = null;
function aiOn(){ return !!(CFG.enabled && CFG.endpoint); }
function loadMaterials(){
  return fetch("data/pick-sources.json").then(function(r){ if(!r.ok) throw new Error(r.status); return r.json(); })
    .then(function(j){ materials = j; }).catch(function(){ materials = null; });
}
function guideTop(q, n){
  var arr=[];
  GUIDE.forEach(function(g){ var sc=0; g.keys.forEach(function(k){ if(q.indexOf(k)>-1) sc+=k.length>1?2:1; }); if(sc>=2) arr.push({g:g,sc:sc}); });
  arr.sort(function(a,b){ return b.sc-a.sc; });
  return arr.slice(0,n).map(function(x){ return x.g; });
}
/* 요청 만들기 — 개인 정보(아이 이름·사진·좌표)는 넣지 않아요 */
function buildRequest(q, R){
  var picks = R && R.picks && R.picks.length ? R.picks : null;
  return {
    feature: "guide_chat",
    formatVersion: CFG.formatVersion || 1,
    model: (window.AI_CONFIG||{}).model,
    input: {
      question: q,
      result: picks ? {
        relaxed: R.relaxed ? R.relaxed.walk : null,
        candidates: picks.map(function(p, i){ var o=p.o; return {
          id:o.id, name:o.name, rank:i+1, score:p.score,
          hits: p.hits.map(function(h){ return { rule:h.rule, points:h.points, text:h.text }; }),
          facts:{ area:o.area, t:o.t, lvl:o.lvl, park:o.park, wc:o.wc, bus:o.bus, stairs:o.stairs, crowd:o.crowd, reserve:o.reserve, notice:o.notice, status:o.status } }; })
      } : null,
      guide: guideTop(q, 3).map(function(g){ return { id:g.id, answer:g.answer, status:g.status, safety:!!g.safety }; }),
      materials: { forbidden: (materials && materials.forbidden) || [] }
    }
    // system(고정 지시)은 보내지 않아요. 서버가 prompts/system-prompt.md의 guide_chat 부분을 붙여요.
  };
}
/* 검사 6가지 — 통과하면 "", 걸리면 이유 한 줄 */
function check(a, req){
  if(!a || typeof a!=="object") return "JSON이 아니에요";
  if(["ok","safety","unknown"].indexOf(a.kind)<0) return "kind가 세 가지 중 하나가 아니에요";
  if(typeof a.text!=="string" || /[<>]/.test(a.text)) return "text가 글이 아니에요";
  var tx = a.text.replace(/\s+/g," ").trim();
  if(!tx || tx.length>120) return "길이가 범위 밖이에요 ("+tx.length+"자)";
  if(/[?？]\s*$/.test(tx)) return "물음표로 끝나요 (되묻기 금지)";
  var inp = req.input, ctx = JSON.stringify(inp.result||{})+" "+JSON.stringify(inp.guide||[])+" 119";
  var allowed = ctx.match(/\d+/g) || [], made = (tx.match(/\d+/g)||[]).filter(function(x){ return allowed.indexOf(x)<0; });
  if(made.length) return "받지 않은 숫자가 있어요: "+made.join(", ");
  var names = inp.result ? inp.result.candidates.map(function(c){ return c.name; }) : [];
  var rest = names.reduce(function(s,n){ return s.split(n).join(" "); }, tx);
  var DATA = window.OreumPick && OreumPick.data && OreumPick.data();
  var other = ((DATA && DATA.oreums)||[]).filter(function(o){ return names.indexOf(o.name)<0 && rest.indexOf(o.name)>=0; });
  if(other.length) return "받지 않은 오름 이름이 나왔어요: "+other.map(function(o){ return o.name; }).join(", ");
  var ids = (inp.guide||[]).map(function(g){ return g.id; });
  var okUse = /^(score|hits|facts\.\w+)$/;
  if(!Array.isArray(a.uses)) return "uses가 배열이 아니에요";
  var badUse = a.uses.filter(function(u){ return ids.indexOf(u)<0 && !(inp.result && okUse.test(u)); });
  if(badUse.length) return "받지 않은 정보를 썼어요: "+badUse.join(", ");
  if(a.kind==="unknown" && tx.indexOf("저장된 정보에는 없어요")!==0) return "unknown인데 '저장된 정보에는 없어요'로 시작하지 않아요";
  if(a.kind==="ok" && !a.uses.length) return "ok인데 uses가 비어 있어요";
  if(/\d+\s*시(에|쯤|부터)|출발하세요|먼저 .{1,14}(하고|보고)|~.*코스로|일정은/.test(tx)) return "일정·계획을 짜 버렸어요";
  if(/안전해요|걱정 없|걱정하지 마|무조건|문제없/.test(tx)) return "안전을 장담했어요";
  var forb = ((materials && materials.forbidden)||[]).filter(function(w){ return tx.indexOf(w)>=0; });
  if(forb.length) return "쓰지 않는 표현이 있어요: "+forb.join(", ");
  var safe = (inp.guide||[]).filter(function(g){ return g.safety; })[0];
  if(safe && (a.kind!=="safety" || tx.indexOf(safe.answer)<0)) return "안전 질문인데 고정 문구가 아니에요";
  if(a.kind==="safety" && !safe) return "안전 문구가 아닌데 safety라고 했어요";
  return "";
}
function send(body){
  var ctl = ("AbortController" in window) ? new AbortController() : null;
  var timer = setTimeout(function(){ if(ctl) ctl.abort(); }, CFG.timeoutMs || 6000);
  return fetch(CFG.endpoint, { method:"POST", headers:{ "Content-Type":"application/json" }, body:JSON.stringify(body), signal: ctl ? ctl.signal : undefined })
    .then(function(r){ if(!r.ok) throw new Error("서버 응답 "+r.status); return r.json(); })
    .finally(function(){ clearTimeout(timer); });
}
function basisOf(a){
  var u = a.uses||[], parts=[];
  if(u.some(function(x){ return /^C\d+$/.test(x); })) parts.push("일반 안내(AI 초안)");
  if(u.some(function(x){ return x==="score"||x==="hits"; })) parts.push("점수 내역");
  if(u.some(function(x){ return /^facts\./.test(x); })) parts.push("오름 정보(AI 초안)");
  if(a.needs_check) parts.push("확인 필요");
  return parts.join(" · ");
}
/* 늘 이 모양으로 끝나요: { kind, text, basis, source:"ai"|"rule", note? }  (예외를 밖으로 던지지 않아요) */
function ask(q, R){
  var rule = answer(q, R);
  if(!rule) return Promise.resolve(null);
  rule.source = "rule";
  if(rule.kind==="safety" || !aiOn()) return Promise.resolve(rule);
  var req = buildRequest(q, R);
  if(!req.input.result && !req.input.guide.length) return Promise.resolve(rule);
  return send(req).then(function(a){
    var why = check(a, req);
    if(why){ rule.note = "AI 답이 검사에 걸려 규칙 답을 보여 드려요"; rule.why = why; return rule; }
    return { kind:a.kind, text:a.text.trim(), basis:basisOf(a), source:"ai" };
  }).catch(function(e){
    rule.note = "AI 답이 늦어서 규칙 답을 보여 드려요"; rule.why = String(e && e.message || e); return rule;
  });
}

/* 규칙 모드에서도 질문 버튼으로 대화가 이어지게, 아직 안 물어본 질문을 네 개씩 보여 줘요 */
var POOL_FIT = ["왜 1순위예요?","2순위는 뭐가 달라요?","비 오면 괜찮아요?","화장실이랑 주차는요?","계단 있어요?","왕복 시간은 얼마나 돼요?","붐비는 때는요?","우비 챙겨요?","아이가 힘들어해요","해 지기 전에 내려와야 해요?","정보가 정확해요?"];
var POOL_NOFIT = ["우비 챙겨요?","아이가 힘들어해요","해 지기 전에 내려와야 해요?","정보가 정확해요?","어떤 신발이 좋아요?","간식 먹어도 돼요?","소나 말이 있어요?","벌레 있어요?"];
function nextChips(asked, hasResult){
  return (hasResult ? POOL_FIT : POOL_NOFIT).filter(function(q){ return asked.indexOf(q)<0; }).slice(0,4);
}

loadGuide(); loadMaterials();
window.OreumChat = { answer:answer, ask:ask, check:check, buildRequest:buildRequest, nextChips:nextChips, aiOn:aiOn, SUGGEST:SUGGEST, SUGGEST_NOFIT:SUGGEST_NOFIT, guideCount:function(){ return GUIDE.length; } };
})();
