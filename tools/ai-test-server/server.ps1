# Orum Byeoljari - local AI test server (127.0.0.1 only)
# - Serves docs/ as a static site
# - POST /api/story, /api/pick, /api/chat : saves the request to queue/req-<id>.json and waits until
#   queue/res-<id>.json appears (written by the AI sub-agent), then returns it
# - POST /api/signup, /api/login, /api/logout; GET /api/me; /api/records (POST/GET/DELETE); DELETE /api/account
#   accounts and records are kept in tools/ai-test-server/userdata/*.json (git-ignored)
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

function Handle-Auth($ctx, [string]$path) {
  if ($path -notmatch '^/api/(signup|login|logout|me|records|account)(/|$)') { return $false }
  $m = $ctx.Request.HttpMethod

  if ($path -eq "/api/signup" -and $m -eq "POST") {
    $b = Read-Body $ctx; if ($null -eq $b) { Reply $ctx 400 @{ error = "요청이 올바르지 않아요" }; return $true }
    $name = [string](G $b "username"); $pw = [string](G $b "password")
    if ($name -cnotmatch '^[a-z0-9_]{4,20}$') { Reply $ctx 400 @{ error = "아이디는 영문 소문자·숫자·밑줄 4~20자로 만들어 주세요" }; return $true }
    if ($pw.Length -lt 8 -or $pw.Length -gt 64) { Reply $ctx 400 @{ error = "비밀번호는 8~64자로 만들어 주세요" }; return $true }
    $users = Read-Store $UsersFile "users"
    if (@($users | Where-Object { (G $_ "username") -eq $name }).Count -gt 0) { Reply $ctx 409 @{ error = "이미 있는 아이디예요" }; return $true }
    $salt = New-Bytes 16; $hash = Get-Pbkdf2 $pw $salt $Iter
    $u = [ordered]@{ id = "u_" + (-join ((New-Bytes 8) | ForEach-Object { $_.ToString("x2") })); username = $name; algo = "PBKDF2-SHA256"; iterations = $Iter
                     salt = [Convert]::ToBase64String($salt); hash = [Convert]::ToBase64String($hash); createdAt = (Get-Date).ToString("s") }
    [void]$users.Add($u); Write-Store $UsersFile "users" $users
    Reply $ctx 201 @{ ok = $true; username = $name; token = (New-Token $u) }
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
    Reply $ctx 200 @{ ok = $true; username = $name; token = (New-Token $u) }
    return $true
  }

  if ($path -eq "/api/logout" -and $m -eq "POST") {
    $h = $ctx.Request.Headers["Authorization"]; if ($h -and $h.StartsWith("Bearer ")) { $Sessions.Remove($h.Substring(7)) }
    Reply $ctx 200 @{ ok = $true }; return $true
  }

  $s = Get-Session $ctx
  if ($null -eq $s) { Reply $ctx 401 @{ error = "로그인이 필요해요" }; return $true }

  if ($path -eq "/api/me" -and $m -eq "GET") { Reply $ctx 200 @{ username = $s.username }; return $true }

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
