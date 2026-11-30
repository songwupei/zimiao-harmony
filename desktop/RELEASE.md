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

## 3. Windows

```powershell
npm run tauri build -- --bundles nsis
```

- WebView2：`downloadBootstrapper`（Win11 自带；Win10 首次装会拉）。
- 安装：NSIS per-user，无需管理员。
- 签名：Azure Trusted Signing 或 EV 证书；给 `.exe` 和安装包都签。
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
