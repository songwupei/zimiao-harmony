# 字苗桌面版 · 发布说明

> 版本：桌面 1.5.1 / 数据 2026-11-29 / schema 3
> 产物：Linux `.deb`（本机已出，28.70MiB）、macOS `.dmg`、Windows NSIS（需对应系统签名）

## 0. 发布前

```bash
cd desktop
npm ci
npm run data            # 目录 + 字义 + 简繁 + 353 个笔画分片
npm run check           # 0 errors
cargo check --manifest-path src-tauri/Cargo.toml
npm run build
```

`npm run data` 默认带笔画分片（约 36MB）；字体在 `src-tauri/resources/fonts/`（约 13MB），
来源/许可见 [FONTS.md](./FONTS.md)。

## 1. Linux

```bash
npm run tauri build -- --bundles deb
# 产物：src-tauri/target/release/bundle/deb/zimiao_1.5.1_amd64.deb
# 归档：../releases/1.5.1/desktop/字苗-1.5.1-linux-x86_64.deb
```

AppImage（需要 `linuxdeploy`/`appimagetool`，CI 里更稳）：

```bash
npm run tauri build -- --bundles appimage
```

- 包名 `zimiao`（Debian 要求 ASCII）；桌面入口 `Name=字苗`，由
  `src-tauri/linux/zimiao.desktop` 模板生成。
- 依赖：`libwebkit2gtk-4.1-0`、GTK 3；deb 已声明 WebKitGTK。
- 基线：Ubuntu 24.04 / Fedora 40+；更老的发行版用 Flatpak。
- 打印：系统对话框 → “打印到文件”存 PDF；打印版式已按 A4 校验。
- 建议发布：`.deb` + AppImage + Flathub；AUR 可选。
- 本机 AppImage 构建因 `linuxdeploy` 下载超时未出；在 CI 或网络好的机器上补。

Arch / AUR（`zimiao-bin`）：

```bash
# 源码在 desktop/packaging/aur/zimiao-bin/，做法是把 deb 解包复刻安装树
cd packaging/aur/zimiao-bin
makepkg -f            # 产出 zimiao-bin-<版本>-1-x86_64.pkg.tar.zst
makepkg --printsrcinfo > .SRCINFO
```

- Codeberg Release 上传的资产名要用 Tauri 原始产物名 `zimiao_<版本>_amd64.deb`，
  `PKGBUILD` 的 `source` URL 依赖它；本地归档仍用中文名。
- 发版时同步改 `pkgver`、`sha256sums`、`.SRCINFO`；提交 AUR 前补 Maintainer 邮箱。

## 2. macOS

```bash
rustup target add aarch64-apple-darwin x86_64-apple-darwin
npm run tauri build -- --target universal-apple-darwin
```

签名/公证（Developer ID）：

```bash
export APPLE_CERTIFICATE="$(base64 -i cert.p12)"
export APPLE_CERTIFICATE_PASSWORD="..."
export APPLE_SIGNING_IDENTITY="Developer ID Application: ..."
export APPLE_ID="..."
export APPLE_PASSWORD="app-specific-password"
export APPLE_TEAM_ID="..."
npm run tauri build -- --target universal-apple-darwin
```

- 产物：`.app` + `.dmg`；Tauri bundler 会走 `codesign`，公证可用 `xcrun notarytool`
  或 Tauri 的 Apple 环境变量。发布前 `spctl -a -vv` 与 `stapler validate` 各跑一次。
- 最低系统：macOS 12；universal 同时覆盖 Apple Silicon / Intel。
- 更新：Tauri updater（minisign）尚未接入；首发用下载页手动更新。
- Mac App Store 暂不做（沙箱/审核另算）。

### 2.1 没有开发者账号：老 Mac 本机构建（未签名）

适用：2015 款 Mac（最高 Monterey 12.7.6）、Xcode 14.2 / CLT 14.2、只自己用或内部分发。
先把系统更到 12.7.6——界面用了 `color-mix()`，需要 Safari 16.2+ 的 WebKit。

一键版：`./tools/mac-build.sh`（加 `--universal` 出通用包）。它会检查环境、缺 `all.json`
时从 deb 里补、构建并打印 sha256。发布文案与检查清单见
[`packaging/macos/RELEASE-NOTES.md`](./packaging/macos/RELEASE-NOTES.md)。

手动步骤：

```bash
# 1) 工具链
xcode-select --install                 # 或装 Xcode 14.2（Monterey 最后一版）
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh
rustup target add x86_64-apple-darwin aarch64-apple-darwin
brew install node@22                   # 或 nvm 装 Node 22 LTS

# 2) 代码
git clone -b desktop/1.5.1-dev ssh://git@codeberg.org/songwupei/zimiao-harmony.git
cd zimiao-harmony/desktop

# 3) all.json 不在 git 里：从已发布 deb 取回（与开发机逐字节一致）
mkdir -p ../entry/src/main/resources/rawfile/lexicon
bsdtar -xf ~/Downloads/zimiao_1.5.1_amd64.deb -C /tmp/zimiao-deb
bsdtar -xOf /tmp/zimiao-deb/data.tar.* \
  'usr/lib/zimiao/resources/data/lexicon/all.json' \
  > ../entry/src/main/resources/rawfile/lexicon/all.json

# 4) 构建：先只出本机架构验证，再出 universal
npm ci && npm run data && npm run check
npm run tauri build
npm run tauri build -- --target universal-apple-darwin
```

- 产物：`src-tauri/target/universal-apple-darwin/release/bundle/dmg/`。
- 未签名首次打开：**右键 → 打开**；若提示“已损坏”，
  `xattr -dr com.apple.quarantine /Applications/字苗.app`。
- Intel Mac 上只能运行验证 x86_64 那一半；arm64 只验证能编出来。
- 磁盘：Xcode 约 12GB，安装过程要 20–30GB 空闲；8GB 内存首次 release 构建可能 30–60 分钟。
- 分发时附 sha256，并在下载页写明上面的打开方式。
- 上传到已有 Release（别新建 tag）：

```bash
CODEBERG_TOKEN=... ./packaging/publish-asset.sh v1.5.1 \
  ../releases/1.5.1/desktop/zimiao_1.5.1_universal.dmg
```

## 3. Windows

一键（Windows 本机）：`powershell -ExecutionPolicy Bypass -File tools\windows-build.ps1`

```powershell
npm run tauri build -- --bundles nsis
```

- WebView2：`downloadBootstrapper`（Win11 自带；Win10 首次装会拉运行时）。
- 安装：NSIS per-user，无需管理员。
- 未签名：SmartScreen「更多信息 → 仍要运行」，或 `Unblock-File .\<setup>.exe`；
  下载页文案与检查清单见 [`packaging/windows/RELEASE-NOTES.md`](./packaging/windows/RELEASE-NOTES.md)。
- 签名：Azure Trusted Signing 或 EV 证书；给 `.exe` 和安装包都签。
- CI：`.github/workflows/windows.yml`（需把仓库镜像到 GitHub；公开仓库免费）。
- 交叉编译（最后手段）：需要 `cargo-xwin`、`lld-link`、`makensis` + NSIS 的
  Stubs/Plugins（Arch 官方仓库没有 nsis，AUR 有）：
  `npm run tauri build -- --runner cargo-xwin --target x86_64-pc-windows-msvc --bundles nsis`。
  Tauri 官方明确不建议把它当常规路径；MSI 只能在 Windows 上出。
- 发布：官网安装包 + `winget` manifest；Microsoft Store 以后再说。
- 测试：微软拼音、125%/150% 缩放、Win10/11。

## 4. 归档与校验

每个版本一个目录，产物命名：

```
releases/1.5.1/desktop/
  字苗-1.5.1-linux-x86_64.deb   # 已归档，sha256 见 BUILD.json
  字苗-1.5.1-macos-universal.dmg
  字苗-1.5.1-windows-x64-setup.exe
  BUILD.json          # gitCommit / dataVersion / schemaVersion / sha256
  RELEASE-NOTES.md
```

- `BUILD.json` 记录 `gitCommit`、`gitDirty`、`dataVersion`、`schemaVersion`、
  每个产物的 sha256。
- 发布页：Codeberg Releases；落地页沿用 `songwupei.codeberg.page/zimiao-harmony/`。
- 校验和写进 release notes，下载页给 sha256。

## 5. 离线承诺

- 启动不联网；不接遥测/崩溃上报。
- 更新检查是**手动**菜单项（当前未接入），不后台轮询。
- 隐私说明与移动端共用：字库、字义、简繁、字体都在本地。

## 6. 已知限制（1.5.1）

- 更新通道/自动更新未接入。
- 字帖导出走系统打印对话框的“存为 PDF”；一键导出 PDF 放 1.5.x。
- 数据包 `.zidata` 的外置更新 resolver 未启用，首发数据内置。
- 本仓库当前在 Linux 环境构建；macOS/Windows 产物需在对应系统/CI 上出。
