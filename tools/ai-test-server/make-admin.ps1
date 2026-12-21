# Turns an EXISTING account into an admin (or back to a normal user with -Demote).
# Admin accounts cannot be created from the sign-up screen: sign up normally first, then run this on this computer.
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\ai-test-server\make-admin.ps1 -Username minsu01
#   ... -Username minsu01 -Demote
# Changes only the "role" field in userdata\users.json. No password is asked or shown. The server reads the file on every request, so no restart is needed.
param([Parameter(Mandatory = $true)][string]$Username, [switch]$Demote)
$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
$File = Join-Path $Here "userdata\users.json"
$utf8 = New-Object Text.UTF8Encoding $false
if (-not (Test-Path $File)) { "users.json not found. Sign up first."; exit 1 }
Add-Type -AssemblyName System.Web.Extensions
$js = New-Object System.Web.Script.Serialization.JavaScriptSerializer
$doc = $js.DeserializeObject([IO.File]::ReadAllText($File, $utf8))
$hit = $null
foreach ($u in $doc["users"]) { if ($u["username"] -eq $Username.ToLower()) { $hit = $u } }
if ($null -eq $hit) { "No account named '$Username'. Sign up with a normal account first."; exit 1 }
$hit["role"] = $(if ($Demote) { "user" } else { "admin" })
$lines = @(); foreach ($u in $doc["users"]) { $lines += "  " + $js.Serialize($u) }
$txt = "{`n `"users`": [`n" + ($lines -join ",`n") + "`n ]`n}`n"
$tmp = $File + ".tmp"; [IO.File]::WriteAllText($tmp, $txt, $utf8); Move-Item $tmp $File -Force
"$($hit['username']) -> $($hit['role'])"
