# Used by the AI sub-agent. Waits for the next story request from the test server.
# Prints one of:
#   REQUEST <id>          + paths to read/write (see below)
#   NO_REQUEST            (nothing arrived within TimeoutSec)
#   STOP                  (queue/STOP exists -> the agent should finish)
# For a request it writes queue/work-<id>.txt = what the real server would send to the AI:
#   [SYSTEM]  prompts/system-prompt.md below the first '---' line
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
    # system prompt = everything after the first line that is exactly '---'
    $lines = [IO.File]::ReadAllLines($Prompt, $utf8)
    $i = [Array]::IndexOf($lines, "---")
    $system = ($lines[($i + 1)..($lines.Length - 1)] -join "`n").Trim()
    $userJson = ($body | ConvertFrom-Json).input | ConvertTo-Json -Depth 20
    $txt = "[SYSTEM]`n" + $system + "`n`n[USER]`n" + $userJson + "`n"
    $txtPath = Join-Path $Queue "work-$id.txt"
    [IO.File]::WriteAllText($txtPath, $txt, $utf8)
    "REQUEST $id"
    "READ:     $txtPath"
    "DRAFT:    " + (Join-Path $Queue "draft-$id.json")
    "VALIDATE: powershell -NoProfile -ExecutionPolicy Bypass -File `"" + (Join-Path $Here "validate.ps1") + "`" -Id $id"
    exit 0
  }
  Start-Sleep -Milliseconds 500
}
"NO_REQUEST"
