/* 오늘의 오름 고르기 — 규칙으로 점수를 매겨 추천해요 (AI는 쓰지 않아요)
   기능 문서: ../오늘의오름_고르기.html   데이터: data/oreums.json
   - FILTERS: 하나라도 맞으면 결과에서 빼요 (안전·조건)
   - RULES:   맞을 때마다 점수를 더하거나 빼요. 맞은 규칙의 문장이 '이유 한 줄'이 돼요
   점수 규칙을 바꾸려면 이 파일의 표(FILTERS, RULES)만 고치면 돼요. 앱의 '점수는 이렇게 매겨요' 표도 여기서 만들어요. */
(function(){
"use strict";

var DATA = null;
function load(){
  if(DATA) return Promise.resolve(DATA);
  /* 1순위: Supabase DB (관리자가 고친 값이 바로 반영돼요). 안 되면 같은 모양의 data/oreums.json */
  var fromDb = (window.OreumDB && OreumDB.configured) ? OreumDB.loadOreums().catch(function(){ return null; }) : Promise.resolve(null);
  return fromDb.then(function(d){
    if(d) return d;
    return fetch("data/oreums.json").then(function(r){ if(!r.ok) throw new Error("오름 데이터를 못 불러왔어요 ("+r.status+")"); return r.json(); });
  }).then(function(d){ DATA = d; return d; });
}

/* 고르는 값
   q   = { age:"4-6"|"7-9"|"10+"|"adult", walk:30|60|120, transport:"car"|"bus"|"taxi", when:"morning"|"afternoon", area:"동쪽"|"서쪽"|"제주시"|"서귀포" }
   ctx = { lit:{id:"언제"}, weather:"rain"|"after"|"sun", closed:[id] }   (앱이 이미 아는 것) */

var WALK_STEPS = [30, 60, 120];
var WHEN_TX = { morning:"오전", afternoon:"오후" };

/* 오늘이 주말인지 (ctx.date가 없으면 지금 날짜. 공휴일은 앱이 몰라서 토·일만 봐요) */
function isWeekend(ctx){ var d = (ctx && ctx.date) || new Date(); var w = d.getDay(); return w===0 || w===6; }
function monthOf(ctx){ return ((ctx && ctx.date) || new Date()).getMonth()+1; }

/* P16 아기별 코스: 왕복 30분 안 + 쉬운 길 (가족 코스 = 왕복 60분 안 + 쉬운 길·보통 길) */
function isBaby(o){ return !!(o.fam && o.t<=30 && o.lvl==="쉬운 길"); }
/* P18 쉬어 가기: 4~9세가 함께고 왕복 40분이 넘으면 안내 (점수에는 안 넣어요) */
function restNote(o, q){ return ((q.age==="4-6" || q.age==="7-9") && o.t>40) ? "중간에 한 번 쉬어 가요" : null; }

/* P19 달마다 해 지는 때 (제주 대략, 확인 필요) */
var SUNSET = {1:"17:45",2:"18:15",3:"18:40",4:"19:05",5:"19:30",6:"19:45",7:"19:45",8:"19:20",9:"18:45",10:"18:10",11:"17:40",12:"17:30"};
function backBy(ctx){ var t = SUNSET[monthOf(ctx)].split(":"), m = (+t[0])*60 + (+t[1]) - 60; return ("0"+Math.floor(m/60)).slice(-2)+":"+("0"+(m%60)).slice(-2); }
function isWinter(ctx){ var m = monthOf(ctx); return m===12 || m<=2; }
function hourOf(ctx){ return ((ctx && ctx.date) || new Date()).getHours(); }
/* P22 그늘 있는 오름 / 탁 트여 바람 맞는 오름 (확인 필요) */
var SHADE = ["geomun","jeoji","gogeunsan","mulyeongari","sarabong","byeoldobong","wondangbong"];
var WINDY = ["yongnuni","darangsi","akkeundarangsi","saebyeol","ttarabi","nopeun","keunsasumi","songaksan","jimibong"];
function isSummer(ctx){ var m = monthOf(ctx); return m>=6 && m<=8; }
function isCool(ctx){ var m = monthOf(ctx); return m>=10 || m<=4; }

/* 점수에는 안 넣고 카드에 붙이는 안내 */
function notesFor(o, q, ctx){
  var n = [], r = restNote(o, q); if(r) n.push(r);
  if(q.when==="afternoon") n.push("해 지기 1시간 전("+backBy(ctx)+")까지 내려와요");
  if(WINDY.indexOf(o.id)>=0 && isCool(ctx)) n.push("탁 트인 능선이라 겉옷을 챙겨요");
  return n;
}

function parkM(o){ var m = /·\s*(\d+)\s*m\b/.exec(o.park || ""); return m ? +m[1] : null; }

/* 채우는 중인 별자리: 한 곳 이상 켰고, 아직 다 채우지 않은 별자리 */
function progress(o, ctx){
  if(!o.constellation || !DATA) return null;
  var c = DATA.constellations.filter(function(x){ return x.id===o.constellation; })[0]; if(!c) return null;
  var litN = c.oreum_ids.filter(function(id){ return ctx.lit[id]; }).length;
  if(litN===0 || litN===c.oreum_ids.length) return null;
  return { name:c.name, leftAfter: c.oreum_ids.length - litN - 1 };
}

/* ---------- 1단계: 빼기 ---------- */
var FILTERS = [
  { id:"lit",       label:"이미 별을 켠 오름",                       why:function(o){ return "이미 별을 켰어요"; },
    test:function(o,q,ctx){ return !!ctx.lit[o.id]; } },
  { id:"closed",    label:"오늘 탐방로가 닫힌 오름",                 why:function(o){ return "오늘 탐방로가 닫혀 있어요"; },
    test:function(o,q,ctx){ return (ctx.closed||[]).indexOf(o.id) >= 0; } },
  { id:"age",       label:"아이 나이에 어려운 길 (4~6세: 쉬운 길만 · 7~9세: 보통 길까지)", why:function(o){ return o.lvl+"이라 아이에게 어려워요"; },
    test:function(o,q){ return o.match.ages.indexOf(q.age) < 0; } },
  { id:"walk",      label:"왕복 시간이 고른 걸을 시간보다 긴 오름",   why:function(o){ return "왕복 "+o.t+"분이라 시간을 넘어요"; },
    test:function(o,q){ return o.match.walk.indexOf(q.walk) < 0; } },
  { id:"sunset",    label:"겨울 오후 3시 넘어 출발할 때 왕복 60분이 넘는 오름", why:function(o){ return "왕복 "+o.t+"분이라 해가 지기 전에 내려오기 어려워요"; },
    test:function(o,q,ctx){ return q.when==="afternoon" && isWinter(ctx) && hourOf(ctx)>=15 && o.t>60; } },
  { id:"transport", label:"버스로 갈 때 정류장에서 15분 넘게 걷는 오름", why:function(o){ return "버스 정류장에서 멀어요"; },
    test:function(o,q){ return o.match.transport.indexOf(q.transport) < 0; } }
];

/* ---------- 2단계: 점수 ---------- */
/* hit(o,q,ctx)가 문장을 돌려주면 그 규칙이 맞은 거예요 (null이면 안 맞음). 문장은 카드의 이유 줄에 써요 */
var RULES = [
  { id:"constellation", points:+3, label:"채우는 중인 별자리의 아직 안 켠 별",
    hit:function(o,q,ctx){ var p = progress(o, ctx); if(!p) return null;
      return p.leftAfter ? "켜면 "+p.name+"까지 "+p.leftAfter+"곳 남아요" : "켜면 "+p.name+"가 완성돼요"; } },
  { id:"family",        points:+2, label:"가족 코스 (아이와 갈 때)",
    hit:function(o,q){ return (o.fam && q.age!=="adult") ? "가족 코스예요" : null; } },
  { id:"area",          points:+2, label:"지금 있는 곳과 같은 지역",
    hit:function(o,q){ return o.area===q.area ? "지금 있는 "+q.area+"에 있어요" : null; } },
  { id:"spare",         points:+1, label:"왕복 시간이 고른 시간보다 20분 이상 짧음",
    hit:function(o,q){ return (q.walk - o.t >= 20) ? "왕복 "+o.t+"분이라 여유 있어요" : null; } },
  { id:"access",        points:+1, label:"자가용·택시: 주차장이 입구 50m 안 / 버스: 정류장에서 5분 안",
    hit:function(o,q){
      if(q.transport==="bus") return (o.bus!=null && o.bus<=5) ? "정류장에서 "+o.bus+"분이에요" : null;
      var m = parkM(o); return (m!=null && m<=50) ? "주차장이 입구 앞 "+m+"m예요" : null; } },
  { id:"long",          points:+1, label:"걸을 시간을 2시간 골랐을 때 긴 코스 (왕복 60분 이상)",
    hit:function(o,q){ return (q.walk===120 && o.t>=60) ? "시간이 넉넉해 긴 코스도 좋아요 (왕복 "+o.t+"분)" : null; } },
  { id:"rainok",        points:+1, label:"오전 비 오는 날, 비에도 걷기 괜찮은 길",
    hit:function(o,q,ctx){ return (ctx.weather==="rain" && q.when==="morning" && o.match.rain==="ok") ? "비 오는 날에도 걷기 괜찮아요" : null; } },
  { id:"far",           points:-3, label:"지금 있는 곳과 다른 지역 (멀어요)",
    hit:function(o,q){ return o.area!==q.area ? q.area+"에서 멀어요 ("+o.area+")" : null; } },
  { id:"crowd",         points:-2, label:"고른 출발 때가 붐비는 때 (붐비는 때에 '주말'이 있으면 토·일 −1, 평일 감점 없음 · '가을 주말'은 9~11월 토·일만 −1 · '해 질 때'는 오후, '해 뜰 때'는 오전, '3월'은 3월만 −1)",
    hit:function(o,q,ctx){
      var c = o.crowd || "", wk = isWeekend(ctx);
      if(o.match.when.indexOf(q.when) < 0){
        var text = WHEN_TX[q.when]+"엔 붐벼요"+(c ? " ("+c+")" : "");
        if(/주말/.test(c)) return wk ? { text:text, points:-1 } : null;   /* 주말에만 붐비는 오름은 평일엔 감점 없음 */
        return text;
      }
      var m = monthOf(ctx);
      if(/가을\s*주말/.test(c) && wk && m>=9 && m<=11) return { text:"가을 주말엔 붐벼요 ("+c+")", points:-1 };
      if(/해\s*질\s*때/.test(c) && q.when==="afternoon") return { text:"오후엔 해 질 때 붐벼요 ("+c+")", points:-1 };
      if(/해\s*뜰\s*때/.test(c) && q.when==="morning") return { text:"오전엔 해 뜰 때 붐벼요 ("+c+")", points:-1 };
      if(/3월/.test(c) && m===3) return { text:"3월엔 붐벼요 ("+c+")", points:-1 };
      return null; } },
  { id:"slippery",      points:-2, label:"오전 비 오는 날 미끄러워 피하는 길 (비 그친 뒤면 −1). 조심할 길(careful)은 오전 비 오는 날 −1",
    hit:function(o,q,ctx){
      if(o.match.rain==="careful") return (ctx.weather==="rain" && q.when==="morning") ? { text:"비 오는 동안은 길이 미끄러워요", points:-1 } : null;
      if(o.match.rain!=="avoid") return null;
      if(ctx.weather==="rain" && q.when==="morning") return "비 오는 날엔 미끄러운 길이에요";
      if(ctx.weather==="after" || (ctx.weather==="rain" && q.when==="afternoon")) return { text:"비 그친 뒤라 길이 미끄러워요", points:-1 };
      return null; } },
  { id:"shade",         points:+1, label:"여름 오후, 그늘이 있는 오름",
    hit:function(o,q,ctx){ return (isSummer(ctx) && q.when==="afternoon" && SHADE.indexOf(o.id)>=0) ? "숲 그늘이 있어 더위를 피해요" : null; } },
  { id:"reserve",       points:-1, label:"미리 예약해야 하는 오름",
    hit:function(o){ return o.reserve ? "예약하고 가야 해요" : null; } }
];

function score(o, q, ctx){
  var hits = [], total = 0;
  RULES.forEach(function(r){
    var h = r.hit(o, q, ctx); if(!h) return;
    var pts = (typeof h === "object") ? h.points : r.points, text = (typeof h === "object") ? h.text : h;
    hits.push({ rule:r.id, points:pts, text:text }); total += pts;
  });
  return { total:total, hits:hits };
}

/* 이유 한 줄: 더한 이유를 점수 큰 순서로 3개까지, 뺀 이유가 있으면 맨 뒤에 ⚠ 하나 */
function reasonLine(hits){
  var plus = hits.filter(function(h){ return h.points>0; }).sort(function(a,b){ return b.points-a.points; }).slice(0,3).map(function(h){ return h.text; });
  var minus = hits.filter(function(h){ return h.points<0; }).sort(function(a,b){ return a.points-b.points; })[0];
  var line = plus.join(" · ");
  if(minus) line += (line ? " · " : "") + "⚠ " + minus.text;
  return line || "조건에 맞는 오름이에요";
}

function run(q, ctx){
  var skipped = [], picks = [];
  DATA.oreums.forEach(function(o){
    var f = FILTERS.filter(function(x){ return x.test(o, q, ctx); })[0];
    if(f){ skipped.push({ id:o.id, name:o.name, filter:f.id, why:f.why(o) }); return; }
    var s = score(o, q, ctx);
    picks.push({ id:o.id, name:o.name, o:o, score:s.total, hits:s.hits, reason:reasonLine(s.hits), baby:isBaby(o), notes:notesFor(o, q, ctx) });
  });
  // 높은 점수 → 같은 지역 → 왕복 시간이 짧은 순서
  picks.sort(function(a,b){ return (b.score-a.score) || ((b.o.area===q.area)-(a.o.area===q.area)) || (a.o.t-b.o.t); });
  return { picks:picks, skipped:skipped };
}

/* 1순위가 다른 지역일 때 먼저 알려 주는 말. 멀리 있는 오름을 말없이 권하지 않아요.
   버스라서 이 지역에 갈 곳이 없는 거면, 택시로 바꿔 보는 버튼(taxi)도 함께 보여 줘요. */
function farNote(q, ctx, picks){
  if(!picks.length || picks[0].o.area===q.area) return null;
  var near = picks.filter(function(p){ return p.o.area===q.area; });
  if(near.length) return { title:"1순위 "+picks[0].name+"은 다른 지역이라 멀어요.", text:q.area+"에서 가까운 곳은 "+near.map(function(p){ return p.name; }).join(", ")+"이에요.", taxi:false };
  var byTaxi = q.transport==="bus" && WALK_STEPS.some(function(w){
    return w>=q.walk && run(Object.assign({}, q, { transport:"taxi", walk:w }), ctx).picks.some(function(p){ return p.o.area===q.area; }); });
  return byTaxi
    ? { title:q.area+"에는 버스로 갈 만한 곳이 없어요.", text:"아래는 다른 지역이라 멀어요. 택시로 바꾸면 "+q.area+" 오름을 볼 수 있어요.", taxi:true }
    : { title:q.area+"에는 지금 조건에 맞는 곳이 없어요.", text:"아래는 다른 지역이라 멀어요.", taxi:false };
}

/* 맞는 오름이 없거나, 지금 있는 지역에 맞는 오름이 없으면 걸을 시간을 한 단계씩 늘려 다시 골라요.
   (30분 코스를 찾으려고 섬 반대편까지 가지 않게) 늘려도 그 지역 오름이 안 나오면 처음 결과를 그대로 써요. */
function recommend(q, ctx, n){
  n = n || 3;
  var near = function(res){ return res.picks.some(function(p){ return p.o.area===q.area; }); };
  var r0 = run(q, ctx), r = r0, relaxed = null, q2 = q;
  while(!near(r)){
    var i = WALK_STEPS.indexOf(q2.walk); if(i<0 || i===WALK_STEPS.length-1) break;
    q2 = Object.assign({}, q2, { walk: WALK_STEPS[i+1] });
    r = run(q2, ctx); relaxed = { walk: q2.walk, why: r0.picks.length ? "area" : "none", area: q.area };
  }
  if(relaxed && !near(r) && r0.picks.length){ r = r0; relaxed = null; }
  /* P21 비 그치는 때는 앱이 몰라요. 지어내지 않고 모른다고 말해요 */
  var rainNote = ctx.weather==="rain" ? (q.when==="afternoon" ? "비가 언제 그칠지 아직 몰라요. 오후에도 비가 오면 내일로 미뤄 볼까요?" : "비가 언제 그칠지 아직 몰라요. 오후나 내일로 미뤄 볼까요?") : null;
  return { rainNote:rainNote, far:farNote(q, ctx, r.picks.slice(0, n)), picks:r.picks.slice(0, n), more:r.picks.length, skipped:r.skipped, relaxed:relaxed,
           unchecked: DATA.oreums.some(function(o){ return o.status!=="확인함"; }) };
}

/* 관리자가 오름 데이터를 고친 뒤 다시 읽어요 */
function reload(){ DATA = null; return load(); }

window.OreumPick = { isBaby:isBaby, restNote:restNote, load:load, reload:reload, recommend:recommend, FILTERS:FILTERS, RULES:RULES, data:function(){ return DATA; } };
})();
