# Used by the AI sub-agent before answering a chat request (feature guide_chat).
# Same checks as docs/app/chat.js check().
# PASS -> copies queue/draft-<id>.json to queue/res-<id>.json (the server then returns it to the app)
# FAIL -> prints the reasons; fix the draft and run again.
param([Parameter(Mandatory=$true)][string]$Id)
$Here  = Split-Path -Parent $MyInvocation.MyCommand.Path
$Queue = Join-Path $Here "queue"
$Data  = [IO.Path]::GetFullPath((Join-Path $Here "..\..\docs\app\data"))
$utf8  = New-Object Text.UTF8Encoding $false
$reqPath   = Join-Path $Queue "work-$Id.json"
$draftPath = Join-Path $Queue "draft-$Id.json"
$resPath   = Join-Path $Queue "res-$Id.json"
if (-not (Test-Path $draftPath)) { "FAIL: draft not found: $draftPath"; exit 1 }
try { $a = [IO.File]::ReadAllText($draftPath, $utf8) | ConvertFrom-Json } catch { "FAIL: draft is not valid JSON - $($_.Exception.Message)"; exit 1 }
$in = ([IO.File]::ReadAllText($reqPath, $utf8) | ConvertFrom-Json).input
$errs = New-Object System.Collections.ArrayList

if (@("ok","safety","unknown") -notcontains $a.kind) { [void]$errs.Add("kind must be ok, safety or unknown") }
$tx = (([string]$a.text) -replace '\s+', ' ').Trim()
if (-not $tx -or ([string]$a.text) -match '[<>]') { [void]$errs.Add("text missing or has HTML") }
if ($tx.Length -gt 120) { [void]$errs.Add("text length $($tx.Length) (max 120)") }
if ($tx -match '[?\uFF1F]\s*$') { [void]$errs.Add("text ends with a question mark (no asking back)") }

$ctx = ($in.result | ConvertTo-Json -Depth 20 -Compress) + " " + ($in.guide | ConvertTo-Json -Depth 10 -Compress) + " 119"
$allowed = @([regex]::Matches($ctx, '\d+') | ForEach-Object { $_.Value })
foreach ($m in [regex]::Matches($tx, '\d+')) { if ($allowed -notcontains $m.Value) { [void]$errs.Add("number $($m.Value) is not in the request") } }

$names = @(); if ($in.result) { $names = @($in.result.candidates | ForEach-Object { $_.name }) }
$rest = $tx; foreach ($n in $names) { $rest = $rest.Replace($n, " ") }
$all = ([IO.File]::ReadAllText((Join-Path $Data "oreums.json"), $utf8) | ConvertFrom-Json).oreums
foreach ($o in $all) { if ($names -notcontains $o.name -and $rest.IndexOf($o.name, [StringComparison]::Ordinal) -ge 0) { [void]$errs.Add("oreum not in the result: $($o.name)") } }

$ids = @(); if ($in.guide) { $ids = @($in.guide | ForEach-Object { $_.id }) }
if ($null -eq $a.uses) { [void]$errs.Add("uses missing") }
else { foreach ($u in @($a.uses)) { if (($ids -notcontains $u) -and -not ($in.result -and $u -match '^(score|hits|facts\.\w+)$')) { [void]$errs.Add("uses '$u' was not given") } } }
if ($a.kind -eq "unknown" -and -not $tx.StartsWith("저장된 정보에는 없어요")) { [void]$errs.Add("unknown must start with '저장된 정보에는 없어요'") }
if ($a.kind -eq "ok" -and @($a.uses).Count -eq 0) { [void]$errs.Add("ok needs uses") }
if ($tx -match '\d+\s*시(에|쯤|부터)|출발하세요|먼저 .{1,14}(하고|보고)|일정은') { [void]$errs.Add("it made a plan or schedule") }
if ($tx -match '안전해요|걱정 없|걱정하지 마|무조건|문제없') { [void]$errs.Add("it guaranteed safety") }
$forb = ([IO.File]::ReadAllText((Join-Path $Data "pick-sources.json"), $utf8) | ConvertFrom-Json).forbidden
foreach ($w in $forb) { if ($tx.IndexOf($w, [StringComparison]::Ordinal) -ge 0) { [void]$errs.Add("forbidden word: $w") } }
$safe = @($in.guide | Where-Object { $_.safety }) | Select-Object -First 1
if ($safe -and ($a.kind -ne "safety" -or $tx.IndexOf($safe.answer, [StringComparison]::Ordinal) -lt 0)) { [void]$errs.Add("safety question: kind must be safety and text must contain the guide answer exactly") }
if ($a.kind -eq "safety" -and -not $safe) { [void]$errs.Add("kind safety but no safety guide given") }

if ($errs.Count) { "FAIL:"; $errs | ForEach-Object { " - $_" }; exit 1 }
Copy-Item $draftPath $resPath -Force
"PASS -> $resPath"
