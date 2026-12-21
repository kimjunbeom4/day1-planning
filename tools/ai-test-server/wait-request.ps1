# Used by the AI sub-agent. Waits for the next request (story, pick or chat) from the test server.
# Prints one of:
#   REQUEST <id>          + paths to read/write (see below)
#   NO_REQUEST            (nothing arrived within TimeoutSec)
#   STOP                  (queue/STOP exists -> the agent should finish)
# For a request it writes queue/work-<id>.txt = what the real server would send to the AI:
#   [SYSTEM]  prompts/system-prompt.md block for the request feature
#   [USER]    the request's "input" as JSON
param([int]$TimeoutSec = 150)   # under 3 minutes so the agent's tool call stays in the foreground
$Here  = Split-Path -Parent $MyInvocation.MyCommand.Path
$Queue = Join-Path $Here "queue"
$Prompt = [IO.Path]::GetFullPath((Join-Path $Here "..\..\docs\app\prompts\system-prompt.md"))
$utf8 = New-Object Text.UTF8Encoding $false
$t0 = Get-Date
while (((Get-Date) - $t0).TotalSeconds -lt $TimeoutSec) {
  if (Test-Path (Join-Path $Queue "STOP")) { "STOP"; exit 0 }
  $req = Get-ChildItem $Queue -Filter "req-*.json" -ErrorAction SilentlyContinue | Sort-Object Name | Select-Object -First 1
  if ($req) {
    $id = $req.BaseName.Substring(4)
    $body = [IO.File]::ReadAllText($req.FullName, $utf8)
    $work = Join-Path $Queue "work-$id.json"
    Move-Item $req.FullName $work -Force
    # system prompt = the block under '<!-- feature: X -->' (X = request feature) up to the next marker
    $lines = [IO.File]::ReadAllLines($Prompt, $utf8)
    $feature = ($body | ConvertFrom-Json).feature
    if (-not $feature) { $feature = "constellation_story" }
    $start = [Array]::IndexOf($lines, "<!-- feature: $feature -->")
    if ($start -lt 0) { throw "no prompt block for feature $feature" }
    $end = $lines.Length
    for ($k = $start + 1; $k -lt $lines.Length; $k++) { if ($lines[$k].StartsWith("<!-- feature:")) { $end = $k; break } }
    $system = ($lines[($start + 1)..($end - 1)] -join "`n").Trim()
    if ($system.EndsWith("---")) { $system = $system.Substring(0, $system.Length - 3).Trim() }
    $userJson = ($body | ConvertFrom-Json).input | ConvertTo-Json -Depth 20
    $txt = "[SYSTEM]`n" + $system + "`n`n[USER]`n" + $userJson + "`n"
    $txtPath = Join-Path $Queue "work-$id.txt"
    [IO.File]::WriteAllText($txtPath, $txt, $utf8)
    "REQUEST $id"
    "FEATURE:  $feature"
    "READ:     $txtPath"
    "DRAFT:    " + (Join-Path $Queue "draft-$id.json")
    "VALIDATE: powershell -NoProfile -ExecutionPolicy Bypass -File `"" + (Join-Path $Here $(if ($feature -eq "today_oreum_pick") { "validate-pick.ps1" } elseif ($feature -eq "guide_chat") { "validate-chat.ps1" } else { "validate.ps1" })) + "`" -Id $id"
    exit 0
  }
  Start-Sleep -Milliseconds 500
}
"NO_REQUEST"
