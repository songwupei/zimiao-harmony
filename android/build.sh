#!/usr/bin/env bash
# 字苗 Android 版：本地 debug/release 构建。
#
# 复用咿呀毅芽那套 Android 工具链（SDK / Gradle / 依赖缓存），不再下载一份；
# 构建前把鸿蒙工程里的 rawfile 数据同步进 assets —— 数据只有一份，别在安卓侧改。
set -euo pipefail

cd "$(dirname "$0")"
ROOT="$(cd .. && pwd)"  # source/（鸿蒙工程根）
# 咿呀毅芽工具链：旧布局在 ~/harmony/yiyayiya，2026-11 搬到了 apps/yiyayiya。
# 两处都试，避免路径搬家后构建脚本直接报「缺 Gradle」。
TOOLS="$(cd "$ROOT/.." && pwd)/yiyayiya"
if [ ! -d "$TOOLS/.android-sdk" ]; then
  TOOLS="$(cd "$ROOT/../.." && pwd)/yiyayiya"
fi
SDK="$TOOLS/.android-sdk"
GRADLE="$TOOLS/.gradle-dist/gradle-8.11.1/bin/gradle"

if [ ! -x "$GRADLE" ]; then
  echo "缺 Gradle：$GRADLE" >&2
  exit 1
fi
if [ ! -d "$SDK/platforms/android-35" ]; then
  echo "缺 Android SDK：$SDK/platforms/android-35" >&2
  exit 1
fi

# 字库/笔顺/许可：与鸿蒙工程同一份 rawfile
SRC="$ROOT/entry/src/main/resources/rawfile"
# all.json 是生成物：缺了先从种子展开，条数不对直接失败（别再发只有 9,574 条的包）
node "$ROOT/tools/prepare-lexicon.mjs"
mkdir -p app/src/main/assets
if command -v rsync >/dev/null 2>&1; then
  rsync -a --delete "$SRC/" app/src/main/assets/
else
  rm -rf app/src/main/assets && cp -r "$SRC" app/src/main/assets
fi

# Android 版隐私政策：平台托管声明那句话不适用，构建时覆盖进 assets
cp "$(pwd)/privacy-android.txt" app/src/main/assets/licenses/PRIVACY-POLICY-ANDROID.txt

# 内置字形字体：只在 Android 端，不进 rawfile（否则鸿蒙 HAP 也会带 30MB）
FONT_SRC="$(pwd)/fonts"
if [ -d "$FONT_SRC" ]; then
  ( cd "$FONT_SRC" && sha256sum -c SHA256SUMS )
  mkdir -p app/src/main/assets/fonts app/src/main/assets/licenses
  cp "$FONT_SRC"/*.ttf app/src/main/assets/fonts/
  cp "$FONT_SRC"/FONT-NOTICE.txt app/src/main/assets/licenses/FONT-NOTICE.txt
  cp "$FONT_SRC"/OFL-LXGW.txt app/src/main/assets/licenses/OFL-LXGW.txt
  cp "$FONT_SRC"/OFL-Plangothic.txt app/src/main/assets/licenses/OFL-Plangothic.txt
  # 覆盖断言需要 fonttools；构建机没装时只提醒，release 前单独跑 verify.py
  if python3 -c "import fontTools" >/dev/null 2>&1; then
    python3 "$FONT_SRC/verify.py"
  else
    echo "! 没装 fontTools，跳过三档字体覆盖断言（android/fonts/verify.py）"
  fi
fi

# 双端同步校验：版本名 + 字库/文案哈希（改数据后先跑 tools/check-android-sync.mjs --write）
node "$ROOT/tools/check-android-sync.mjs"

export ANDROID_HOME="$SDK"
# 固定到用户目录：debug keystore 不随仓库搬家而重新生成（签名稳定）
# 只读 $HOME 的沙箱/CI 可以用 ZIMIAO_ANDROID_USER_HOME、ZIMIAO_GRADLE_USER_HOME
# 指到可写目录（缓存整份拷过去即可，路径布局不变）。
export ANDROID_USER_HOME="${ZIMIAO_ANDROID_USER_HOME:-$HOME/.android}"
export GRADLE_USER_HOME="${ZIMIAO_GRADLE_USER_HOME:-$TOOLS/.gradle-home}"
export JAVA_HOME="$(dirname "$(dirname "$(readlink -f "$(which java)")")")"

MODE="${1:-debug}"
if [ "$MODE" = "release" ]; then
  TASK=":app:assembleRelease"
  APK="app/build/outputs/apk/release/app-release.apk"
else
  TASK=":app:assembleDebug"
  APK="app/build/outputs/apk/debug/app-debug.apk"
fi

"$GRADLE" --no-daemon "$TASK"

# 与鸿蒙包区分：Android 版统一叫「字苗-<版本>.android.apk」
VERSION_NAME="$(sed -n 's/.*versionName = "\(.*\)"/\1/p' app/build.gradle.kts | head -1)"
DIST="$(pwd)/dist"
mkdir -p "$DIST"
# 只保留当前版本：测试包会反复出，旧包堆着容易装错
rm -f "$DIST"/字苗-*.apk
OUT="$DIST/字苗-${VERSION_NAME}.android.apk"
cp "$APK" "$OUT"
echo
echo "APK: $OUT"
