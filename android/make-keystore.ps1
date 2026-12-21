# 앱 서명 키 만들기 (딱 한 번). Java(keytool)가 필요해요: winget install Microsoft.OpenJDK.21
#   powershell -NoProfile -ExecutionPolicy Bypass -File android\make-keystore.ps1
# 만들어지는 것 (둘 다 .gitignore로 막혀 있어요. 절대 GitHub에 올리지 마세요):
#   android\keystore\oreum-release.jks        서명 키 파일
#   android\keystore\keystore.properties      비밀번호·별칭
# 그리고 GitHub에 넣을 4가지 값(Secrets)을 화면에 보여 줘요. 이 키를 잃어버리면 앱 업데이트를 못 해요 → 안전한 곳에 따로 복사해 두세요.
$ErrorActionPreference = "Stop"
$dir = Join-Path $PSScriptRoot "keystore"
New-Item -ItemType Directory -Force $dir | Out-Null
$jks = Join-Path $dir "oreum-release.jks"
if (Test-Path $jks) { "이미 있어요: $jks (덮어쓰지 않아요)"; exit 1 }
$keytool = (Get-Command keytool -ErrorAction SilentlyContinue).Source
if (-not $keytool) { "keytool이 없어요. Java를 먼저 설치해 주세요: winget install Microsoft.OpenJDK.21"; exit 1 }
$bytes = New-Object byte[] 18; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
$pw = [Convert]::ToBase64String($bytes).Replace("+","A").Replace("/","B").Replace("=","C")
$alias = "oreum"
& $keytool -genkeypair -v -keystore $jks -alias $alias -keyalg RSA -keysize 2048 -validity 10000 -storepass $pw -keypass $pw -dname "CN=Oreum Byeoljari, O=Oreum, C=KR"
"storeFile=oreum-release.jks`nstorePassword=$pw`nkeyAlias=$alias`nkeyPassword=$pw" | Set-Content -Encoding ascii (Join-Path $dir "keystore.properties")
$b64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($jks))
""
"=== GitHub > 저장소 > Settings > Secrets and variables > Actions > New repository secret 에 4개를 만드세요 ==="
"ANDROID_KEYSTORE_BASE64 = (아래 한 줄 전체)"; $b64
"ANDROID_KEYSTORE_PASSWORD = $pw"
"ANDROID_KEY_ALIAS = $alias"
"ANDROID_KEY_PASSWORD = $pw"
""
"끝나면 이 창을 닫아 화면 기록을 지우세요. 키 파일과 비밀번호는 android\keystore\ 에만 있어요."
