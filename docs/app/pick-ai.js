/* ==========================================================
   오름 별자리 — 오늘의 오름 고르기 AI 자리 (pick-ai.js)
   ----------------------------------------------------------
   하는 일
   1. 요청 만들기  buildRequest(q, ctx, res) : 가족이 고른 것 + 날씨·켠 별 + 규칙 후보(pick.js) + 재료(data/pick-sources.json)
   2. 보내기       suggest(q, ctx, res)      : config.js의 pick이 '연결'일 때만 서버로 보내요
   3. 검사하기     check(ans, req)           : 후보 안인지, 길이, 숫자, 이유, 조심할 점, 금지 표현
   4. 대신하기     실패하면 {ok:false, fallback}을 돌려줘요 → 화면이 규칙 추천 1순위를 보여 줘요

   이 파일은 화면을 직접 바꾸지 않아요. 결과만 돌려줘요.
   어떤 경우에도 예외를 밖으로 던지지 않아요 (결과 화면이 멈추는 일은 없게).
   ========================================================== */
(function(){
"use strict";

var ROOT = window.AI_CONFIG || {};
var CFG = ROOT.pick || { enabled:false };
var materials = null, materialsTried = null;

function loadMaterials(){
  if(materialsTried) return materialsTried;
  materialsTried = fetch(CFG.sourcesPath || "data/pick-sources.json", {cache:"no-cache"})
    .then(function(r){ if(!r.ok) throw new Error("HTTP "+r.status); return r.json(); })
    .then(function(j){ materials = j; return j; })
    .catch(function(){ materials = null; return null; });
  return materialsTried;
}

/* 이름 뜻·계절: 확인된 재료(extra_facts) → 없으면 초안(drafts) */
function originOf(id, m){
  var x = m && m.extra_facts && m.extra_facts.name_origin && m.extra_facts.name_origin[id];
  if(x && x.text) return { text:x.text, status:x.status||"확인 필요" };
  var d = m && m.drafts && m.drafts.name_origin;
  for(var k in (d||{})){ if(d[k].id===id) return { text:d[k].text, status:d[k].status }; }
  return null;
}
function seasonOf(id, m){
  var x = m && m.extra_facts && m.extra_facts.season && m.extra_facts.season[id];
  if(x) return x.best;
  var d = m && m.drafts && m.drafts.P13_season && m.drafts.P13_season.values;
  return (d && d[id]) || null;
}

/* 1. 요청 만들기 — 개인 정보(아이 이름·사진·위치 좌표)는 넣지 않아요 */
function buildRequest(q, ctx, res, mats){
  var DATA = window.OreumPick && OreumPick.data && OreumPick.data();
  var nameOf = function(id){ var o = DATA && DATA.oreums.filter(function(x){ return x.id===id; })[0]; return o ? o.name : id; };
  return {
    feature: "today_oreum_pick",
    formatVersion: CFG.formatVersion || 1,
    model: ROOT.model,
    input: {
      family: { age:q.age, walk:q.walk, transport:q.transport, when:q.when, area:q.area },
      today: {
        weather: ctx.weather,                                   // sun | after | rain
        lit: Object.keys(ctx.lit||{}).map(nameOf),
        relaxed: res.relaxed ? res.relaxed.walk : null
      },
      candidates: res.picks.map(function(p, i){
        var o = p.o;
        return {
          id:o.id, name:o.name, rank:i+1, score:p.score, reason:p.reason,
          hits: p.hits.map(function(h){ return { rule:h.rule, points:h.points, text:h.text }; }),
          facts: { area:o.area, t:o.t, lvl:o.lvl, fam:o.fam, park:o.park, wc:o.wc, bus:o.bus, stairs:o.stairs,
                   reserve:o.reserve, crowd:o.crowd, notice:o.notice, desc:o.desc, status:o.status },
          name_origin: originOf(o.id, mats),
          season: seasonOf(o.id, mats)
        };
      }),
      materials: mats ? { tone:mats.tone, screen_phrases:mats.screen_phrases, rules_for_ai:mats.rules_for_ai, forbidden:mats.forbidden } : null
    }
    // system(고정 지시)은 보내지 않아요. 서버가 prompts/system-prompt.md의 today_oreum_pick 부분을 붙여요.
  };
}

/* 3. 검사하기 — 통과하면 "" , 걸리면 이유 한 줄 */
function check(a, req){
  if(!a || typeof a!=="object") return "JSON이 아니에요";
  if(a.cannot_answer) return "AI가 권할 수 없다고 했어요: "+(a.reason||"");
  var C = req.input.candidates;
  var c = C.filter(function(x){ return x.id===a.pick; })[0];
  if(!c) return "후보에 없는 오름을 골랐어요 ("+a.pick+")";
  if(c.score < C[0].score - 2) return "1순위보다 점수가 너무 낮은 후보를 골랐어요";
  if(typeof a.say!=="string" || /[<>]/.test(a.say)) return "say가 글이 아니에요";
  var n = a.say.replace(/\s+/g," ").trim().length;
  if(n < 30 || n > 90) return "say 길이가 범위 밖이에요 ("+n+"자)";
  if(a.say.indexOf(c.name) < 0) return "say에 고른 오름 이름이 없어요";
  if(a.caution!==null && (typeof a.caution!=="string" || !a.caution.trim() || a.caution.length>60 || /[<>]/.test(a.caution))) return "caution 모양이 달라요";
  var needCaution = c.hits.some(function(h){ return h.points<0; }) || !!c.facts.notice || !!c.facts.reserve;
  if(needCaution && !a.caution) return "조심할 점이 있는데 caution이 비어 있어요";
  if(!Array.isArray(a.uses) || !a.uses.length) return "uses가 없어요";
  var plus = c.hits.filter(function(h){ return h.points>0; }).map(function(h){ return h.rule; });
  var badUse = a.uses.filter(function(u){ return plus.indexOf(u)<0; });
  if(badUse.length) return "맞지 않은 이유를 썼어요: "+badUse.join(", ");
  var text = a.say+" "+(a.caution||"");
  // 다른 오름 이름 (고른 이름을 지우고 봐요: '아끈다랑쉬오름' 안의 '다랑쉬오름' 때문에)
  var DATA = window.OreumPick && OreumPick.data && OreumPick.data();
  var rest = text.split(c.name).join(" ");
  var other = ((DATA && DATA.oreums) || []).filter(function(o){ return o.id!==c.id && rest.indexOf(o.name)>=0; });
  if(other.length) return "다른 오름 이름이 나왔어요: "+other.map(function(o){ return o.name; }).join(", ");
  // 숫자: 받은 값에 있는 숫자만
  var allowed = (JSON.stringify(c)+" "+req.input.family.walk+" "+(req.input.today.relaxed||"")+" "+JSON.stringify((req.input.materials||{}).screen_phrases||{})).match(/\d+/g) || [];
  var nums = text.match(/\d+/g) || [];
  var made = nums.filter(function(x){ return allowed.indexOf(x)<0; });
  if(made.length) return "받지 않은 숫자가 있어요: "+made.join(", ");
  var forb = ((materials && materials.forbidden) || []).filter(function(w){ return text.indexOf(w)>=0; });
  if(forb.length) return "쓰지 않는 표현이 있어요: "+forb.join(", ");
  return "";
}

/* 대신 보여 줄 규칙 추천 (AI가 못 할 때) */
function fallback(res){
  var p = res.picks[0];
  return p ? { pick:p.id, name:p.name, say:p.reason } : null;
}

/* 2. 보내기 */
function send(body){
  var ctl = ("AbortController" in window) ? new AbortController() : null;
  var timer = setTimeout(function(){ if(ctl) ctl.abort(); }, CFG.timeoutMs || 6000);
  return fetch(CFG.endpoint, {
    method:"POST", headers:{ "Content-Type":"application/json" },
    body: JSON.stringify(body), signal: ctl ? ctl.signal : undefined
  }).then(function(r){ if(!r.ok) throw new Error("서버 응답 "+r.status); return r.json(); })
    .finally(function(){ clearTimeout(timer); });
}

/* 전체 흐름. 늘 이 모양으로 끝나요:
   { ok:true,  answer, request }                                         → 반짝이 추천
   { ok:false, reason:"off"|"empty"|"no-materials"|"failed", detail, fallback, request } → 규칙 추천 1순위 */
function suggest(q, ctx, res){
  var fb = fallback(res);
  return loadMaterials().then(function(mats){
    var request = buildRequest(q, ctx, res, mats);
    var no = function(reason, detail){ return { ok:false, reason:reason, detail:detail, fallback:fb, request:request }; };
    if(!res.picks.length) return no("empty", "고른 오름이 없어요");
    if(!CFG.enabled || !CFG.endpoint) return no("off", "config.js에서 연결 안 함");
    if(!mats) return no("no-materials", "재료 파일을 못 읽었어요");
    var tries = 1 + Math.max(0, CFG.retries|0), lastWhy = "";
    function attempt(n){
      return send(request).then(function(ans){
        var why = check(ans, request);
        if(!why){
          var c = request.input.candidates.filter(function(x){ return x.id===ans.pick; })[0];
          return { ok:true, answer:{ pick:ans.pick, name:c.name, say:ans.say, caution:ans.caution, uses:ans.uses }, request:request };
        }
        lastWhy = why;
        if(ans && ans.cannot_answer) throw new Error(why);
        if(n+1 < tries) return attempt(n+1);
        throw new Error(why);
      }, function(err){
        lastWhy = err && err.name==="AbortError" ? "너무 오래 걸렸어요" : String(err && err.message || err);
        throw new Error(lastWhy);
      });
    }
    return attempt(0).catch(function(){ return no("failed", lastWhy); });
  }).catch(function(e){
    return { ok:false, reason:"failed", detail:String(e && e.message || e), fallback:fb, request:null };
  });
}

window.PickAI = { suggest:suggest, buildRequest:buildRequest, check:check, loadMaterials:loadMaterials, config:CFG };
})();
