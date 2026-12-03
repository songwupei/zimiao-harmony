#!/usr/bin/env bash
# 编译 + 签名，一条命令出可以直接装到手机的 hap。
#
# 为什么不用 hvigor 自带的 signingConfigs：hvigor 只接受它自己加密过的密码串
# （要用 DevEco 生成的 material 目录解密），命令行环境下产生不了那个东西。
# hap-sign-tool 是 SDK 自带的官方签名工具，直接用它更清楚。
#
#   tools/build-and-sign.sh            编译并签名
#   tools/build-and-sign.sh --install  顺便装到连着（有线/无线）的手机上
#   tools/build-and-sign.sh --unsigned 只编译，不签名
set -euo pipefail

cd "$(dirname "$0")/.."
source "$HOME/harmony/env.sh" >/dev/null 2>&1

# ---- 工具链：本工程自 1.0.2 起走 API 26 那套（见 build-profile.json5）----
# env.sh 里 HARMONY_HOME 指的还是 5.1.0.840 / SDK API 18 那套（工作区里其他应用
# 还在用，别去动它），所以这里显式盖掉。**PATH 里的 hvigorw / hdc 必须一起换**：
# 只改 HARMONY_HOME 的话，编译用的还是老 hvigor，而 SDK 路径已经指到新的了 ——
# 一半新一半旧，报出来的错会很难懂。
export HARMONY_HOME="$HOME/harmony/command-line-tools-26.0.0"
export HOS_SDK_HOME="$HARMONY_HOME/sdk"
export DEVECO_SDK_HOME="$HARMONY_HOME/sdk"
export PATH="$HARMONY_HOME/bin:$HARMONY_HOME/sdk/default/openharmony/toolchains:$PATH"
if [ ! -x "$HARMONY_HOME/bin/hvigorw" ]; then
  echo "没找到 API 26 工具链（$HARMONY_HOME/bin/hvigorw）" >&2
  exit 1
fi

SIG_DIR="signature"
SIGN_TOOL="$HARMONY_HOME/sdk/default/openharmony/toolchains/lib/hap-sign-tool.jar"
OUT_DIR="entry/build/default/outputs/default"
UNSIGNED="$OUT_DIR/entry-default-unsigned.hap"
SIGNED="$OUT_DIR/entry-default-signed.hap"
BUNDLE="com.songwupei.zimiao"

build() {
  # all.json 是 gitignore 生成物：缺了先从种子展开，条数不对直接失败
  node "$PWD/tools/prepare-lexicon.mjs"
  echo "==> 编译"
  hvigorw assembleHap --no-daemon
}

if [ "${1:-}" = "--unsigned" ]; then
  build
  ls -lh "$UNSIGNED"
  exit 0
fi

# 签名材料。p7b 是绑定包名的，换机器/换应用都要重新生成，见 signature/README.md。
for f in zimiao-debug.p12 zimiao-debug.cer zimiao-debug.p7b password.txt; do
  if [ ! -f "$SIG_DIR/$f" ]; then
    echo "缺签名材料：$SIG_DIR/$f"
    echo "  生成步骤见 signature/README.md"
    echo "  只想编译不签名：tools/build-and-sign.sh --unsigned"
    exit 1
  fi
done

PWD_SIG="$(cat "$SIG_DIR/password.txt")"

build

echo "==> 签名"
# keyAlias 是 habit-debug：证书库是账号级的，直接复用 habit 项目那一份，
# 里面的别名就是当初生成时的名字。改别名要重新生成 p12，没必要。
java -jar "$SIGN_TOOL" sign-app \
  -mode localSign \
  -signAlg SHA256withECDSA \
  -appCertFile "$SIG_DIR/zimiao-debug.cer" \
  -profileFile "$SIG_DIR/zimiao-debug.p7b" \
  -inFile "$UNSIGNED" \
  -outFile "$SIGNED" \
  -keystoreFile "$SIG_DIR/zimiao-debug.p12" \
  -keyAlias "habit-debug" \
  -keyPwd "$PWD_SIG" \
  -keystorePwd "$PWD_SIG" \
  -compatibleVersion 20 2>&1 | tail -5

ls -lh "$SIGNED"

if [ "${1:-}" = "--install" ]; then
  echo "==> 安装到设备"
  hdc install -r "$SIGNED"
  echo "==> 启动"
  hdc shell aa start -a EntryAbility -b "$BUNDLE"
fi
