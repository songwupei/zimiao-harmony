# 字苗 · 桌面版（1.5.4）

Tauri 2 + Svelte 5 的桌面壳，目标平台 macOS → Linux → Windows。
产品范围只做**查字 / 演示 / 备课**；练习、评分、描红留在移动端。

完整方案见 [PLAN.md](./PLAN.md)。

## 开发

```bash
cd desktop
npm install
npm run data       # 复制目录/字义/简繁/许可 + 353 个笔画分片
npm run desktop    # tauri dev
```

只跑前端（浏览器里走 Vite 的 `/dev-data` 中间件，不依赖 Tauri IPC）：

```bash
npm run dev
# http://localhost:1420/?q=永&tier=3 可直接深链到搜索结果
```

## 构建

```bash
npm run data       # 目录/字义/简繁/笔画分片（约 36MB）
npm run check      # svelte-check
npm run tauri build -- --bundles deb
# Linux：src-tauri/target/release/bundle/deb/zimiao_1.5.4_amd64.deb
# macOS / Windows 的签名步骤见 RELEASE.md
```

## 数据

- **唯一事实源**：`../entry/src/main/resources/rawfile/`（鸿蒙工程）。
- 桌面端不维护第二份数据；`npm run data` 只是复制 + 校验 + 生成 `manifest.json`。
- `npm run data` 会先跑 `tools/prepare-lexicon.mjs`：缺 `lexicon/all.json` 时从
  `tools/data/lexicon/all-70226.json.gz` 展开；条数不是 70,226 直接失败。
- 默认档 9,574；扩展 27,506；全量 70,226。
- `src-tauri/resources/data/` 是生成物，已在 `.gitignore` 里。
- 字体在 `src-tauri/resources/fonts/`，来源/许可/重新生成见 [FONTS.md](./FONTS.md)。

## 当前进度

- [x] Tauri 2 + Svelte 5 脚手架
- [x] 数据构建/校验（三档字数、schema、sha256）
- [x] 查字列表：虚拟滚动、按笔画分段、拼音/汉字/笔画搜索、级别/笔画/可分笔筛选
- [x] 详情面板：拼音、部首、笔画、级别、简释、组词
- [x] W1 验收：`npm run check` 0 错、`npm run build` 通过、`cargo check` 通过、
      `tauri build --debug --bundles deb` 产出 49.15MiB debug deb（资源路径核对）
- [x] W2：逐笔动画（Canvas 两层 + destination-in 遮罩）、WOFF2 字体与 Ext B、
      简繁/异体字形卡、部首筛选
- [x] W2 验收：永 5 笔 / 赢 17 笔播放计数正确；Ext A/B 抽样无豆腐；
      水部筛选 485 字；Tauri IPC 读到 fonts、strokes、traditional-library
- [x] W3：独立演示窗口（全屏、翻页笔、Space 播放、G 格、P 信息、B 黑底、F 全屏、Esc 退出）
- [x] W3 验收：Tauri 演示窗口成功创建并全屏（Hyprland fullscreen=2）；
      浏览器快捷键测试 永 → 氹、Space 播放 1/5 笔；`npm run check` / `cargo check` 通过
- [x] W4：备课字表（本机 JSON 持久化）、详情页「加入备课」、批量粘贴、字帖预览与 A4 打印
- [x] W4 验收：60 字生成 2 页字帖、60 个描红、PDF 2 页 A4；批量计数正确
- [x] W5：设置面板（主题跟随系统/浅色/深色）、主题切换重绘画布、离线/许可说明
- [x] W6：发布配置（deb 包名 `zimiao`、中文桌面入口、WebView2 引导）、[RELEASE.md](./RELEASE.md)
- [x] 1.5.4 修复：桌面包补回 70,226 条全量字义（1.5.3 的 deb 误带旧 9,574 条，
      骉没有「简释」）；笔画筛选/字形关系修复沿用 1.5.3
- [x] 1.5.3 修复：拼音搜索串去掉音节内空格（骉 biao 可查）；笔画筛选按字表
      派生到 52/64 画并显示每画字数；点字形关系不再被单字自动打开抢回
- [x] 1.5.2 数据与字形关系：扩展字释义从 0 扩到 26,008 条（grounded-only）、
      「字形关系」拆成简繁/异体/地区/别名并给每项加方向标签、dataVersion 2026-11-30
- [x] 1.5.1 体验修复：部首改可搜索面板、备课空状态重做、拖动窗口不再把列表弹回顶部、
      失败提示文案（npm）、Esc/焦点陷阱/aria、0 结果一键清筛选
- [x] AUR `zimiao-bin`：PKGBUILD 解包官方 deb、依赖系统 `webkit2gtk-4.1`；
      本地 `makepkg` 验证通过（安装体积 61MB，`ldd` 无缺失库）
- [x] macOS 未签名构建材料：`tools/mac-build.sh`（老 Mac / Monterey，补 all.json、
      universal）+ `packaging/macos/RELEASE-NOTES.md`
- [x] Windows 构建材料：`tools/windows-build.ps1`、`packaging/windows/RELEASE-NOTES.md`、
      GitHub Actions 工作流（NSIS，未签名）
- [x] 1.5.4 发布候选：Linux deb 29.68MiB + Windows NSIS 25.28MB + macOS
      universal dmg 33.67MB（均含 70,226 条全量字义，未签名）；已归档到
      `../releases/1.5.4/{desktop,windows,macos}/`，Codeberg release
      <https://codeberg.org/songwupei/zimiao-harmony/releases/tag/v1.5.4>
- [x] 1.5.3 发布候选（已被 1.5.4 取代）：deb 28.70MiB，字义仅 9,574 条
- [x] 1.5.2 发布候选：release deb 29.22MiB，已归档到 `../releases/1.5.2/desktop/`
- [ ] 签名/公证/上架：需 macOS/Windows 证书与对应系统；Linux AppImage 因
      `linuxdeploy` 下载超时未出，CI 里补

## 平台依赖（Linux）

Ubuntu / Debian 需要：

```bash
sudo apt install libwebkit2gtk-4.1-dev libgtk-3-dev libsoup-3.0-dev \
  librsvg2-dev patchelf build-essential curl wget file
```

macOS 需要 Xcode Command Line Tools；Windows 需要 WebView2（Win11 自带）。

## 排障

- `npm install` 后没有 `node_modules/.bin/vite`：环境里 `NODE_ENV=production` 会跳过
  devDependencies，用 `NODE_ENV=development npm install`（或 `--include=dev`）。
- 只读 HOME / 沙箱里 `npm run desktop` 报 “只读文件系统”：把
  `XDG_DATA_HOME`、`XDG_CONFIG_HOME`、`XDG_CACHE_HOME` 指到可写目录再启动。
- 只读 HOME / 沙箱里打 `.deb` 报 `Failed to copy the asset GStreamer plugin:
  Read-only file system`：Tauri 会从 GitHub 拉 GStreamer 插件并缓存到 `$HOME/.cache/tauri`。
  把 `HOME`（或至少 `XDG_CACHE_HOME`）指到可写目录；同时把 `CARGO_HOME` 指到可写目录，
  并用 `RUSTUP_HOME=~/.rustup` 保住工具链，否则 cargo 拉不到依赖。
- Tauri 首次编译较慢；`cargo check` 与 `tauri build` 共用 `target/`，第二次会快很多。
