# AUR 打包（`zimiao-bin`）

Arch 用户的安装方式：`yay -S zimiao-bin`（发布到 AUR 后），或在本目录 `makepkg -si`。
`-bin` 的做法是把官方 Linux `.deb` 解包复刻安装树，用户侧直接用系统的
WebKitGTK / GTK，不必在 Arch 上重编 Rust + npm。

## 安装

```bash
# 1) 已发布到 AUR 之后
yay -S zimiao-bin
yay -Syu                 # 跟随系统升级
yay -Rns zimiao-bin      # 卸载

# 2) 发布之前：直接从已构建好的包安装（最快）
sudo pacman -U ~/harmony/apps/zimiao/source/.cache/aur/zimiao-bin/zimiao-bin-1.5.1-1-x86_64.pkg.tar.zst

# 3) 发布之前：让 yay 现场构建（先把 deb 放到本目录并改成 PKGBUILD 认的名字）
cp ~/harmony/apps/zimiao/releases/1.5.1/desktop/字苗-1.5.1-linux-x86_64.deb ./zimiao-1.5.1-linux-x86_64.deb
yay -Bi .
```

安装后命令是 `zimiao-desktop`，菜单里显示「字苗」，卸载用 `pacman -Rns zimiao-bin`。

## 依赖

- `webkit2gtk-4.1`、`gtk3`：Tauri 的 WebView 运行时。
- `hicolor-icon-theme`：菜单图标。
- 包内已带 `libgsttauriasset.so`（Tauri 的 GStreamer 资源插件）与全部字库/字体/许可，
  运行时不联网。

## 发新版本

1. 出 deb（见 `desktop/RELEASE.md`），把 Tauri 产物 `zimiao_<版本>_amd64.deb`
   上传到 Codeberg Release，标签 `v<版本>`。
2. 改 `pkgver`，`sha256sums` 用新 deb 的 `sha256sum` 替换。
3. 重新生成 `.SRCINFO`：

   ```bash
   makepkg --printsrcinfo > .SRCINFO
   ```

4. 本地验证：

   ```bash
   cp <release 目录>/zimiao_<版本>_amd64.deb zimiao-<版本>-linux-x86_64.deb
   makepkg -f          # 产物 zimiao-bin-<版本>-1-x86_64.pkg.tar.zst
   makepkg -si         # （可选）本机安装
   ```

5. 推到 AUR 前，把 `PKGBUILD` 顶部的 Maintainer 补成真实邮箱。

## 已知取舍

- 只覆盖 x86_64；ARM 需要单独出 deb（目前没有）。
- `.deb` 里 `/usr/lib/zimiao/gstreamer-1.0/libgsttauriasset.so` 原样保留，
  Tauri 运行时按自身路径找它。
- 许可：应用代码 MIT，内置数据/字体为 Arphic Public License、LGPL、OFL 1.1，
  全文随包在 `/usr/lib/zimiao/resources/data/licenses/`。
