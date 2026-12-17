# Used by the AI sub-agent before answering. Same checks as docs/app/story-ai.js check().
# PASS -> copies queue/draft-<id>.json to queue/res-<id>.json (the server then returns it to the app)
# FAIL -> prints the reasons; fix the draft and run again.
# Special: a draft of {"cannot_answer": true, "reason": "..."} is passed through as-is.
param([Parameter(Mandatory=$true)][string]$Id)
$Here  = Split-Path -Parent $MyInvocation.MyCommand.Path
$Queue = Join-Path $Here "queue"
$utf8  = New-Object Text.UTF8Encoding $false
$reqPath   = Join-Path $Queue "work-$Id.json"
$draftPath = Join-Path $Queue "draft-$Id.json"
$resPath   = Join-Path $Queue "res-$Id.json"
if (-not (Test-Path $draftPath)) { "FAIL: draft not found: $draftPath"; exit 1 }
try { $s = [IO.File]::ReadAllText($draftPath, $utf8) | ConvertFrom-Json } catch { "FAIL: draft is not valid JSON - $($_.Exception.Message)"; exit 1 }
$req = [IO.File]::ReadAllText($reqPath, $utf8) | ConvertFrom-Json
$in  = $req.input
$errs = New-Object System.Collections.ArrayList

if ($s.cannot_answer) { Copy-Item $draftPath $resPath -Force; "PASS (cannot_answer passed through)"; exit 0 }

function Norm([string]$x){ return (($x -replace '\s+', ' ').Trim()) }
$names = @($in.family_record.oreums | Sort-Object order | ForEach-Object { $_.name })

if (-not $s.title -or $s.title.Length -gt 25) { [void]$errs.Add("title missing or longer than 25 chars (now $($s.title.Length))") }
if (@("old","banjjak","lastday") -notcontains $s.opening) { [void]$errs.Add("opening must be old | banjjak | lastday") }

$LIM = @{ parent = @(400, 600); kid = @(250, 400) }
foreach ($who in @("parent","kid")) {
  $v = $s.$who
  if (-not $v -or -not $v.paragraphs -or @($v.paragraphs).Count -lt 2 -or @($v.paragraphs).Count -gt 4 -or -not $v.banjjak) { [void]$errs.Add("$who : needs 2-4 paragraphs and banjjak"); continue }
  $body = Norm (@($v.paragraphs) -join " ")
  if ($body -match '[<>]') { [void]$errs.Add("$who : no HTML in paragraphs") }
  $n = $body.Length
  if ($n -lt [int]($LIM[$who][0] * 0.9) -or $n -gt $LIM[$who][1]) { [void]$errs.Add("$who : body length $n (allowed $([int]($LIM[$who][0]*0.9))-$($LIM[$who][1]), spaces counted)") }
  $at = 0
  foreach ($nm in $names) { $p = $body.IndexOf($nm, $at, [StringComparison]::Ordinal); if ($p -lt 0) { [void]$errs.Add("$who : oreum '$nm' missing or out of order"); break }; $at = $p + $nm.Length }
  # same phrase (14+ chars, spaces counted) must not appear twice in one version (paragraphs + banjjak)
  $t = Norm ((@($v.paragraphs) + @($v.banjjak)) -join " ")
  for ($i = 0; $i + 14 -le $t.Length; $i++) {
    $piece = $t.Substring($i, 14)
    if ($piece.Trim().Length -lt 14) { continue }
    if ($t.IndexOf($piece, $i + 14, [StringComparison]::Ordinal) -ge 0) { [void]$errs.Add("$who : same phrase used twice: '$($piece.Trim())' - say it once, or in other words"); break }
  }
}
$q = [string]$s.kid.question
if ($q.Length -lt 5 -or $q.Length -gt 60 -or -not $q.Trim().EndsWith("?") -or $q -match '[<>]') { [void]$errs.Add("kid.question must be 5-60 chars and end with '?'") }
if ($null -eq $s.parent.more -or ([string]$s.parent.more).Length -gt 120 -or [string]$s.parent.more -match '[<>]') { [void]$errs.Add("parent.more must exist (may be empty) and be 120 chars or less") }

$all = @($s.title, (@($s.parent.paragraphs) -join " "), $s.parent.banjjak, $s.parent.more, (@($s.kid.paragraphs) -join " "), $s.kid.banjjak, $q, $s.next) -join " "
foreach ($w in @($in.materials.forbidden)) { if ($w -and $all.Contains($w)) { [void]$errs.Add("forbidden expression used: $w") } }
if ($in.materials.next -and -not ([string]$s.next).Contains($in.materials.next.name)) { [void]$errs.Add("next must contain materials.next.name") }

if ($errs.Count) { "FAIL"; $errs | ForEach-Object { " - $_" }; exit 1 }
Copy-Item $draftPath $resPath -Force
"PASS -> sent to app ($resPath)"
