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

# ---- 工具链：本工程自 1.0.2 起走 API 26 那套（见 build-profile.json5）----
# 同 build-and-sign.sh 里的说明：env.sh 指的是 API 18 那套（其他应用在用），
# 这里连 SDK 路径带 PATH 一起盖掉，别只换一半。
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
VERSION="$(grep -o '"versionName": *"[^"]*"' AppScope/app.json5 | cut -d'"' -f4)"
LEXICON="entry/src/main/resources/rawfile/lexicon/level1.json"
# all.json 是 gitignore 生成物：缺了先从种子展开，条数不对直接失败
node tools/prepare-lexicon.mjs

# 简释与组词：draft=true 是样例/未审数据，绝不能进发布包。
# 正式数据由 `node tools/build-lexicon.mjs` 在全量审校后生成。
if [ -f "$LEXICON" ] && grep -q '"draft": *true' "$LEXICON"; then
  echo "!! $LEXICON 是预览数据（draft=true）。" >&2
  echo "   请先完成 3,500 条审校，再用 tools/build-lexicon.mjs 正式构建。" >&2
  exit 1
fi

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
  -compatibleVersion 20 2>&1 | tail -3

# ---- 发布不变式自查 ----
# 字苗是纯离线应用：发布包绝不能带网络权限（module.json5 里现在也没有）
if unzip -p "$SIGNED" module.json 2>/dev/null | grep -q 'ohos.permission.INTERNET'; then
  echo "!! 发布包中出现了 INTERNET 权限——请检查 module.json5" >&2
  exit 1
fi
echo "==> 自查通过：发布包未申请网络权限"

# ---- 给签好的 hap 留一份不会被冲掉的副本 ----
#
# 下一步的 `assembleApp` 会重跑 hap 的打包链路，而 `SignHap` 是 hvigor 的
# **声明式任务** —— 重跑时它会把自己上一次的产物（也就是刚签好的
# entry-default-signed.hap）清掉。结果是：签完名、打完 App Pack，
# 归档时那个 hap 已经不在了（报"没找到产物"，而构建过程一路成功）。
#
# 换个非声明式的名字就能活下来（实测过）。归档用的是这个副本。
SIGNED_KEEP="$OUT_DIR/entry-default-release.hap"
cp "$SIGNED" "$SIGNED_KEEP"

# 归档已收归到 ~/harmony/bin/release.sh（一个版本一个目录 + BUILD.json）。
# 由那边调用时会设 HARMONY_NO_ARCHIVE=1。旧路径 `~/harmony/releases/` 已经
# 不存在了 —— 归档全部搬到了 `~/harmony/apps/<应用>/releases/<版本>/`。
if [ -z "${HARMONY_NO_ARCHIVE:-}" ]; then
  mkdir -p "$HOME/harmony/releases"
  STAMP="$(date +%Y%m%d-%H%M)"
  OUT="$HOME/harmony/releases/字苗-$VERSION-$STAMP.hap"
  cp "$SIGNED" "$OUT"
  ls -lh "$OUT"
  echo "==> 已归档：$OUT"
fi

# ---- App Pack（.app，提审要的是这个）。只有发布材料就位时才产出 ----
if [ -n "$PROFILE" ] && [ "$PROFILE" != "$SIG_DIR/zimiao-debug.p7b" ]; then
  echo "==> 打 App Pack（.app）"
  hvigorw assembleApp --no-daemon 2>&1 | grep -E "BUILD|ERROR" | tail -2
  # **用当前工程目录名拼，不要 glob。**
  #
  # hvigor 给 App Pack 的命名是 `<工程目录名>-default-unsigned.app`。
  # 原来这里写的是 `ls build/outputs/default/*-unsigned.app | head -1` ——
  # 工程目录一改名就出事：改名后目录里会**同时存在**新旧的未签名包，
  # 而字母序恰好把旧的排在前面（`zimiao-app-…` < `zimiao-harmony-…`），
  # 于是**把几天前那个旧包签了名当发布包交出去**，整个过程一路"成功"。
  #
  # 用目录名拼就只有一个候选，名字对不上就直接报错，不会签错东西。
  #
  # **必须用 `pwd -P`（物理路径）**：归档工作区里这个工程是个软链接
  # （`~/harmony/apps/zimiao/source -> …/zimiao-harmony`），`$PWD` 是逻辑路径，
  # 会得到 `source` 这个名字，而不是真正的工程目录名。hvigor 用的是物理目录名。
  PROJ_NAME="$(basename "$(pwd -P)")"
  APP_UNSIGNED="build/outputs/default/${PROJ_NAME}-default-unsigned.app"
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
    if [ -z "${HARMONY_NO_ARCHIVE:-}" ]; then
      APP_DEST="$HOME/harmony/releases/字苗-$VERSION-$STAMP.app"
      cp "$APP_SIGNED" "$APP_DEST"
      ls -lh "$APP_DEST"
      echo "==> 上架整包（提审用）：$APP_DEST"
    fi
  else
    echo "!! 没找到 .app：$APP_UNSIGNED" >&2
    echo "   预期名由工程目录名拼出（当前目录名：$PROJ_NAME）。" >&2
    echo "   目录里实际有的是：" >&2
    ls -1 build/outputs/default/*.app 2>/dev/null | sed 's/^/     /' >&2
    echo "   名字对不上通常是改了工程目录名之后，hvigor 还没按新名字产出 ——" >&2
    echo "   先确认上面列出的名字，别去签那个旧名字的（那是上一次构建留下的）。" >&2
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
