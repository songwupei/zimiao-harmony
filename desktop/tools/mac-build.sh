#!/usr/bin/env bash
# 在 macOS 上构建字苗桌面版（无 Apple 开发者账号，产物未签名）。
#
#   ./tools/mac-build.sh                # 只出本机架构，先验证能跑
#   ./tools/mac-build.sh --universal    # 出 universal（Intel + Apple Silicon）
#   ./tools/mac-build.sh --deb ~/Downloads/zimiao_<版本>_amd64.deb
#
# 要求：macOS 12+、Xcode 或 Command Line Tools、Rust stable、Node 20+。
# all.json 不在 git 里：脚本会从 deb 里取回同一份，没有 deb 时自动从 Codeberg 下载。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REPO="$(cd "$ROOT/.." && pwd)"
RAW="$REPO/entry/src/main/resources/rawfile"
ALL="$RAW/lexicon/all.json"
CACHE="$ROOT/.cache"
VERSION="$(node -p "require('./package.json').version" 2>/dev/null || true)"
VERSION="${VERSION:-1.5.2}"
RELEASE_URL="https://codeberg.org/songwupei/zimiao-harmony/releases/download/v${VERSION}/zimiao_${VERSION}_amd64.deb"

UNIVERSAL=0
DEB="${DEB:-}"

usage() {
  sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'
}

while [ $# -gt 0 ]; do
  case "$1" in
    --universal) UNIVERSAL=1; shift ;;
    --deb) DEB="${2:?--deb 需要路径}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "未知参数：$1"; usage; exit 2 ;;
  esac
done

fail() { echo "✗ $*" >&2; exit 1; }
step() { echo; echo "== $*"; }

[ "$(uname -s)" = "Darwin" ] || fail "这个脚本只能在 macOS 上跑（当前 $(uname -s)）"

step "1/5 环境检查"
MACOS="$(sw_vers -productVersion)"
MAJOR="${MACOS%%.*}"
if [ "${MAJOR:-0}" -lt 12 ]; then
  fail "macOS $MACOS 低于 12.0：Tauri 产物要求 12+，界面还依赖 Safari 16.2+ 的 WebKit"
fi
echo "  macOS $MACOS"

command -v xcrun >/dev/null 2>&1 || fail "缺 Xcode / Command Line Tools：先跑 xcode-select --install"
xcrun --find clang >/dev/null 2>&1 || fail "找不到 clang，检查 xcode-select -p 是否合法"

command -v node >/dev/null 2>&1 || fail "缺 node：建议 brew install node@22 或 nvm"
node -e 'const v=process.versions.node.split(".").map(Number); if (v[0] < 20) { console.error("  Node 版本过低：" + process.versions.node); process.exit(1) }'
echo "  node $(node -v) / npm $(npm -v)"

command -v cargo >/dev/null 2>&1 || fail "缺 Rust：curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh"
echo "  $(cargo --version)"
echo "  $(rustc --version)"

step "2/5 数据（all.json）"
if [ -f "$ALL" ]; then
  echo "  已有 $ALL"
else
  if [ -z "$DEB" ]; then
    DEB="$(ls -t "$HOME"/Downloads/zimiao_*.deb 2>/dev/null | head -1 || true)"
  fi
  if [ -z "$DEB" ] || [ ! -f "$DEB" ]; then
    echo "  没找到 deb，从 Codeberg Release 下载（约 29MB）…"
    mkdir -p "$CACHE"
    DEB="$CACHE/zimiao_${VERSION}_amd64.deb"
    curl -fL --retry 2 --connect-timeout 20 -o "$DEB" "$RELEASE_URL"
  fi
  echo "  从 $DEB 取 all.json"
  TMP="$CACHE/deb-extract"
  rm -rf "$TMP"
  mkdir -p "$TMP"
  bsdtar -xf "$DEB" -C "$TMP"
  mkdir -p "$(dirname "$ALL")"
  bsdtar -xOf "$TMP"/data.tar.* 'usr/lib/zimiao/resources/data/lexicon/all.json' > "$ALL"
  [ -s "$ALL" ] || fail "all.json 提取为空，deb 可能不完整"
  echo "  写入 $(wc -c < "$ALL" | tr -d ' ') 字节"
fi

step "3/5 依赖与数据校验"
cd "$ROOT"
if [ ! -d node_modules ]; then
  npm ci
else
  echo "  node_modules 已存在，跳过 npm ci"
fi
npm run data
npm run check

step "4/5 构建（release）"
if [ "$UNIVERSAL" = 1 ]; then
  rustup target add x86_64-apple-darwin aarch64-apple-darwin
  npm run tauri build -- --target universal-apple-darwin
else
  npm run tauri build
fi

step "5/5 产物"
find "$ROOT/src-tauri/target" -maxdepth 8 -type f -name '*.dmg' 2>/dev/null | while read -r path; do
  if command -v shasum >/dev/null 2>&1; then
    sum="$(shasum -a 256 "$path" | awk '{print $1}')"
  else
    sum="$(sha256sum "$path" | awk '{print $1}')"
  fi
  echo "  $path"
  echo "    sha256 $sum"
done
find "$ROOT/src-tauri/target" -maxdepth 8 -type d -name '*.app' 2>/dev/null | head -3 | while read -r path; do
  echo "  $path"
done

echo
echo "未签名产物：用户首次需右键 → 打开；提示“已损坏”时"
echo "  xattr -dr com.apple.quarantine /Applications/字苗.app"
