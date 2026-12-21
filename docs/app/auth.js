/* ==========================================================
   오름 별자리 — 가입·로그인·내 기록 (auth.js)
   ----------------------------------------------------------
   서버(내 컴퓨터 테스트 서버 tools/ai-test-server)와 말하는 일만 해요. 화면은 index.html이 그려요.
   - 로그인표(토큰)만 이 탭의 sessionStorage에 둬요. 기록은 브라우저에 저장하지 않아요.
   - '로그인 없이 쓰기'를 고르면 어떤 기록도 서버로 보내지 않아요.
   - GitHub Pages(공개 사이트)에는 서버가 없어서 available()이 false → 로그인은 꺼져요.
   모든 호출은 {ok, status, json}으로 끝나요 (예외를 밖으로 던지지 않아요).
   ========================================================== */
(function(){
"use strict";
var TK = "oreum.token", MD = "oreum.mode";
function get(k){ try{ return window.sessionStorage.getItem(k); }catch(e){ return null; } }
function set(k, v){ try{ if(v==null) window.sessionStorage.removeItem(k); else window.sessionStorage.setItem(k, v); }catch(e){} }

function call(method, url, body){
  var h = { "Content-Type":"application/json" }, t = get(TK);
  if(t) h["Authorization"] = "Bearer "+t;
  return fetch(url, { method:method, headers:h, body: body ? JSON.stringify(body) : undefined })
    .then(function(r){ return r.text().then(function(tx){
      var j = null; try{ j = JSON.parse(tx); }catch(e){}
      if(r.status===401 && t && url!=="/api/login") set(TK, null);   // 로그인표가 끝났어요
      return { ok:r.ok, status:r.status, json:j };
    }); })
    .catch(function(){ return { ok:false, status:0, json:{ error:"서버에 연결하지 못했어요" } }; });
}

var availP = null;
function available(){
  if(!availP) availP = fetch("/api/status", { cache:"no-store" })
    .then(function(r){ return r.ok ? r.json() : null; })
    .then(function(j){ return !!(j && typeof j.pending==="number"); })
    .catch(function(){ return false; });
  return availP;
}
function takeToken(p){ return p.then(function(r){ if(r.ok && r.json && r.json.token){ set(TK, r.json.token); set(MD, "user"); } return r; }); }

window.OreumAuth = {
  available: available,
  token: function(){ return get(TK); },
  mode: function(){ return get(MD); },
  setMode: function(m){ set(MD, m); },
  clear: function(){ set(TK, null); set(MD, null); },
  signup: function(u, p){ return takeToken(call("POST", "/api/signup", { username:u, password:p })); },
  login:  function(u, p){ return takeToken(call("POST", "/api/login",  { username:u, password:p })); },
  logout: function(){ var p = call("POST", "/api/logout"); set(TK, null); set(MD, null); return p; },
  me:     function(){ return call("GET", "/api/me"); },
  save:   function(rec){ return call("POST", "/api/records", rec); },
  list:   function(){ return call("GET", "/api/records"); },
  open:   function(id){ return call("GET", "/api/records/"+encodeURIComponent(id)); },
  remove: function(id){ return call("DELETE", "/api/records/"+encodeURIComponent(id)); },
  deleteAccount: function(){ return call("DELETE", "/api/account").then(function(r){ if(r.ok){ set(TK, null); set(MD, null); } return r; }); }
};
})();
