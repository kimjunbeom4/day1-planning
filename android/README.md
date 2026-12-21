# 오름 별자리 안드로이드 앱 (APK)

배포된 웹 주소를 앱 화면으로 보여 주는 앱이에요. 서버와 DB(Supabase)는 웹과 같은 것을 그대로 써요.
웹을 고치고 푸시하면 앱도 다시 설치하지 않고 바로 바뀐 화면이 보여요.

| 항목 | 값 |
|---|---|
| 앱 이름 | 오름 별자리 |
| 패키지 이름 | `com.kimjunbeom.oreumbyeoljari` |
| 보여 주는 주소 | `capacitor.config.json`의 `server.url` (지금은 GitHub Pages `…/day1-planning/app/`) |
| 아이콘 | `icons/` (밤하늘 + 별자리 + 오름). 다시 만들기: `python android/tools/make_icons.py` |

## APK 받기 (내 컴퓨터에 아무것도 설치하지 않아도 돼요)

1. **Releases로 받기**: `v1.0.1`처럼 v로 시작하는 태그를 푸시하면 자동으로 빌드해서 Releases에 올려요 (`git tag v1.0.1; git push origin v1.0.1`). 고정 다운로드 주소: `https://github.com/kimjunbeom4/day1-planning/releases/latest/download/oreum-byeoljari.apk`
   또는 GitHub 저장소 > **Actions** > **Android APK** > **Run workflow** (Releases 없이 Artifacts로만 받아요)
2. 5~10분 뒤 초록 체크가 뜨면 그 실행을 열고, 맨 아래 **Artifacts**의 `oreum-byeoljari-apk`를 받아요 (zip 안에 APK)
3. APK를 안드로이드 폰으로 옮겨 열어요. "출처를 알 수 없는 앱" 허용을 물으면 그 앱(파일 앱, 크롬 등)에만 허용해요.

- 서명 키를 아직 안 넣었으면 **시험용(debug)** APK가 나와요. 설치해서 시험하기엔 충분해요.
- 서명 키를 넣으면 **배포용(release)** APK가 나와요.

## 서명 키 (배포용)

키 파일과 비밀번호는 **GitHub에 올라가지 않아요** (`.gitignore`의 `android/keystore/`, `*.jks`, `*.keystore`, `keystore.properties`). 워크플로는 GitHub Secrets에서만 읽어요.

1. Java 설치: `winget install Microsoft.OpenJDK.21` (새 터미널을 열어요)
2. `powershell -NoProfile -ExecutionPolicy Bypass -File android\make-keystore.ps1`
3. 화면에 나온 4개 값을 GitHub > Settings > Secrets and variables > Actions에 넣어요:
   `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`
4. `android\keystore\` 폴더(키 파일과 비밀번호)를 **안전한 곳에 따로 복사**해 둬요. 잃어버리면 같은 앱으로 업데이트할 수 없어요.

## 주소 바꾸기 (예: Vercel로)

`capacitor.config.json`의 `server.url`과 `allowNavigation`에 새 주소를 쓰고 푸시하면 새 APK가 만들어져요.
