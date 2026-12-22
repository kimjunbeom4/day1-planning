/* ==========================================================
   오름 별자리 — Supabase 연결 (supa.js)
   ----------------------------------------------------------
   Supabase의 로그인(Auth)과 데이터(REST)를 fetch로 직접 불러요. 따로 내려받는 라이브러리는 없어요.
   - 쓰는 키: config.js의 공개용 키(publishable)뿐이에요. 관리자용 키(service_role)는 어디에도 없어요.
   - 누가 무엇을 볼 수 있는지는 이 파일이 아니라 DB의 접근 규칙(RLS)이 정해요.
   - 로그인표(토큰)는 이 탭의 sessionStorage에만 둬요. 고르기 기록은 브라우저에 저장하지 않아요.
     (아직 못 보낸 별만 index.html이 localStorage에 잠깐 둬요)
   모든 호출은 {ok, status, json}으로 끝나요 (예외를 밖으로 던지지 않아요).
   ========================================================== */
(function(){
"use strict";
var CFG = window.SUPABASE_CONFIG || {};
var configured = !!(CFG.url && CFG.publishableKey);
var K = { at:"oreum.token", rt:"oreum.refresh", exp:"oreum.exp", uid:"oreum.uid", md:"oreum.mode" };
function get(k){ try{ return window.sessionStorage.getItem(k); }catch(e){ return null; } }
function set(k, v){ try{ if(v==null) window.sessionStorage.removeItem(k); else window.sessionStorage.setItem(k, v); }catch(e){} }
function clearSession(){ [K.at,K.rt,K.exp,K.uid].forEach(function(k){ set(k,null); }); }
var DOMAIN = "@oreum.local";
function emailOf(u){ return String(u).trim().toLowerCase()+DOMAIN; }

/* ---------- 저수준 호출 ---------- */
function raw(method, path, opt){
  opt = opt || {};
  var h = { "apikey": CFG.publishableKey, "Content-Type":"application/json" };
  if(opt.token) h["Authorization"] = "Bearer "+opt.token;
  if(opt.prefer) h["Prefer"] = opt.prefer;
  return fetch(CFG.url+path, { method:method, headers:h, body: opt.body!==undefined ? JSON.stringify(opt.body) : undefined })
    .then(function(r){ return r.text().then(function(tx){
      var j = null; try{ j = tx ? JSON.parse(tx) : null; }catch(e){}
      return { ok:r.ok, status:r.status, json:j };
    }); })
    .catch(function(){ return { ok:false, status:0, json:{ error:"서버에 연결하지 못했어요" } }; });
}
function saveSession(j){
  if(!j || !j.access_token) return;
  set(K.at, j.access_token); if(j.refresh_token) set(K.rt, j.refresh_token);
  set(K.exp, String(Date.now() + ((j.expires_in||3600)-30)*1000));
  if(j.user && j.user.id) set(K.uid, j.user.id);
  set(K.md, "user");
}
var refreshing = null;
function refresh(){
  var rt = get(K.rt); if(!rt) return Promise.resolve(false);
  if(!refreshing) refreshing = raw("POST", "/auth/v1/token?grant_type=refresh_token", { body:{ refresh_token:rt } })
    .then(function(r){ refreshing = null; if(r.ok && r.json && r.json.access_token){ saveSession(r.json); return true; } clearSession(); return false; });
  return refreshing;
}
function fresh(){
  if(!get(K.at)) return Promise.resolve(false);
  if(Date.now() < Number(get(K.exp)||0)) return Promise.resolve(true);
  return refresh();
}
/* 로그인표를 붙여 보내요. 끝났으면 한 번 새로 받고, 그래도 안 되면 401 */
function api(method, path, opt){
  opt = opt || {};
  return fresh().then(function(has){
    if(!has) return { ok:false, status:401, json:{ error:"로그인이 필요해요" } };
    opt.token = get(K.at);
    return raw(method, path, opt).then(function(r){
      if(r.status===401 || (r.json && r.json.code==="PGRST301")) return refresh().then(function(okR){
        if(!okR) return { ok:false, status:401, json:{ error:"로그인이 끝났어요" } };
        opt.token = get(K.at); return raw(method, path, opt);
      });
      return r;
    });
  }).then(fixErr);
}
/* DB가 주는 오류를 앱이 쓰는 모양({error: 한국어})으로 */
var CONS = { oreum_id:"아이디(id)는 영문 소문자·숫자·밑줄 2~30자로 써 주세요", oreum_img:"그림 경로가 올바르지 않아요", oreum_name:"오름 이름은 1~30자로 써 주세요",
  oreum_area:"지역은 동쪽·서쪽·제주시·서귀포 중에서 골라 주세요", oreum_lat:"위도는 33.0~33.7 사이로 써 주세요", oreum_lng:"경도는 126.1~127.0 사이로 써 주세요",
  oreum_h:"높이는 0~2000m로 써 주세요", oreum_t:"왕복 시간은 5~300분으로 써 주세요", oreum_lvl:"길 난이도는 쉬운 길·보통 길·어려운 길 중에서 골라 주세요",
  oreum_park:"주차장은 60자 안으로 써 주세요", oreum_wc:"화장실은 60자 안으로 써 주세요", oreum_bus:"버스 정류장까지 걷는 시간은 0~120분으로 써 주세요",
  oreum_stairs:"계단 메모는 60자 안으로 써 주세요", oreum_crowd:"붐비는 때는 60자 안으로 써 주세요", oreum_notice:"알림은 60자 안으로 써 주세요",
  oreum_desc:"설명은 1~120자로 써 주세요", oreum_tags:"태그는 10개까지만 쓸 수 있어요", oreum_match:"고르기 조건은 항목마다 하나 이상 골라 주세요", oreum_status:"상태는 확인 필요·확인함 중에서 골라 주세요" };
function fixErr(r){
  if(r.ok || !r.json) return r;
  var j = r.json, m = String(j.message||j.msg||j.error_description||j.error||"");
  var c = /constraint "([a-z_]+)"/.exec(m);
  if(c && CONS[c[1]]) j.error = CONS[c[1]];
  else if(j.code==="23505") j.error = "이미 있는 아이디(id)예요";
  else if(j.code==="42501" || r.status===403) { j.error = "관리자만 쓸 수 있어요"; if(r.status===401) r.status=401; else r.status=403; }
  else if(/[가-힣]/.test(m)) j.error = m;
  else if(!j.error) j.error = "처리하지 못했어요";
  return r;
}

/* ---------- 가입 · 로그인 ---------- */
function authErr(r, kind){
  var j = r.json||{}, m = String(j.msg||j.message||j.error_description||j.error||""), code = j.error_code||"";
  if(r.status===0) return r;
  if(r.status===429 || code==="over_request_rate_limit") j.error = "잠시 뒤에 다시 해 주세요 (너무 자주 눌렀어요)";
  else if(kind==="signup" && (code==="user_already_exists" || /already registered/i.test(m) || /Database error saving new user/i.test(m) && false)) { r.status=409; j.error="이미 있는 아이디예요"; }
  else if(kind==="signup" && code==="weak_password") j.error="비밀번호는 8자 이상으로 써 주세요";
  else if(kind==="signup" && /Database error saving new user/i.test(m)) { r.status=409; j.error="이미 있는 아이디예요"; }
  else if(kind==="login") { r.status=401; j.error="아이디 또는 비밀번호가 맞지 않아요"; }
  else j.error = "처리하지 못했어요";
  r.json = j; return r;
}
function checkId(u){ return /^[a-z0-9_]{4,20}$/.test(u) ? "" : "아이디는 영문 소문자·숫자·밑줄 4~20자로 써 주세요"; }
function profile(){
  var uid = get(K.uid); if(!uid) return Promise.resolve({ ok:false, status:401, json:{ error:"로그인이 필요해요" } });
  return api("GET", "/rest/v1/profiles?select=id,username,role&id=eq."+encodeURIComponent(uid)).then(function(r){
    if(!r.ok) return r;
    var p = (r.json||[])[0];
    if(!p) return { ok:false, status:401, json:{ error:"가입 정보를 찾지 못했어요" } };
    return { ok:true, status:200, json:{ username:p.username, role:p.role } };
  });
}
function signup(u, p){
  u = String(u).trim().toLowerCase();
  var e = checkId(u); if(e) return Promise.resolve({ ok:false, status:400, json:{ error:e } });
  if(String(p).length < 8) return Promise.resolve({ ok:false, status:400, json:{ error:"비밀번호는 8자 이상으로 써 주세요" } });
  return raw("POST", "/auth/v1/signup", { body:{ email:emailOf(u), password:p } }).then(function(r){
    if(!r.ok || !r.json || !r.json.access_token) return r.ok ? { ok:false, status:500, json:{ error:"가입은 됐지만 바로 로그인되지 않았어요. 로그인해 주세요" } } : authErr(r, "signup");
    saveSession(r.json); return profile();
  });
}
function login(u, p){
  u = String(u).trim().toLowerCase();
  return raw("POST", "/auth/v1/token?grant_type=password", { body:{ email:emailOf(u), password:p } }).then(function(r){
    if(!r.ok || !r.json || !r.json.access_token) return authErr(r, "login");
    saveSession(r.json); return profile();
  });
}
function logout(){
  var t = get(K.at), p = t ? raw("POST", "/auth/v1/logout", { token:t }) : Promise.resolve({ ok:true });
  clearSession(); set(K.md, null); return p;
}

/* ---------- 내 기록 ---------- */
function pad(n){ return (n<10?"0":"")+n; }
function localIso(s){ var d = new Date(s); if(isNaN(d)) return String(s||""); return d.getFullYear()+"-"+pad(d.getMonth()+1)+"-"+pad(d.getDate())+"T"+pad(d.getHours())+":"+pad(d.getMinutes())+":"+pad(d.getSeconds()); }
function toRec(x){
  return { id:x.id, createdAt:localIso(x.created_at), input:x.input, weather:x.weather, relaxed:x.relaxed, results:x.results || [] };
}
function save(rec){
  var body = { input:rec.input, weather:rec.weather||null, relaxed:rec.relaxed||null,
    results:(rec.results||[]).slice(0,3).map(function(x, i){ return { rank:i+1, id:x.id, name:x.name, score:x.score, plus:x.plus||[], minus:x.minus||[] }; }) };
  return api("POST", "/rest/v1/records", { body:body, prefer:"return=minimal" }).then(function(r){
    if(!r.ok && r.json && /200개/.test(String(r.json.message||""))) r.json.error = "기록은 200개까지 저장할 수 있어요";
    return r;
  });
}
function list(){
  var uid = get(K.uid);
  return api("GET", "/rest/v1/records?select=id,created_at,input,results&user_id=eq."+encodeURIComponent(uid||"")+"&order=created_at.desc&limit=200").then(function(r){
    if(!r.ok) return r;
    return { ok:true, status:200, json:{ records:(r.json||[]).map(function(x){ var rs=x.results||[], t=rs[0]||{};
      return { id:x.id, createdAt:localIso(x.created_at), input:x.input, top:t.name||"", topScore:t.score||0, count:rs.length }; }) } };
  });
}
function open(id){
  var uid = get(K.uid);
  return api("GET", "/rest/v1/records?select=*&id=eq."+encodeURIComponent(id)+"&user_id=eq."+encodeURIComponent(uid||"")).then(function(r){
    if(!r.ok) return r;
    var x = (r.json||[])[0]; if(!x) return { ok:false, status:404, json:{ error:"그 기록은 없어요" } };
    return { ok:true, status:200, json:toRec(x) };
  });
}
function remove(id){
  var uid = get(K.uid);
  return api("DELETE", "/rest/v1/records?id=eq."+encodeURIComponent(id)+"&user_id=eq."+encodeURIComponent(uid||""), { prefer:"return=representation" }).then(function(r){
    if(r.ok && !(r.json||[]).length) return { ok:false, status:404, json:{ error:"그 기록은 없어요" } };
    return r.ok ? { ok:true, status:200, json:{ ok:true } } : r;
  });
}
function deleteAccount(){
  return api("POST", "/rest/v1/rpc/delete_my_account", { body:{} }).then(function(r){ if(r.ok){ clearSession(); set(K.md, null); } return r; });
}

/* ---------- 켠 별 (한 사람이 오름 하나에 하나. 켠 때는 앱이 보내고, 서버가 30일 전~지금 사이로 맞춰요) ---------- */
function stars(){
  var uid = get(K.uid);
  return api("GET", "/rest/v1/stars?select=oreum_id,lit_at,weather,method,postponed&user_id=eq."+encodeURIComponent(uid||"")+"&order=lit_at.asc").then(function(r){
    if(!r.ok) return r;
    return { ok:true, status:200, json:{ stars:(r.json||[]).map(function(x){ return { id:x.oreum_id, at:x.lit_at, weather:x.weather, method:x.method, postponed:x.postponed }; }) } };
  });
}
/* 이미 켠 별이면 처음 켠 날을 그대로 둬요 (다시 보내도 괜찮아요) */
function addStar(s){
  return api("POST", "/rest/v1/stars?on_conflict=user_id,oreum_id", { body:{ user_id:get(K.uid), oreum_id:s.id, lit_at:new Date(s.at||Date.now()).toISOString(), weather:s.weather||null, method:s.method||"gps", postponed:s.postponed||null },
    prefer:"return=minimal,resolution=ignore-duplicates" });
}
function removeStar(id){
  return api("DELETE", "/rest/v1/stars?oreum_id=eq."+encodeURIComponent(id)+"&user_id=eq."+encodeURIComponent(get(K.uid)||""), { prefer:"return=minimal" });
}

/* ---------- 서비스 데이터: 오름 · 별자리 ---------- */
function toApp(o){
  return { id:o.id, img:o.img, name:o.name, area:o.area, lat:Number(o.lat), lng:Number(o.lng), h:o.h, t:o.t, lvl:o.lvl, fam:o.fam, park:o.park, wc:o.wc, bus:o.bus, stairs:o.stairs,
    reserve:o.reserve, crowd:o.crowd, notice:o.notice, constellation:o.constellation, desc:o.description, tags:o.tags||[], match:o.match, status:o.status };
}
function toRow(b){
  return { id:b.id, img:b.img, name:b.name, area:b.area, lat:b.lat, lng:b.lng, h:b.h, t:b.t, lvl:b.lvl, fam:!!b.fam, park:b.park, wc:b.wc, bus:b.bus, stairs:b.stairs,
    reserve:!!b.reserve, crowd:b.crowd, notice:b.notice, description:b.desc, tags:b.tags||[], match:b.match, status:b.status };
}
/* 누구나 읽어요 (로그인 없이도). 같은 모양의 data/oreums.json 대신 DB에서 가져와요 */
function loadOreums(){
  if(!configured) return Promise.reject(new Error("Supabase 설정이 없어요"));
  return Promise.all([ raw("GET", "/rest/v1/oreums?select=*&order=sort.asc"), raw("GET", "/rest/v1/constellations?select=*&order=sort.asc") ]).then(function(a){
    if(!a[0].ok || !a[1].ok || !Array.isArray(a[0].json) || a[0].json.length < 1) throw new Error("오름 데이터를 못 불러왔어요 ("+a[0].status+")");
    var os = a[0].json.map(toApp);
    return { version:"Supabase DB", source:"supabase", oreums:os, constellations:a[1].json.map(function(c){
      return { id:c.id, name:c.name, status:c.status, note:c.note, oreum_ids:os.filter(function(o){ return o.constellation===c.id; }).map(function(o){ return o.id; }) };
    }) };
  });
}

/* ---------- 관리자 ---------- */
/* 매번 DB에 '지금 이 로그인표가 관리자인지' 다시 물어요 (화면의 메뉴 표시와 상관없이). 쓰기·읽기는 RLS가 한 번 더 막아요 */
function adminOnly(fn){
  return function(){
    var args = arguments;
    return api("POST", "/rest/v1/rpc/is_admin", { body:{} }).then(function(r){
      if(r.status===401) return r;
      if(!r.ok || r.json!==true) return { ok:false, status:403, json:{ error:"관리자만 쓸 수 있어요" } };
      return fn.apply(null, args);
    });
  };
}
function dayKey(s){ var d=new Date(s); return pad(d.getMonth()+1)+"-"+pad(d.getDate()); }
function cnt(h, k){ k=String(k); h[k]=(h[k]||0)+1; }
function stats(){
  return Promise.all([ api("GET","/rest/v1/profiles?select=id,role,created_at&limit=1000"), api("GET","/rest/v1/records?select=user_id,created_at,input,weather,results&limit=1000"), api("GET","/rest/v1/oreums?select=status") ]).then(function(a){
    for(var i=0;i<3;i++) if(!a[i].ok) return a[i];
    var us=a[0].json, rs=a[1].json, os=a[2].json;
    var admins=us.filter(function(u){ return u.role==="admin"; }).length;
    var top={}, age={}, tr={}, area={}, walk={}, when={}, wea={}, owners={}, byDay={}, sgn={};
    for(var d=6; d>=0; d--){ var k=dayKey(Date.now()-d*86400000); byDay[k]=0; sgn[k]=0; }
    rs.forEach(function(r){ owners[r.user_id]=1; var n=r.input||{};
      cnt(age,n.age); cnt(tr,n.transport); cnt(area,n.area); cnt(walk,n.walk); cnt(when,n.when); cnt(wea,r.weather);
      if(r.results && r.results[0]) cnt(top, r.results[0].name);
      var k=dayKey(r.created_at); if(k in byDay) byDay[k]++; });
    us.forEach(function(u){ var k=dayKey(u.created_at); if(k in sgn) sgn[k]++; });
    var topList = Object.keys(top).sort(function(x,y){ return top[y]-top[x]; }).slice(0,5).map(function(k){ return { name:k, count:top[k] }; });
    return { ok:true, status:200, json:{ users:us.length, admins:admins, normal:us.length-admins, records:rs.length, usersWithRecords:Object.keys(owners).length,
      avgPerUser: us.length ? Math.round(rs.length/us.length*10)/10 : 0, topPicks:topList, input:{ age:age, transport:tr, area:area, walk:walk, when:when, weather:wea },
      recordsByDay:byDay, signupsByDay:sgn, oreums:os.length, oreumsUnchecked:os.filter(function(o){ return o.status!=="확인함"; }).length, oreumsEdited:true } };
  });
}
function users(){
  return Promise.all([ api("GET","/rest/v1/profiles?select=id,username,role,created_at&order=created_at.asc&limit=1000"), api("GET","/rest/v1/records?select=user_id,created_at&limit=1000") ]).then(function(a){
    if(!a[0].ok) return a[0]; if(!a[1].ok) return a[1];
    var by={}; a[1].json.forEach(function(r){ var b=by[r.user_id]||(by[r.user_id]={n:0,last:null}); b.n++; if(!b.last || r.created_at>b.last) b.last=r.created_at; });
    return { ok:true, status:200, json:{ users:a[0].json.map(function(u){ var b=by[u.id]||{n:0,last:null};
      return { id:u.id, username:u.username, role:u.role, createdAt:localIso(u.created_at), records:b.n, lastRecordAt:b.last?localIso(b.last):null }; }) } };
  });
}
function userRecs(id){
  return Promise.all([ api("GET","/rest/v1/profiles?select=id,username,role,created_at&id=eq."+encodeURIComponent(id)), api("GET","/rest/v1/records?select=*&user_id=eq."+encodeURIComponent(id)+"&order=created_at.desc&limit=200") ]).then(function(a){
    if(!a[0].ok) return a[0]; if(!a[1].ok) return a[1];
    var u=a[0].json[0]; if(!u) return { ok:false, status:404, json:{ error:"그 회원은 없어요" } };
    return { ok:true, status:200, json:{ user:{ id:u.id, username:u.username, role:u.role, createdAt:localIso(u.created_at) }, records:a[1].json.map(toRec) } };
  });
}
function oreums(){
  return Promise.all([ api("GET","/rest/v1/oreums?select=*&order=sort.asc"), api("GET","/rest/v1/constellations?select=id,name&order=sort.asc") ]).then(function(a){
    if(!a[0].ok) return a[0]; if(!a[1].ok) return a[1];
    return { ok:true, status:200, json:{ oreums:a[0].json.map(toApp), constellations:a[1].json, edited:true } };
  });
}
function addOreum(b){
  if(b.confirm!==true) return Promise.resolve({ ok:false, status:400, json:{ error:"추가하기 전에 한 번 더 확인해 주세요" } });
  return api("GET","/rest/v1/oreums?select=sort&order=sort.desc&limit=1").then(function(m){
    var row = toRow(b); row.constellation = null; row.img = null; row.sort = m.ok && m.json[0] ? m.json[0].sort+1 : 0;
    return api("POST","/rest/v1/oreums", { body:row, prefer:"return=minimal" });
  });
}
function saveOreum(id, b){
  if(b.confirm!==true) return Promise.resolve({ ok:false, status:400, json:{ error:"고치기 전에 한 번 더 확인해 주세요" } });
  var row = toRow(b); delete row.id; delete row.img;
  return api("PATCH","/rest/v1/oreums?id=eq."+encodeURIComponent(id), { body:row, prefer:"return=representation" }).then(function(r){
    if(r.ok && !(r.json||[]).length) return { ok:false, status:404, json:{ error:"그 오름은 없어요" } };
    return r;
  });
}
function delOreum(id){
  return api("DELETE","/rest/v1/oreums?id=eq."+encodeURIComponent(id), { prefer:"return=representation" }).then(function(r){
    if(r.ok && !(r.json||[]).length) return { ok:false, status:404, json:{ error:"그 오름은 없어요" } };
    return r;
  });
}

var availP = null;
function available(){
  if(!configured) return Promise.resolve(false);
  if(!availP) availP = raw("GET", "/auth/v1/settings").then(function(r){ return r.ok; });
  return availP;
}

window.OreumDB = { configured:configured, loadOreums:loadOreums };
window.OreumAuth = {
  available:available,
  token:function(){ return get(K.at); },
  uid:function(){ return get(K.uid); },
  mode:function(){ return get(K.md); },
  setMode:function(m){ set(K.md, m); },
  clear:function(){ clearSession(); set(K.md, null); },
  signup:signup, login:login, logout:logout,
  me:function(){ return profile(); },
  save:save, list:list, open:open, remove:remove, deleteAccount:deleteAccount,
  stars:stars, addStar:addStar, removeStar:removeStar,
  admin:{ stats:adminOnly(stats), users:adminOnly(users), userRecs:adminOnly(userRecs), oreums:adminOnly(oreums),
          addOreum:adminOnly(addOreum), saveOreum:adminOnly(saveOreum), delOreum:adminOnly(delOreum) }
};
})();
