#!/usr/bin/env bash
# `npx cap add android`가 만든 안드로이드 폴더에 아이콘·버전을 입혀요 (CI에서 실행).
set -euo pipefail
cd "$(dirname "$0")/.."
pwd; ls; ls android/app/src/main/res | head -20
RES=android/app/src/main/res
for d in mdpi hdpi xhdpi xxhdpi xxxhdpi; do
  mkdir -p "$RES/mipmap-$d"
  cp "icons/mipmap-$d/ic_launcher.png" "icons/mipmap-$d/ic_launcher_round.png" "$RES/mipmap-$d/"
done
# 기본 적응형 아이콘(밑그림 둘)을 지워야 위의 아이콘이 쓰여요
rm -rf "$RES/mipmap-anydpi-v26" "$RES"/drawable-*/ic_launcher_foreground.png "$RES/drawable/ic_launcher_background.xml" "$RES/drawable-v24/ic_launcher_foreground.xml" 2>/dev/null || true
# 버전: 빌드 번호를 versionCode로 (업데이트 설치가 되려면 늘어나야 해요)
CODE="${GITHUB_RUN_NUMBER:-1}"
sed -i "s/versionCode [0-9]*/versionCode $CODE/; s/versionName \"[^\"]*\"/versionName \"1.0.$CODE\"/" android/app/build.gradle
grep -nE "versionCode|versionName|applicationId" android/app/build.gradle || true
echo "아이콘·버전 적용 끝"
