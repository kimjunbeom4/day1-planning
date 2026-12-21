# Orum Byeoljari - local AI test server (127.0.0.1 only)
# - Serves docs/ as a static site
# - POST /api/story, /api/pick, /api/chat : saves the request to queue/req-<id>.json and waits until
#   queue/res-<id>.json appears (written by the AI sub-agent), then returns it
# - POST /api/signup, /api/login, /api/logout; GET /api/me; /api/records (POST/GET/DELETE); DELETE /api/account
#   accounts and records are kept in tools/ai-test-server/userdata/*.json (git-ignored)
#   /api/admin/* (stats, users, users/{id}/records, oreums CRUD): admin only, role re-checked on every request
# - GET  /api/status : how many requests are waiting
# No API key is used anywhere. Stop with Ctrl+C (or stop the preview).
param(
  [int]$Port = 8765,
  [int]$WaitSec = 300
)
$ErrorActionPreference = "Stop"
$Here  = Split-Path -Parent $MyInvocation.MyCommand.Path
$Root  = [IO.Path]::GetFullPath((Join-Path $Here "..\..\docs"))
$Queue = Join-Path $Here "queue"
$Done  = Join-Path $Queue "done"
New-Item -ItemType Directory -Force $Queue, $Done | Out-Null
Remove-Item (Join-Path $Queue "STOP") -ErrorAction SilentlyContinue

$types = @{ ".html"="text/html; charset=utf-8"; ".js"="text/javascript; charset=utf-8"; ".json"="application/json; charset=utf-8";
            ".md"="text/markdown; charset=utf-8"; ".svg"="image/svg+xml"; ".css"="text/css; charset=utf-8"; ".png"="image/png"; ".ico"="image/x-icon" }
$utf8 = New-Object Text.UTF8Encoding $false

function Send-Bytes($ctx, [int]$code, [string]$type, [byte[]]$bytes){
  try {
    $ctx.Response.StatusCode = $code
    $ctx.Response.ContentType = $type
    $ctx.Response.Headers["Cache-Control"] = "no-store"
    $ctx.Response.OutputStream.Write($bytes, 0, $bytes.Length)
  } catch {} finally { try { $ctx.Response.Close() } catch {} }
}
function Send-Json($ctx, [int]$code, [string]$json){ Send-Bytes $ctx $code "application/json; charset=utf-8" ($utf8.GetBytes($json)) }

# ---------- accounts and records (userdata/*.json, never committed) ----------
# Passwords are stored only as PBKDF2-SHA256 hashes (per-user random salt). Records belong to one userId.
# Login tokens live in server memory only (12 h); restarting the server logs everybody out.
Add-Type -AssemblyName System.Web.Extensions
$js = New-Object System.Web.Script.Serialization.JavaScriptSerializer
$js.MaxJsonLength = 4194304
$UserDir = Join-Path $Here "userdata"
New-Item -ItemType Directory -Force $UserDir | Out-Null
$UsersFile = Join-Path $UserDir "users.json"
$RecFile   = Join-Path $UserDir "records.json"
$Sessions  = @{}      # token -> @{ userId; username; exp }
$Fails     = @{}      # username -> @{ n; until }
$Iter      = 100000
$MaxRecords = 200
$rng = [Security.Cryptography.RandomNumberGenerator]::Create()

function G($d, [string]$k) { if ($d -is [System.Collections.IDictionary] -and (@($d.Keys) -contains $k)) { return $d[$k] } else { return $null } }
function New-Bytes([int]$n) { $b = New-Object byte[] $n; $rng.GetBytes($b); return ,$b }
function Get-Pbkdf2([string]$pw, [byte[]]$salt, [int]$iter) {
  $d = New-Object Security.Cryptography.Rfc2898DeriveBytes($pw, $salt, $iter, [Security.Cryptography.HashAlgorithmName]::SHA256)
  try { return ,$d.GetBytes(32) } finally { $d.Dispose() }
}
function Test-Same([byte[]]$a, [byte[]]$b) {
  if ($a.Length -ne $b.Length) { return $false }
  $x = 0; for ($i = 0; $i -lt $a.Length; $i++) { $x = $x -bor ($a[$i] -bxor $b[$i]) }
  return ($x -eq 0)
}
function Read-Store([string]$file, [string]$key) {
  $list = New-Object System.Collections.ArrayList
  if (Test-Path $file) {
    $t = [IO.File]::ReadAllText($file, $utf8)
    if ($t.Trim()) { $o = $js.DeserializeObject($t); foreach ($x in (G $o $key)) { [void]$list.Add($x) } }
  }
  return ,$list
}
function Write-Store([string]$file, [string]$key, $list) {
  $lines = New-Object System.Collections.ArrayList
  foreach ($x in $list) { [void]$lines.Add("  " + $js.Serialize($x)) }
  $txt = "{`n `"$key`": [`n" + ($lines -join ",`n") + "`n ]`n}`n"
  $tmp = $file + ".tmp"
  [IO.File]::WriteAllText($tmp, $txt, $utf8)
  Move-Item $tmp $file -Force
}
function Reply($ctx, [int]$code, $obj) { Send-Json $ctx $code ($js.Serialize($obj)) }
function Read-Body($ctx) {
  if ($ctx.Request.ContentLength64 -gt 65536) { return $null }
  $t = (New-Object IO.StreamReader($ctx.Request.InputStream, $utf8)).ReadToEnd()
  if (-not $t.Trim()) { return @{} }
  try { return $js.DeserializeObject($t) } catch { return $null }
}
function Get-Session($ctx) {
  $h = $ctx.Request.Headers["Authorization"]
  if ($h -and $h.StartsWith("Bearer ")) {
    $t = $h.Substring(7); $s = $Sessions[$t]
    if ($s) { if ($s.exp -gt (Get-Date)) { return $s } else { $Sessions.Remove($t) } }
  }
  return $null
}
function New-Token($u) {
  $tok = -join ((New-Bytes 32) | ForEach-Object { $_.ToString("x2") })
  $Sessions[$tok] = @{ userId = (G $u "id"); username = (G $u "username"); exp = (Get-Date).AddHours(12) }
  return $tok
}
function Clean-List($v, [int]$max) {
  $out = @(); foreach ($s in @($v)) { if ($out.Count -ge $max) { break }; $t = ([string]$s) -replace '[<>]', ''; if ($t.Length -gt 80) { $t = $t.Substring(0, 80) }; if ($t) { $out += $t } }
  return ,$out
}
function Clean-Record($b) {
  $in = G $b "input"
  if (-not ($in -is [System.Collections.IDictionary])) { return $null }
  $age = [string](G $in "age"); $walk = 0 + (G $in "walk"); $tr = [string](G $in "transport"); $wh = [string](G $in "when"); $area = [string](G $in "area")
  $wea = [string](G $b "weather")
  if (@("4-6", "7-9", "10+", "adult") -notcontains $age) { return $null }
  if (@(30, 60, 120) -notcontains $walk) { return $null }
  if (@("car", "bus", "taxi") -notcontains $tr) { return $null }
  if (@("morning", "afternoon") -notcontains $wh) { return $null }
  if (@("동쪽", "서쪽", "제주시", "서귀포") -notcontains $area) { return $null }
  if (@("sun", "after", "rain") -notcontains $wea) { return $null }
  $res = @()
  foreach ($r in @(G $b "results")) {
    if ($res.Count -ge 3) { break }
    if (-not ($r -is [System.Collections.IDictionary])) { continue }
    $id = [string](G $r "id"); $nm = ([string](G $r "name")) -replace '[<>]', ''
    if ($id -notmatch '^[a-z0-9_-]{1,40}$' -or -not $nm -or $nm.Length -gt 30) { continue }
    $res += [ordered]@{ rank = ($res.Count + 1); id = $id; name = $nm; score = [int](G $r "score"); plus = (Clean-List (G $r "plus") 10); minus = (Clean-List (G $r "minus") 10) }
  }
  if ($res.Count -eq 0) { return $null }
  $rx = G $b "relaxed"; $relaxed = $null; if ($null -ne $rx -and (@(30, 60, 120) -contains (0 + $rx))) { $relaxed = 0 + $rx }
  return [ordered]@{ input = [ordered]@{ age = $age; walk = $walk; transport = $tr; when = $wh; area = $area }; weather = $wea; results = $res; relaxed = $relaxed }
}

# ---------- admin (role "admin") ----------
# Admin accounts can NOT be created by sign-up (it always makes role "user").
# Promote an existing account on this computer with tools/ai-test-server/make-admin.ps1.
# EVERY /api/admin/* request re-reads users.json and checks the role again (the token alone is never enough).
$OreumsSrc  = Join-Path $Root "app\data\oreums.json"   # original file in the repo (admin never edits it)
$OreumsFile = Join-Path $UserDir "oreums.json"         # admin-edited copy; served instead of the original when it exists
$AreaList = @("동쪽", "서쪽", "제주시", "서귀포"); $LvlList = @("쉬운 길", "보통 길", "어려운 길")

function Role-Of($u) { if ((G $u "role") -eq "admin") { return "admin" } else { return "user" } }
function Require-Admin($ctx) {
  $s = Get-Session $ctx
  if ($null -eq $s) { Reply $ctx 401 @{ error = "로그인이 필요해요" }; return $null }
  $u = @((Read-Store $UsersFile "users") | Where-Object { (G $_ "id") -eq $s.userId }) | Select-Object -First 1
  if ($null -eq $u -or (Role-Of $u) -ne "admin") { Reply $ctx 403 @{ error = "관리자만 쓸 수 있어요" }; return $null }
  return $s
}
function Read-OreumDoc() {
  $f = $OreumsSrc; if (Test-Path $OreumsFile) { $f = $OreumsFile }
  return $js.DeserializeObject([IO.File]::ReadAllText($f, $utf8))
}
function Write-OreumDoc($doc) {
  $parts = New-Object System.Collections.ArrayList
  foreach ($k in $doc.Keys) { if ($k -ne "oreums") { [void]$parts.Add(" " + $js.Serialize([string]$k) + ": " + $js.Serialize($doc[$k])) } }
  $lines = New-Object System.Collections.ArrayList
  foreach ($o in $doc["oreums"]) { [void]$lines.Add("  " + $js.Serialize($o)) }
  [void]$parts.Add(" `"oreums`": [`n" + ($lines -join ",`n") + "`n ]")
  $txt = "{`n" + ($parts -join ",`n") + "`n}`n"
  if (Test-Path $OreumsFile) { Copy-Item $OreumsFile ($OreumsFile + ".bak") -Force }
  $tmp = $OreumsFile + ".tmp"; [IO.File]::WriteAllText($tmp, $txt, $utf8); Move-Item $tmp $OreumsFile -Force
}
function Bad([string]$m) { return @{ ok = $false; error = $m } }
function To-Num($v) { if ($v -is [int] -or $v -is [long] -or $v -is [decimal] -or $v -is [double]) { return [double]$v } else { return $null } }
function Pick-Set($v, $allowed) {
  $out = @(); foreach ($x in @($v)) { if ($allowed -contains $x -and $out -notcontains $x) { $out += $x } }
  return ,$out
}
function Build-Oreum($b, $base, $doc) {
  $f = [ordered]@{}
  foreach ($k in @("id", "img", "name", "area", "lat", "lng", "h", "t", "lvl", "fam", "park", "wc", "bus", "stairs", "reserve", "crowd", "notice", "constellation", "desc", "tags", "match", "status")) {
    if ($b -is [System.Collections.IDictionary] -and (@($b.Keys) -contains $k)) { $f[$k] = $b[$k] } elseif ($base) { $f[$k] = G $base $k } else { $f[$k] = $null }
  }
  if ($base) { $f["id"] = G $base "id"; $f["constellation"] = G $base "constellation"; $f["img"] = G $base "img" } else { $f["constellation"] = $null }
  if ([string]$f["id"] -cnotmatch '^[a-z0-9_]{2,30}$') { return (Bad "아이디(id)는 영문 소문자·숫자·밑줄 2~30자로 써 주세요") }
  if ($null -ne $f["img"] -and [string]$f["img"] -cnotmatch '^images/[A-Za-z0-9._-]{1,60}\.png$') { return (Bad "그림 경로가 올바르지 않아요") }
  $nm = ([string]$f["name"]).Trim() -replace '[<>]', ''
  if (-not $nm -or $nm.Length -gt 30) { return (Bad "오름 이름은 1~30자로 써 주세요") }
  $f["name"] = $nm
  if ($AreaList -notcontains [string]$f["area"]) { return (Bad "지역은 동쪽·서쪽·제주시·서귀포 중에서 골라 주세요") }
  if ($LvlList -notcontains [string]$f["lvl"]) { return (Bad "길 난이도는 쉬운 길·보통 길·어려운 길 중에서 골라 주세요") }
  $lat = To-Num $f["lat"]; $lng = To-Num $f["lng"]
  if ($null -eq $lat -or $lat -lt 33.0 -or $lat -gt 33.7) { return (Bad "위도는 33.0~33.7 사이로 써 주세요") }
  if ($null -eq $lng -or $lng -lt 126.1 -or $lng -gt 127.0) { return (Bad "경도는 126.1~127.0 사이로 써 주세요") }
  $f["lat"] = [math]::Round($lat, 2); $f["lng"] = [math]::Round($lng, 2)
  $h = To-Num $f["h"]; $t = To-Num $f["t"]
  if ($null -eq $h -or $h -lt 0 -or $h -gt 2000) { return (Bad "높이는 0~2000m로 써 주세요") }
  if ($null -eq $t -or $t -lt 5 -or $t -gt 300) { return (Bad "왕복 시간은 5~300분으로 써 주세요") }
  $f["h"] = [int]$h; $f["t"] = [int]$t
  if ($f["fam"] -isnot [bool] -or $f["reserve"] -isnot [bool]) { return (Bad "가족 코스와 예약 필요는 예/아니오로 골라 주세요") }
  $lab = @{ park = "주차장"; wc = "화장실"; stairs = "계단 메모"; crowd = "붐비는 때"; notice = "알림"; desc = "설명" }
  foreach ($k in @("park", "wc", "stairs", "crowd", "notice")) {
    $v = $f[$k]; if ($null -eq $v -or ([string]$v).Trim() -eq "") { $f[$k] = $null } else { $s = ([string]$v).Trim() -replace '[<>]', ''; if ($s.Length -gt 60) { return (Bad "$($lab[$k])는 60자 안으로 써 주세요") }; $f[$k] = $s }
  }
  if ($null -eq $f["bus"] -or ([string]$f["bus"]).Trim() -eq "") { $f["bus"] = $null } else { $bn = To-Num $f["bus"]; if ($null -eq $bn -or $bn -lt 0 -or $bn -gt 120) { return (Bad "버스 정류장까지 걷는 시간은 0~120분으로 써 주세요") }; $f["bus"] = [int]$bn }
  $d = ([string]$f["desc"]).Trim() -replace '[<>]', ''
  if (-not $d -or $d.Length -gt 120) { return (Bad "설명은 1~120자로 써 주세요") }
  $f["desc"] = $d
  $tg = @(); foreach ($x in @($f["tags"])) { $s = ([string]$x).Trim() -replace '[<>]', ''; if ($s -and $s.Length -le 20 -and $tg.Count -lt 10 -and $tg -notcontains $s) { $tg += $s } }
  $f["tags"] = $tg
  if (@("확인 필요", "확인함") -notcontains [string]$f["status"]) { return (Bad "상태는 확인 필요·확인함 중에서 골라 주세요") }
  $mi = $f["match"]; if ($mi -isnot [System.Collections.IDictionary]) { return (Bad "고르기 조건(match)이 없어요") }
  $ages = Pick-Set (G $mi "ages") @("4-6", "7-9", "10+", "adult")
  $walk = @(); foreach ($x in @(G $mi "walk")) { $n = To-Num $x; if ($null -ne $n -and @(30, 60, 120) -contains [int]$n -and $walk -notcontains [int]$n) { $walk += [int]$n } }
  $tr = Pick-Set (G $mi "transport") @("car", "bus", "taxi"); $wh = Pick-Set (G $mi "when") @("morning", "afternoon")
  if ($ages.Count -eq 0 -or $walk.Count -eq 0 -or $tr.Count -eq 0 -or $wh.Count -eq 0) { return (Bad "고르기 조건은 항목마다 하나 이상 골라 주세요") }
  if (@("ok", "careful", "avoid") -notcontains [string](G $mi "rain")) { return (Bad "비 올 때는 ok·careful·avoid 중에서 골라 주세요") }
  $f["match"] = [ordered]@{ ages = $ages; walk = $walk; transport = $tr; when = $wh; rain = [string](G $mi "rain") }
  return @{ ok = $true; v = $f }
}
function Count-Add($h, $k) { $key = [string]$k; if ($h.Contains($key)) { $h[$key] = $h[$key] + 1 } else { $h[$key] = 1 } }

function Handle-Admin($ctx, [string]$path) {
  $adm = Require-Admin $ctx; if ($null -eq $adm) { return $true }
  $m = $ctx.Request.HttpMethod

  if ($path -eq "/api/admin/stats" -and $m -eq "GET") {
    $users = Read-Store $UsersFile "users"; $recs = Read-Store $RecFile "records"; $doc = Read-OreumDoc
    $admins = @($users | Where-Object { (Role-Of $_) -eq "admin" }).Count
    $top = [ordered]@{}; $age = [ordered]@{}; $tr = [ordered]@{}; $area = [ordered]@{}; $walk = [ordered]@{}; $when = [ordered]@{}; $wea = [ordered]@{}
    $owners = @{}; $byDay = [ordered]@{}; $sgn = [ordered]@{}
    for ($i = 6; $i -ge 0; $i--) { $d = (Get-Date).AddDays(-$i).ToString("MM-dd"); $byDay[$d] = 0; $sgn[$d] = 0 }
    foreach ($r in $recs) {
      $owners[[string](G $r "userId")] = 1; $in = G $r "input"
      Count-Add $age (G $in "age"); Count-Add $tr (G $in "transport"); Count-Add $area (G $in "area"); Count-Add $walk (G $in "walk"); Count-Add $when (G $in "when"); Count-Add $wea (G $r "weather")
      $rs = @(G $r "results"); if ($rs.Count -gt 0) { Count-Add $top (G $rs[0] "name") }
      $d = ([string](G $r "createdAt")); if ($d.Length -ge 10) { $d = $d.Substring(5, 5); if ($byDay.Contains($d)) { $byDay[$d] = $byDay[$d] + 1 } }
    }
    foreach ($u in $users) { $d = ([string](G $u "createdAt")); if ($d.Length -ge 10) { $d = $d.Substring(5, 5); if ($sgn.Contains($d)) { $sgn[$d] = $sgn[$d] + 1 } } }
    $topList = @(); foreach ($k in ($top.Keys | Sort-Object { -$top[$_] } | Select-Object -First 5)) { $topList += [ordered]@{ name = [string]$k; count = [int]$top[$k] } }
    $avg = 0; if ($users.Count) { $avg = [math]::Round($recs.Count / $users.Count, 1) }
    $unchecked = @($doc["oreums"] | Where-Object { (G $_ "status") -ne "확인함" }).Count
    Reply $ctx 200 ([ordered]@{ users = [int]$users.Count; admins = [int]$admins; normal = [int]($users.Count - $admins); records = [int]$recs.Count; usersWithRecords = [int]$owners.Count
      avgPerUser = [double]$avg; topPicks = $topList
      input = [ordered]@{ age = $age; transport = $tr; area = $area; walk = $walk; when = $when; weather = $wea }; recordsByDay = $byDay; signupsByDay = $sgn
      oreums = [int]@($doc["oreums"]).Count; oreumsUnchecked = [int]$unchecked; oreumsEdited = [bool](Test-Path $OreumsFile) })
    return $true
  }

  if ($path -eq "/api/admin/users" -and $m -eq "GET") {
    $users = Read-Store $UsersFile "users"; $recs = Read-Store $RecFile "records"; $out = @()
    foreach ($u in $users) {
      $mine = @($recs | Where-Object { (G $_ "userId") -eq (G $u "id") })
      $last = $null; foreach ($r in $mine) { $c = G $r "createdAt"; if ($null -eq $last -or $c -gt $last) { $last = $c } }
      $out += [ordered]@{ id = (G $u "id"); username = (G $u "username"); role = (Role-Of $u); createdAt = (G $u "createdAt"); records = $mine.Count; lastRecordAt = $last }
    }
    Reply $ctx 200 @{ users = $out }; return $true
  }

  if ($path -match '^/api/admin/users/(u_[0-9a-f]+)/records$' -and $m -eq "GET") {
    $uid = $Matches[1]
    $u = @((Read-Store $UsersFile "users") | Where-Object { (G $_ "id") -eq $uid }) | Select-Object -First 1
    if ($null -eq $u) { Reply $ctx 404 @{ error = "그 회원은 없어요" }; return $true }
    $mine = @((Read-Store $RecFile "records") | Where-Object { (G $_ "userId") -eq $uid } | Sort-Object { G $_ "createdAt" } -Descending)
    $out = @(); foreach ($r in $mine) { $o = [ordered]@{}; foreach ($k in $r.Keys) { if ($k -ne "userId") { $o[$k] = $r[$k] } }; $out += $o }
    Reply $ctx 200 ([ordered]@{ user = [ordered]@{ id = $uid; username = (G $u "username"); role = (Role-Of $u); createdAt = (G $u "createdAt") }; records = $out }); return $true
  }

  if ($path -eq "/api/admin/oreums" -and $m -eq "GET") {
    $doc = Read-OreumDoc; $cs = @(); foreach ($c in @($doc["constellations"])) { $cs += [ordered]@{ id = (G $c "id"); name = (G $c "name") } }
    Reply $ctx 200 ([ordered]@{ oreums = $doc["oreums"]; constellations = $cs; edited = [bool](Test-Path $OreumsFile) }); return $true
  }

  if ($path -eq "/api/admin/oreums" -and $m -eq "POST") {
    $b = Read-Body $ctx; if ($null -eq $b) { Reply $ctx 400 @{ error = "요청이 올바르지 않아요" }; return $true }
    if ((G $b "confirm") -ne $true) { Reply $ctx 400 @{ error = "추가하기 전에 한 번 더 확인해 주세요"; needConfirm = $true }; return $true }
    $doc = Read-OreumDoc; $r = Build-Oreum $b $null $doc
    if (-not $r.ok) { Reply $ctx 400 @{ error = $r.error }; return $true }
    if (@($doc["oreums"] | Where-Object { (G $_ "id") -eq $r.v["id"] }).Count -gt 0) { Reply $ctx 409 @{ error = "이미 있는 아이디(id)예요" }; return $true }
    $list = New-Object System.Collections.ArrayList; foreach ($o in $doc["oreums"]) { [void]$list.Add($o) }; [void]$list.Add($r.v); $doc["oreums"] = $list
    Write-OreumDoc $doc; Reply $ctx 201 @{ ok = $true; id = $r.v["id"] }; return $true
  }

  if ($path -match '^/api/admin/oreums/([a-z0-9_]{2,30})$') {
    $oid = $Matches[1]; $doc = Read-OreumDoc
    $idx = -1; $i = 0; foreach ($o in $doc["oreums"]) { if ((G $o "id") -eq $oid) { $idx = $i }; $i++ }
    if ($idx -lt 0) { Reply $ctx 404 @{ error = "그 오름은 없어요" }; return $true }
    $list = New-Object System.Collections.ArrayList; foreach ($o in $doc["oreums"]) { [void]$list.Add($o) }
    if ($m -eq "PUT") {
      $b = Read-Body $ctx; if ($null -eq $b) { Reply $ctx 400 @{ error = "요청이 올바르지 않아요" }; return $true }
      if ((G $b "confirm") -ne $true) { Reply $ctx 400 @{ error = "고치기 전에 한 번 더 확인해 주세요"; needConfirm = $true }; return $true }
      $r = Build-Oreum $b $list[$idx] $doc
      if (-not $r.ok) { Reply $ctx 400 @{ error = $r.error }; return $true }
      $list[$idx] = $r.v; $doc["oreums"] = $list; Write-OreumDoc $doc; Reply $ctx 200 @{ ok = $true; id = $oid }; return $true
    }
    if ($m -eq "DELETE") {
      if ($ctx.Request.QueryString["confirm"] -ne "1") { Reply $ctx 400 @{ error = "지우기 전에 한 번 더 확인해 주세요"; needConfirm = $true }; return $true }
      if ($list.Count -le 3) { Reply $ctx 400 @{ error = "오름은 3곳 이상 남겨 두어야 해요" }; return $true }
      $list.RemoveAt($idx); $doc["oreums"] = $list
      foreach ($c in @($doc["constellations"])) { $ids = @(); foreach ($x in @(G $c "oreum_ids")) { if ([string]$x -ne $oid) { $ids += [string]$x } }; $c["oreum_ids"] = $ids }
      Write-OreumDoc $doc; Reply $ctx 200 @{ ok = $true }; return $true
    }
  }
  Reply $ctx 404 @{ error = "없는 주소예요" }; return $true
}

function Handle-Auth($ctx, [string]$path) {
  if ($path -notmatch '^/api/(signup|login|logout|me|records|account|admin)(/|$)') { return $false }
  $m = $ctx.Request.HttpMethod
  if ($path -like "/api/admin*") { return (Handle-Admin $ctx $path) }

  if ($path -eq "/api/signup" -and $m -eq "POST") {
    $b = Read-Body $ctx; if ($null -eq $b) { Reply $ctx 400 @{ error = "요청이 올바르지 않아요" }; return $true }
    $name = [string](G $b "username"); $pw = [string](G $b "password")
    if ($name -cnotmatch '^[a-z0-9_]{4,20}$') { Reply $ctx 400 @{ error = "아이디는 영문 소문자·숫자·밑줄 4~20자로 만들어 주세요" }; return $true }
    if ($pw.Length -lt 8 -or $pw.Length -gt 64) { Reply $ctx 400 @{ error = "비밀번호는 8~64자로 만들어 주세요" }; return $true }
    $users = Read-Store $UsersFile "users"
    if (@($users | Where-Object { (G $_ "username") -eq $name }).Count -gt 0) { Reply $ctx 409 @{ error = "이미 있는 아이디예요" }; return $true }
    $salt = New-Bytes 16; $hash = Get-Pbkdf2 $pw $salt $Iter
    $u = [ordered]@{ id = "u_" + (-join ((New-Bytes 8) | ForEach-Object { $_.ToString("x2") })); username = $name; role = "user"; algo = "PBKDF2-SHA256"; iterations = $Iter
                     salt = [Convert]::ToBase64String($salt); hash = [Convert]::ToBase64String($hash); createdAt = (Get-Date).ToString("s") }
    [void]$users.Add($u); Write-Store $UsersFile "users" $users
    Reply $ctx 201 @{ ok = $true; username = $name; role = "user"; token = (New-Token $u) }
    return $true
  }

  if ($path -eq "/api/login" -and $m -eq "POST") {
    $b = Read-Body $ctx; if ($null -eq $b) { Reply $ctx 400 @{ error = "요청이 올바르지 않아요" }; return $true }
    $name = ([string](G $b "username")).ToLower(); $pw = [string](G $b "password")
    $f = $Fails[$name]
    if ($f -and $f.until -gt (Get-Date)) { Reply $ctx 429 @{ error = "여러 번 틀렸어요. " + [int]($f.until - (Get-Date)).TotalSeconds + "초 뒤에 다시 해 주세요" }; return $true }
    $u = @((Read-Store $UsersFile "users") | Where-Object { (G $_ "username") -eq $name }) | Select-Object -First 1
    $ok = $false
    if ($u) { $h = Get-Pbkdf2 $pw ([Convert]::FromBase64String((G $u "salt"))) ([int](G $u "iterations")); $ok = Test-Same $h ([Convert]::FromBase64String((G $u "hash"))) }
    else { $null = Get-Pbkdf2 $pw (New-Bytes 16) $Iter }
    if (-not $ok) {
      if (-not $f) { $f = @{ n = 0; until = [DateTime]::MinValue } }
      $f.n = $f.n + 1; if ($f.n -ge 5) { $f.n = 0; $f.until = (Get-Date).AddSeconds(60) }
      $Fails[$name] = $f
      Reply $ctx 401 @{ error = "아이디 또는 비밀번호가 맞지 않아요" }; return $true
    }
    $Fails.Remove($name)
    Reply $ctx 200 @{ ok = $true; username = $name; role = (Role-Of $u); token = (New-Token $u) }
    return $true
  }

  if ($path -eq "/api/logout" -and $m -eq "POST") {
    $h = $ctx.Request.Headers["Authorization"]; if ($h -and $h.StartsWith("Bearer ")) { $Sessions.Remove($h.Substring(7)) }
    Reply $ctx 200 @{ ok = $true }; return $true
  }

  $s = Get-Session $ctx
  if ($null -eq $s) { Reply $ctx 401 @{ error = "로그인이 필요해요" }; return $true }

  if ($path -eq "/api/me" -and $m -eq "GET") { $cu = @((Read-Store $UsersFile "users") | Where-Object { (G $_ "id") -eq $s.userId }) | Select-Object -First 1; Reply $ctx 200 @{ username = $s.username; role = (Role-Of $cu) }; return $true }

  if ($path -eq "/api/account" -and $m -eq "DELETE") {
    $users = Read-Store $UsersFile "users"; $keep = New-Object System.Collections.ArrayList
    foreach ($u in $users) { if ((G $u "id") -ne $s.userId) { [void]$keep.Add($u) } }
    Write-Store $UsersFile "users" $keep
    $recs = Read-Store $RecFile "records"; $keepR = New-Object System.Collections.ArrayList
    foreach ($r in $recs) { if ((G $r "userId") -ne $s.userId) { [void]$keepR.Add($r) } }
    Write-Store $RecFile "records" $keepR
    foreach ($k in @($Sessions.Keys)) { if ($Sessions[$k].userId -eq $s.userId) { $Sessions.Remove($k) } }
    Reply $ctx 200 @{ ok = $true }; return $true
  }

  if ($path -eq "/api/records" -and $m -eq "POST") {
    $b = Read-Body $ctx; $c = $null; if ($null -ne $b) { $c = Clean-Record $b }
    if ($null -eq $c) { Reply $ctx 400 @{ error = "저장할 기록이 올바르지 않아요" }; return $true }
    $recs = Read-Store $RecFile "records"
    if (@($recs | Where-Object { (G $_ "userId") -eq $s.userId }).Count -ge $MaxRecords) { Reply $ctx 400 @{ error = "기록이 가득 찼어요. 오래된 기록을 지워 주세요" }; return $true }
    $rec = [ordered]@{ id = "r_" + (Get-Date).ToString("yyyyMMddHHmmss") + "_" + (-join ((New-Bytes 2) | ForEach-Object { $_.ToString("x2") })); userId = $s.userId; createdAt = (Get-Date).ToString("s") }
    foreach ($k in $c.Keys) { $rec[$k] = $c[$k] }
    [void]$recs.Add($rec); Write-Store $RecFile "records" $recs
    Reply $ctx 201 @{ ok = $true; id = $rec.id }; return $true
  }

  if ($path -eq "/api/records" -and $m -eq "GET") {
    $mine = @((Read-Store $RecFile "records") | Where-Object { (G $_ "userId") -eq $s.userId } | Sort-Object { G $_ "createdAt" } -Descending)
    $out = @(); foreach ($r in $mine) { $rs = @(G $r "results"); $out += [ordered]@{ id = (G $r "id"); createdAt = (G $r "createdAt"); input = (G $r "input"); top = (G $rs[0] "name"); topScore = (G $rs[0] "score"); count = $rs.Count } }
    Reply $ctx 200 @{ records = $out }; return $true
  }

  if ($path -match '^/api/records/(r_[0-9a-z_]+)$') {
    $rid = $Matches[1]
    $recs = Read-Store $RecFile "records"
    $hit = @($recs | Where-Object { (G $_ "id") -eq $rid -and (G $_ "userId") -eq $s.userId }) | Select-Object -First 1
    if ($null -eq $hit) { Reply $ctx 404 @{ error = "그 기록은 없어요" }; return $true }
    if ($m -eq "GET") { $o = [ordered]@{}; foreach ($k in $hit.Keys) { if ($k -ne "userId") { $o[$k] = $hit[$k] } }; Reply $ctx 200 $o; return $true }
    if ($m -eq "DELETE") {
      $keep = New-Object System.Collections.ArrayList
      foreach ($r in $recs) { if (-not ((G $r "id") -eq $rid -and (G $r "userId") -eq $s.userId)) { [void]$keep.Add($r) } }
      Write-Store $RecFile "records" $keep; Reply $ctx 200 @{ ok = $true }; return $true
    }
  }
  Reply $ctx 404 @{ error = "없는 주소예요" }; return $true
}

$l = New-Object Net.HttpListener
$l.Prefixes.Add("http://127.0.0.1:$Port/")
$l.Prefixes.Add("http://localhost:$Port/")
$l.Start()
Write-Host "AI test server: http://127.0.0.1:$Port/app/?ai=local"
Write-Host "docs root: $Root"
Write-Host "queue:     $Queue"

$pending = @{}          # id -> @{ ctx; t0 }
$next = $l.GetContextAsync()
while ($l.IsListening) {
  # 1) new request?
  if ($next.Wait(250)) {
    $ctx = $next.Result
    $next = $l.GetContextAsync()
    $path = [Uri]::UnescapeDataString($ctx.Request.Url.AbsolutePath)
    try {
      if (($path -eq "/api/story" -or $path -eq "/api/pick" -or $path -eq "/api/chat") -and $ctx.Request.HttpMethod -eq "POST") {
        $body = (New-Object IO.StreamReader($ctx.Request.InputStream, $utf8)).ReadToEnd()
        $id = (Get-Date -Format "HHmmss") + "-" + (Get-Random -Maximum 9999).ToString("0000")
        [IO.File]::WriteAllText((Join-Path $Queue "req-$id.json"), $body, $utf8)
        $kind = $path.Substring(5)
        $pending[$id] = @{ ctx = $ctx; t0 = Get-Date; kind = $kind }
        Write-Host "[$(Get-Date -Format T)] $kind request $id queued (waiting for AI agent)"
      }
      elseif (@(Handle-Auth $ctx $path) -contains $true) { }
      elseif ($path -eq "/app/data/oreums.json" -and (Test-Path $OreumsFile)) { Send-Bytes $ctx 200 "application/json; charset=utf-8" ([IO.File]::ReadAllBytes($OreumsFile)) }
      elseif ($path -eq "/api/status") {
        $n = @(Get-ChildItem $Queue -Filter "req-*.json").Count + @(Get-ChildItem $Queue -Filter "work-*.json").Count
        Send-Json $ctx 200 ("{""pending"":" + $pending.Count + ",""queued_files"":" + $n + "}")
      }
      else {
        $rel = $path.TrimStart('/')
        $f = [IO.Path]::GetFullPath((Join-Path $Root $rel))
        if (Test-Path $f -PathType Container) { $f = Join-Path $f "index.html" }
        if ($f.StartsWith($Root) -and (Test-Path $f -PathType Leaf)) {
          $ext = [IO.Path]::GetExtension($f).ToLower()
          $t = $types[$ext]; if (-not $t) { $t = "application/octet-stream" }
          Send-Bytes $ctx 200 $t ([IO.File]::ReadAllBytes($f))
        } else { Send-Bytes $ctx 404 "text/plain" ($utf8.GetBytes("not found")) }
      }
    } catch { Write-Host "[$(Get-Date -Format T)] ERROR $path : $($_.Exception.Message) (line $($_.InvocationInfo.ScriptLineNumber))"; Send-Json $ctx 500 "{""error"":""server""}" }
  }
  # 2) answers ready? timed out?
  foreach ($id in @($pending.Keys)) {
    $res = Join-Path $Queue "res-$id.json"
    $p = $pending[$id]
    if (Test-Path $res) {
      Start-Sleep -Milliseconds 100
      $json = [IO.File]::ReadAllText($res, $utf8)
      Send-Json $p.ctx 200 $json
      Get-ChildItem $Queue -Filter "*-$id.json" | Move-Item -Destination $Done -Force
      $pending.Remove($id)
      Write-Host "[$(Get-Date -Format T)] $($p.kind) $id answered in $([int]((Get-Date) - $p.t0).TotalSeconds)s"
    }
    elseif (((Get-Date) - $p.t0).TotalSeconds -gt $WaitSec) {
      Send-Json $p.ctx 504 "{""error"":""timeout""}"
      $pending.Remove($id)
      Write-Host "[$(Get-Date -Format T)] $($p.kind) $id timed out"
    }
  }
}
