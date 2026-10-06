#!/usr/bin/env bash
# 发布构建：产出可分发/可提审的外发包，并做发布不变式自查。
#
#   tools/build-release.sh            # release 模式编译 + 签名 + 归档
#   tools/build-release.sh --install  # 顺便装到当前连着的手机（邀请测试用）
#
# 签名材料优先用发布证书（signature/zimiao-release.{cer,p7b}）；没有时退回调试签名
# 并明确警告——调试签名绑定设备白名单，只能自己装，**不能用于市场提审**。
# 发布证书 + 发布 Profile 的申请：AGC → 证书/Profile 管理（类型选「发布」），
# 步骤参见旧项目 README 第十节（habit-racetrack-harmony/docs 同目录）。
set -euo pipefail

cd "$(dirname "$0")/.."
source "$HOME/harmony/env.sh" >/dev/null 2>&1

SIG_DIR="signature"
SIGN_TOOL="$HARMONY_HOME/sdk/default/openharmony/toolchains/lib/hap-sign-tool.jar"
OUT_DIR="entry/build/default/outputs/default"
UNSIGNED="$OUT_DIR/entry-default-unsigned.hap"
SIGNED="$OUT_DIR/entry-default-signed.hap"
VERSION="$(grep -o '"versionName": *"[^"]*"' AppScope/app.json5 | cut -d'"' -f4)"

echo "==> release 模式编译（$VERSION）"
hvigorw assembleHap --mode module -p product=default -p buildMode=release --no-daemon

# ---- 选签名材料：发布优先 ----
# Profile 命名兼容：zimiao-release.p7b / zimiaoRelease.p7b 都可以
if [ -f "$SIG_DIR/zimiao-release.p7b" ]; then
  PROFILE="$SIG_DIR/zimiao-release.p7b"
elif [ -f "$SIG_DIR/zimiaoRelease.p7b" ]; then
  PROFILE="$SIG_DIR/zimiaoRelease.p7b"
else
  PROFILE=""
fi
if [ -n "$PROFILE" ] && [ -f "$SIG_DIR/zimiao-release.cer" ]; then
  CERT="$SIG_DIR/zimiao-release.cer"
  echo "==> 使用发布证书/Profile 签名（$PROFILE）"
else
  PROFILE="$SIG_DIR/zimiao-debug.p7b"
  CERT="$SIG_DIR/zimiao-debug.cer"
  echo "!! 没有发布材料（signature/zimiao-release.*），退回调试签名。"
  echo "!! 调试签名绑设备白名单，仅可自装/邀请测试，不能提审。"
fi
for f in "$PROFILE" "$CERT" "$SIG_DIR/zimiao-debug.p12" "$SIG_DIR/password.txt"; do
  if [ ! -f "$f" ]; then
    echo "缺签名材料：$f（见 signature/README.md）" >&2
    exit 1
  fi
done
PWD_SIG="$(cat "$SIG_DIR/password.txt")"

echo "==> 签名"
java -jar "$SIGN_TOOL" sign-app \
  -mode localSign \
  -signAlg SHA256withECDSA \
  -appCertFile "$CERT" \
  -profileFile "$PROFILE" \
  -inFile "$UNSIGNED" \
  -outFile "$SIGNED" \
  -keystoreFile "$SIG_DIR/zimiao-debug.p12" \
  -keyAlias "habit-debug" \
  -keyPwd "$PWD_SIG" \
  -keystorePwd "$PWD_SIG" \
  -compatibleVersion 18 2>&1 | tail -3

# ---- 发布不变式自查 ----
# 字苗是纯离线应用：发布包绝不能带网络权限（module.json5 里现在也没有）
if unzip -p "$SIGNED" module.json 2>/dev/null | grep -q 'ohos.permission.INTERNET'; then
  echo "!! 发布包中出现了 INTERNET 权限——请检查 module.json5" >&2
  exit 1
fi
echo "==> 自查通过：发布包未申请网络权限"

mkdir -p "$HOME/harmony/releases"
STAMP="$(date +%Y%m%d-%H%M)"
OUT="$HOME/harmony/releases/字苗-$VERSION-$STAMP.hap"
cp "$SIGNED" "$OUT"
ls -lh "$OUT"
echo "==> 已归档：$OUT"

# ---- App Pack（.app，提审要的是这个）。只有发布材料就位时才产出 ----
if [ -n "$PROFILE" ] && [ "$PROFILE" != "$SIG_DIR/zimiao-debug.p7b" ]; then
  echo "==> 打 App Pack（.app）"
  hvigorw assembleApp --no-daemon 2>&1 | grep -E "BUILD|ERROR" | tail -2
  # 产物名带工程名（zimiao-app-*.app），动态查找而不是硬编码
  APP_UNSIGNED="$(ls build/outputs/default/*-unsigned.app 2>/dev/null | head -1)"
  APP_SIGNED="${APP_UNSIGNED/-unsigned/-release}"
  if [ -f "$APP_UNSIGNED" ]; then
    java -jar "$SIGN_TOOL" sign-app \
      -mode localSign -signAlg SHA256withECDSA \
      -appCertFile "$CERT" -profileFile "$PROFILE" \
      -inFile "$APP_UNSIGNED" -outFile "$APP_SIGNED" -inForm zip \
      -keystoreFile "$SIG_DIR/zimiao-debug.p12" -keyAlias "habit-debug" \
      -keyPwd "$PWD_SIG" -keystorePwd "$PWD_SIG" 2>&1 | tail -3
    TMPV="$(mktemp -d)"
    java -jar "$SIGN_TOOL" verify-app -inFile "$APP_SIGNED" \
      -outCertChain "$TMPV/c.cer" -outProfile "$TMPV/p.p7b" 2>&1 | tail -2
    rm -rf "$TMPV"
    APP_DEST="$HOME/harmony/releases/字苗-$VERSION-$STAMP.app"
    cp "$APP_SIGNED" "$APP_DEST"
    ls -lh "$APP_DEST"
    echo "==> 上架整包（提审用）：$APP_DEST"
  else
    echo "!! 没找到 .app（检查 assembleApp 输出路径：build/outputs/default/）" >&2
  fi
else
  echo "   （发布材料就位后，本脚本会一并产出提审用的 .app 整包）"
fi

if [ "${1:-}" = "--install" ]; then
  echo "==> 装机（邀请测试用）"
  hdc install -r "$SIGNED"
  echo "==> 启动"
  hdc shell aa start -a EntryAbility -b com.songwupei.zimiao
fi
