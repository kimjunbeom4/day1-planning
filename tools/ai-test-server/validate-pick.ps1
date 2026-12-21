# Used by the AI sub-agent before answering a pick request (feature today_oreum_pick).
# Same checks as docs/app/pick-ai.js check().
# PASS -> copies queue/draft-<id>.json to queue/res-<id>.json (the server then returns it to the app)
# FAIL -> prints the reasons; fix the draft and run again.
# Special: a draft of {"cannot_answer": true, "reason": "..."} is passed through as-is.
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
$reqText = [IO.File]::ReadAllText($reqPath, $utf8)
$in = ($reqText | ConvertFrom-Json).input
$errs = New-Object System.Collections.ArrayList

if ($a.cannot_answer) { Copy-Item $draftPath $resPath -Force; "PASS (cannot_answer passed through)"; exit 0 }

$C = @($in.candidates)
$c = $C | Where-Object { $_.id -eq $a.pick } | Select-Object -First 1
if (-not $c) { "FAIL: pick '$($a.pick)' is not one of the candidates: " + (($C | ForEach-Object { $_.id }) -join ", "); exit 1 }
if ($c.score -lt $C[0].score - 2) { [void]$errs.Add("pick score $($c.score) is more than 2 below rank 1 ($($C[0].score))") }

$say = [string]$a.say
if (-not $say -or $say -match '[<>]') { [void]$errs.Add("say missing or has HTML") }
$n = (($say -replace '\s+', ' ').Trim()).Length
if ($n -lt 30 -or $n -gt 90) { [void]$errs.Add("say length $n (allowed 30-90, spaces counted)") }
if ($say.IndexOf($c.name, [StringComparison]::Ordinal) -lt 0) { [void]$errs.Add("say must contain the picked oreum name") }

$hasCaution = ($a.caution -ne $null)
if ($hasCaution) {
  $ct = [string]$a.caution
  if (-not $ct.Trim() -or $ct.Length -gt 60 -or $ct -match '[<>]') { [void]$errs.Add("caution must be null or one sentence up to 60 chars") }
}
$needCaution = (@($c.hits | Where-Object { $_.points -lt 0 }).Count -gt 0) -or [bool]$c.facts.notice -or [bool]$c.facts.reserve
if ($needCaution -and -not $hasCaution) { [void]$errs.Add("caution is required (negative hit, notice or reserve)") }

$plus = @($c.hits | Where-Object { $_.points -gt 0 } | ForEach-Object { $_.rule })
if (-not $a.uses -or @($a.uses).Count -eq 0) { [void]$errs.Add("uses is empty") }
else { foreach ($u in @($a.uses)) { if ($plus -notcontains $u) { [void]$errs.Add("uses '$u' is not a positive hit of the pick (allowed: $($plus -join ', '))") } } }

$text = $say + " " + [string]$a.caution
$rest = $text.Replace($c.name, " ")
$all = ([IO.File]::ReadAllText((Join-Path $Data "oreums.json"), $utf8) | ConvertFrom-Json).oreums
foreach ($o in $all) { if ($o.id -ne $c.id -and $rest.IndexOf($o.name, [StringComparison]::Ordinal) -ge 0) { [void]$errs.Add("other oreum name used: $($o.name)") } }

$candJson = $c | ConvertTo-Json -Depth 10 -Compress
$sp = ""; if ($in.materials -and $in.materials.screen_phrases) { $sp = $in.materials.screen_phrases | ConvertTo-Json -Depth 5 -Compress }
$allowed = @([regex]::Matches(($candJson + " " + $in.family.walk + " " + $in.today.relaxed + " " + $sp), '\d+') | ForEach-Object { $_.Value })
foreach ($m in [regex]::Matches($text, '\d+')) { if ($allowed -notcontains $m.Value) { [void]$errs.Add("number $($m.Value) is not in the request") } }

$forb = ([IO.File]::ReadAllText((Join-Path $Data "pick-sources.json"), $utf8) | ConvertFrom-Json).forbidden
foreach ($w in $forb) { if ($text.IndexOf($w, [StringComparison]::Ordinal) -ge 0) { [void]$errs.Add("forbidden word: $w") } }

if ($errs.Count) { "FAIL:"; $errs | ForEach-Object { " - $_" }; exit 1 }
Copy-Item $draftPath $resPath -Force
"PASS -> $resPath"
