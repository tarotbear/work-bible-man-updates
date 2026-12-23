#!/usr/bin/env bash
# Verifies .github/staged-release/current and publishes it: release first, then the update feed.
set -euo pipefail
DIR=.github/staged-release/current
APK=$DIR/work-bible-man.apk
CERT=52e86078c16d44c83b265834098fc92fea00a6ccef4f2c41dae022310e4b0387
TOOLS="$ANDROID_HOME/build-tools/35.0.0"
get() { jq -er ".$1" "$DIR/release.json"; }
code=$(get versionCode); name=$(get versionName); sha=$(get sha256); size=$(get size); notes=$(get notes)
[[ "$code" =~ ^[0-9]+$ && "$name" =~ ^[0-9A-Za-z._-]+$ ]]
test "$(stat -c%s "$APK")" = "$size"
echo "$sha  $APK" | sha256sum -c
"$TOOLS/apksigner" verify --print-certs "$APK" > certs.txt
grep -q "Signer #1 certificate SHA-256 digest: $CERT" certs.txt
"$TOOLS/aapt" dump badging "$APK" > badging.txt
grep -q "package: name='kr.workbibleman.app' versionCode='$code' versionName='$name'" badging.txt
live=$(jq -r .versionCode latest.json)
test "$live" -le "$code"
tag="v$name"
if gh release view "$tag" >/dev/null 2>&1; then
  mkdir -p existing
  gh release download "$tag" --pattern work-bible-man.apk --dir existing --clobber
  cmp "$APK" existing/work-bible-man.apk
else
  gh release create "$tag" "$APK" --target "$GITHUB_SHA" --title "L.A.W $tag" --notes "$notes"
fi
jq -n --argjson code "$code" --arg name "$name" --arg notes "$notes" --argjson size "$size" --arg sha "$sha" \
  '{schema:1,package:"kr.workbibleman.app",versionCode:$code,versionName:$name,notes:$notes,size:$size,sha256:$sha,
    apkUrl:("https://github.com/tarotbear/work-bible-man-updates/releases/download/v"+$name+"/work-bible-man.apk")}' > feed.json
if [[ "$live" != "$code" ]]; then
  gh api -X PUT "repos/$GITHUB_REPOSITORY/contents/latest.json" -f message="Publish signed $tag update feed" \
    -f content="$(base64 -w0 feed.json)" -f sha="$(git rev-parse HEAD:latest.json)" >/dev/null
fi
# Anonymous check: what the installed app will actually receive.
for i in $(seq 1 40); do
  curl -fsSL "https://raw.githubusercontent.com/$GITHUB_REPOSITORY/main/latest.json" -o public.json || true
  if [[ "$(jq -r .sha256 public.json 2>/dev/null)" == "$sha" ]]; then break; fi
  sleep 10
done
test "$(jq -r .sha256 public.json)" = "$sha"
curl -fsSL --retry 5 --retry-all-errors "$(jq -r .apkUrl public.json)" -o public.apk
echo "$sha  public.apk" | sha256sum -c
echo "PUBLISHED AND VERIFIED: $tag (code $code)"
