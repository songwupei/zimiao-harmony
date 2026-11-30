#!/usr/bin/env bash
# 把发布产物上传到 Codeberg/Gitea 上指定 tag 的 release，并回验大小。
#
#   CODEBERG_TOKEN=... ./publish-asset.sh v1.5.1 ../releases/1.5.1/desktop/zimiao_1.5.1_universal.dmg
#   CODEBERG_TOKEN=... ./publish-asset.sh v1.5.1 ./zimiao_1.5.1_x64-setup.exe zimiao_1.5.1_x64-setup.exe
#
# 环境变量：
#   CODEBERG_TOKEN  必需，需要 write:repository
#   CODEREPO        默认 songwupei/zimiao-harmony
#   CODEBERG_HOST   默认 codeberg.org
set -euo pipefail

TAG="${1:?用法: publish-asset.sh <tag> <file> [asset-name]}"
FILE="${2:?缺少文件路径}"
NAME="${3:-$(basename "$FILE")}"
: "${CODEBERG_TOKEN:?需要 CODEBERG_TOKEN（write:repository）}"
REPO="${CODEREPO:-songwupei/zimiao-harmony}"
HOST="${CODEBERG_HOST:-codeberg.org}"
API="https://$HOST/api/v1"

[ -f "$FILE" ] || { echo "✗ 文件不存在：$FILE" >&2; exit 1; }
command -v jq >/dev/null || { echo "✗ 需要 jq" >&2; exit 1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

REL="$(curl -fsS -H "Authorization: token $CODEBERG_TOKEN" "$API/repos/$REPO/releases/tags/$TAG")" \
  || { echo "✗ 找不到 tag $TAG 的 release；先创建它" >&2; exit 1; }
ID="$(printf '%s' "$REL" | jq -r .id)"
echo "release $TAG → id=$ID"

CODE="$(curl -s -o "$TMP/asset.json" -w '%{http_code}' -X POST \
  -H "Authorization: token $CODEBERG_TOKEN" \
  -F "attachment=@$FILE;filename=$NAME" \
  "$API/repos/$REPO/releases/$ID/assets?name=$NAME")"
if [ "$CODE" != "201" ]; then
  echo "✗ 上传失败 HTTP $CODE" >&2
  head -c 400 "$TMP/asset.json" >&2; echo >&2
  exit 1
fi

SIZE="$(jq -r .size "$TMP/asset.json")"
URL="$(jq -r '.browser_download_url // ""' "$TMP/asset.json")"
LOCAL_BYTES="$(wc -c < "$FILE" | tr -d ' ')"
echo "已上传：$NAME  $SIZE bytes"
[ "$SIZE" = "$LOCAL_BYTES" ] || { echo "✗ 远端字节数 $SIZE != 本地 $LOCAL_BYTES" >&2; exit 1; }
echo "sha256  $(sha256sum "$FILE" | awk '{print $1}')"
echo "下载    $URL"
