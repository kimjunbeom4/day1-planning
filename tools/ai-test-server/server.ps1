# Orum Byeoljari - local AI test server (127.0.0.1 only)
# - Serves docs/ as a static site
# - POST /api/story, /api/pick : saves the request to queue/req-<id>.json and waits until
#   queue/res-<id>.json appears (written by the AI sub-agent), then returns it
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
      if (($path -eq "/api/story" -or $path -eq "/api/pick") -and $ctx.Request.HttpMethod -eq "POST") {
        $body = (New-Object IO.StreamReader($ctx.Request.InputStream, $utf8)).ReadToEnd()
        $id = (Get-Date -Format "HHmmss") + "-" + (Get-Random -Maximum 9999).ToString("0000")
        [IO.File]::WriteAllText((Join-Path $Queue "req-$id.json"), $body, $utf8)
        $kind = $path.Substring(5)
        $pending[$id] = @{ ctx = $ctx; t0 = Get-Date; kind = $kind }
        Write-Host "[$(Get-Date -Format T)] $kind request $id queued (waiting for AI agent)"
      }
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
    } catch { Send-Json $ctx 500 "{""error"":""server""}" }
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
