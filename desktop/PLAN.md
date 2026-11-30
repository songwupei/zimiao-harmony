# 字苗桌面版 · 方案与发布计划

> 状态：W4/W5 完成，W6 发布候选（Linux deb 已出；macOS/Windows 签名待对应系统）
> 日期：2026-11-29
> 范围：macOS → Linux → Windows；桌面只做「查字 / 演示 / 备课」
> 移动端：继续 ArkTS / Kotlin 原生，不并入桌面代码

## 0. 一句话

**同一份数据，两个产品；数据自动流，功能手动挑。**
桌面用 Tauri 2 + Svelte 5 重做，复用现有数据与纯逻辑；移动端不重写，靠 `dataVersion + schemaVersion` 与黄金向量对齐。

## 1. 产品范围

| 工作流 | 用户 | 核心动作 | 明确不做 |
|---|---|---|---|
| 查字 | 学生 / 家长 / 老师 | 搜、筛、看笔顺、简繁对照、收藏 | 练习打分 |
| 演示 | 老师 / 家长 | 全屏大字、逐笔、翻页笔、快捷键 | 课件编辑器 |
| 备课 | 老师 | 字表、批量查字、字帖打印 | 云同步 / 账号 |

**非目标（v1 一个都不做）**：手写练习、评分、描红、查字历史导出、移动端同步、账号、AI 讲解。
手机版的 `PracticePage`、`StrokeScorer`、`HistoryPage`、`TracePage` 不进桌面 v1。

## 2. 技术栈

- **壳**：Tauri 2（Rust 只做薄后端）
- **前端**：Svelte 5 + Vite + TypeScript
- **内核**：`packages/core`，纯 TS，无 DOM / ArkUI 依赖
- **数据**：现有 `rawfile` 列式 JSON，不引 SQLite/FTS5（70k 规模用内存索引足够）
- **绘制**：Canvas 2D + Path2D；笔画动画沿用「静态层 + 遮罩层」两画布
- **打印**：`WebviewWindow::print()` 走系统原生打印；v1 用系统「存储为 PDF」，v1.5 再加一键 PDF
- **不引**：Tailwind（打印 CSS 要精确控制）、状态管理大库、SQLite、云服务

### 为什么不用 SQLite

现有数据已经是列式数组：

- `index.json` 9,574 字，251B
- `dict.json` 20,945 字，783KB（`chars / pinyin / pinyinSearch / radicals / strokeCounts / hasStrokes / tghz`）
- `dict-ext-a.json` 6,561 字，241KB
- `dict-ext-b.json` 42,720 字，1.5MB
- `lexicon/all.json` 683KB；`variants.json` 98KB

三档目录约 2.5MB。启动只载默认档，扩展档按需载；搜索在内存数组上做前缀/过滤，70k 规模 <10ms。
用户数据（设置、备课字表）用 JSON 原子写。等数据涨到 20 万字或需要全文检索再评估 SQLite。

## 3. 目录

```
desktop/
├── PLAN.md                  # 本文件
├── README.md                # 开发/构建入口
├── RELEASE.md               # 签名/公证/发版步骤（W5 补）
├── package.json
├── vite.config.ts
├── tsconfig.json
├── index.html
├── src/                     # Svelte 5
│   ├── main.ts
│   ├── App.svelte
│   ├── app.css
│   ├── lib/
│   │   ├── api.ts           # invoke 封装
│   │   ├── catalog.ts       # 数据载入 / 索引 / 搜索
│   │   ├── types.ts
│   │   └── components/
│   │       ├── VirtualGrid.svelte
│   │       ├── Glyph.svelte
│   │       └── DetailPanel.svelte
│   └── routes/              # W2 起拆 search/present/prep/settings
├── src/lib/stroke.ts        # 纯函数（path 采样/时长）；暂时不抽 packages/core
├── packages/core/           # 第二个 App 前再抽（W4/W5）
├── tools/
│   └── build-data.mjs       # 复制/校验/生成 manifest
└── src-tauri/
    ├── Cargo.toml
    ├── build.rs
    ├── tauri.conf.json
    ├── capabilities/default.json
    ├── icons/
    ├── resources/
    │   ├── data/            # 由 build-data.mjs 生成
    │   └── fonts/           # W2 生成 WOFF2
    └── src/
        ├── main.rs
        └── resources.rs
```

## 4. 数据与字体

### 4.1 构建

`tools/build-data.mjs`：

1. 从 `../entry/src/main/resources/rawfile/` 复制：
   - `strokes/index.json`、`meta.json`、`dict.json`、`dict-ext-a.json`、`dict-ext-b.json`
   - `lexicon/all.json`、`lexicon/level1.json`、`lexicon/poem-lines.json`
   - `strokes/variants.json`、`variants-region.json`、`traditional-library.json`
   - `licenses/`
   - `strokes/*.json`（默认带；`--no-strokes` 出轻量目录）
2. 生成 `resources/data/manifest.json`：`dataVersion`、`schemaVersion`、三档字数、文件 sha256。
3. 校验字数 9,574 / 27,506 / 70,226；路径可解析；许可文件齐全。

### 4.2 字体

- 源：`android/fonts/LXGW-base.ttf`（13MB）、`LXGW-extA.ttf`（3.9MB）、`Plangothic-ExtB.ttf`（14MB）。
- 桌面转 WOFF2，约 15MB；默认档只加载 base，扩展档懒加载 ExtA/ExtB。
- 按码位范围选 family，避免 WebKitGTK 逐字 fallback 不可靠。
- 用 `fonttools` 断言三档 0 缺字（复用 `android/fonts/verify.py` 思路）。

### 4.3 体积

| 项 | 原始 | 打包 |
|---|---:|---:|
| 目录 + 字义 + 简繁 | ~4MB | ~4MB |
| 笔画分片 | 36MB | 36MB |
| 字体 TTF → WOFF2 | 30MB | ~15MB |
| 壳 + 前端 | — | ~8MB |
| **安装包** | | **~55–65MB** |

## 5. 升级与发布矩阵

### 5.1 三条线

| 升级类型 | 例子 | 桌面怎么办 | 重出安装包 |
|---|---|---|---|
| 数据/内容 | 字义、名句、简繁映射、字形修正 | 收数据包，重启 | 不用 |
| 桌面功能/UI | 字帖、演示、搜索改版 | 桌面 app 更新 | 要，只出桌面 |
| 移动端功能 | 练习、评分、描红 | 不跟，除非进桌面范围 | 不用 |
| 协议/内核 | schema、path 格式、评分规则 | 黄金向量 + 兼容检查 | 视情况 |

### 5.2 版本

- `versionName` 各端独立：desktop 1.5.0 / harmony 1.4.3 / android 1.4.5。
- `dataVersion` 共享：`2026-11-29`。
- `schemaVersion` 共享：当前 `3`（2026-11-29 数据布局）。
- `shared/version.json` 记三端 + 兼容范围；每个 `BUILD.json` 记 `gitCommit + dataVersion + schemaVersion + sha256`。
- App 读数据检查 `minSchema <= data.schemaVersion <= maxSchema`，不兼容提示更新应用。

### 5.3 数据包

macOS 的 `.app` 是签名的，不能改 `Contents/Resources`，否则签名失效。数据更新放 app 外：

```
macOS:   ~/Library/Application Support/com.songwupei.zimiao/data/<dataVersion>/
Windows: %APPDATA%\com.songwupei.zimiao\data\<dataVersion>\
Linux:   ~/.local/share/com.songwupei.zimiao/data/<dataVersion>/
```

- 格式：`.zidata` = zip + `manifest.json` + 每文件 sha256 + minisign 签名。
- 内容：`dict*.json / lexicon / strokes / variants / licenses`；字体默认不进包。
- 流程：下载临时目录 → 校验签名/哈希 → 原子重命名 → 保留上一版 → 提示重启。
- 解析顺序：外部合法数据（版本 ≥ 内置且 schema 兼容）→ 内置数据；加载失败回退。
- 入口：菜单「检查数据更新」，手动；不后台联网。

v1 就实现 resolver，但首发只带 bundled 数据；以后数据升级不用改架构。

### 5.4 应用更新

- `tauri-plugin-updater`；`latest.json` + minisign；macOS `.app.tar.gz`、Windows NSIS、Linux AppImage。
- 默认不自动检查；菜单「检查更新」才联网；可加「每月自动检查」开关，默认关。
- 保留上一版下载链接；Beta 通道 `beta.json`，设置里切换。
- 直接分发 + 公证，更新不等商店审核；Mac App Store 以后另说。

### 5.5 什么时候重出

需要：桌面代码/UI 改动；数据 schema 改动；安全/依赖升级；新 OS 兼容；桌面 bug。
不需要：移动端每次发版；字义/名句小修（数据包）；移动端独有功能。

## 6. 里程碑

| 周 | 交付 | 出门条件 |
|---|---|---|
| W1 | 脚手架、数据构建、列表 + 搜索、静态字帖打印验证 | 9,574 列表 60fps；拼音/字/部首能搜；静态字帖能打 PDF |
| W2 | 详情 + 逐笔动画 + 简繁/字形卡 + 筛选 + 字体 | 永/赢 动画正确；Ext B 无豆腐；搜索 <50ms |
| W3 | 演示模式 + 快捷键 + 主题 + 多显示器 | 外接屏全屏；翻页笔可用；黑/白底 |
| W4 | 备课：字表 + 批量 + 字帖预览/打印 | A4 10/20/40 格；PDF 无裁切；导入导出 |
| W5 | 菜单、设置、无障碍、图标、性能、安装包 | 键盘全流程；启动 <1.5s；内存 <300MB |
| W6 | 签名/公证/DMG、更新、落地页、内测 | DMG 无警告；离线启动无请求；3 台机器 |

Linux +2–3 周，Windows +2–3 周；全职总计 10–12 周，兼职 ×2。

## 7. 验收（macOS v1）

- [ ] 9,574 字全功能；70,226 查字；三档切换正确；Ext B 抽样 0 豆腐。
- [ ] 搜索拼音/汉字/部首/笔画/筛选 <50ms；列表 60fps。
- [ ] 演示模式外接屏全屏；翻页笔、空格、方向键可用。
- [ ] 字帖 A4 打印/存 PDF：字形完整、分页正确、毫米对齐。
- [ ] 冷启动 <1.5s；内存 <300MB；安装包 <70MB。
- [ ] 启动零网络请求（Little Snitch / mitm 验）。
- [ ] 签名 + 公证；DMG 无警告。
- [ ] 键盘全流程；VoiceOver 基本可读。

### W1 验收记录（2026-11-29）

- `npm run data`：17 个文件 / 6.9MB；三档 9,574 / 27,506 / 70,226 断言通过。
- `npm run data:full`：370 个文件 / 36.2MB；笔画分片路径可用。
- `npm run check`：0 errors / 0 warnings。
- `npm run build`：JS 85.75KB（gzip 32.34KB）。
- `cargo check`：通过；Tauri dev 日志确认 `data/index.json`、`meta.json`、`dict.json` 经 IPC 读取。
- `npm run tauri build -- --debug --bundles deb`：产出 49.15MiB debug deb；资源在 `usr/lib/字苗/resources/data/`，`read_resource` 的第二候选路径命中。
- 浏览器无头截图：默认档列表、拼音搜索（yong 35 字）、单字详情（永）、全量 70,226 档均正常。

### W2 验收记录（2026-11-29）

- 逐笔动画：Canvas 双层（已完成墨色 + 当前笔朱砂），`destination-in` 沿中线推进遮罩；
  永 5 笔、赢 17 笔播放计数与收笔正确。
- 字体：三份 WOFF2（base 4.7MB / ExtA 2.1MB / ExtB 5.6MB）按码位选家族；
  Ext A `㐀`、Ext B `𠀀` 抽样无豆腐；加载失败回退系统字体。
- 简繁/异体：`traditional-library.json` 角色层 + 反向映射；國 → 国、繁体角标。
- 部首：按 `radicalMain` 聚合，水部 485 字；部首字形用 LXGW 渲染，避免 □。
- Tauri IPC：dev 日志确认读取 `fonts/LXGW-base.woff2`、`data/strokes/b6c00.json`、
  `data/traditional-library.json`。
- `npm run check` 0 错；`npm run build` JS 99.58KB（gzip 37.07KB）；`cargo check` 通过。

### W3 验收记录（2026-11-29）

- 独立演示窗口 `present`：Rust `WebviewWindowBuilder` 创建，显式 `set_fullscreen(true)`；
  Hyprland 客户端状态 `fullscreen=2`，窗口 1200×675；Esc/关闭按钮走 `getCurrentWindow().close()`。
- 演示窗口独立加载 `data/index.json`、`fonts/LXGW-base.woff2`、`data/strokes/b6c00.json`、
  `data/lexicon/all.json`（Tauri dev 日志，两套窗口各一遍）。
- 快捷键（浏览器 CDP）：B 黑底、G 田字格、PageDown 永 → 氹（3690 / 9,574）、
  Space 播放 1/5 笔；P 信息、F 全屏、R 重置。
- 多显示器：代码优先选非主屏 `set_fullscreen_on_monitor`；本机只有一块屏，
  该分支未实机验证。
- `npm run check` / `cargo check` 通过；`npm run build` JS 124.77KB（gzip 43.91KB）；
  `tauri build --debug --bundles deb` 73.81MiB。

### W4 验收记录（2026-11-29）

- 字表：Rust `lessons.json`（app data，原子写 + `.bak`）；浏览器预览退 localStorage；
  详情页「加入备课」、新建/改名/备注/删除、前移后移、移出。
- 批量：粘贴 56 个汉字 → 解析 56、加入 56、去重；60 字字表生成 2 页字帖。
- 字帖：田字格/米字格/空白、描红、拼音、页眉、2–6 列 × 4–12 行；
  A4 `@page`，Chromium `printToPDF` 得到 2 页 A4、60 个描红；
  Tauri 侧 `print_main` 走系统打印对话框。
- 打印版式：`@media print` 只保留字帖区；页脚页码、页眉姓名/日期。

### W5 验收记录（2026-11-29）

- 设置面板：主题跟随系统/浅色/深色，`data-theme` + CSS token 切换，画布 MutationObserver 重绘；
  版本/数据/schema、离线说明、许可说明。
- 主题持久化 localStorage；启动前在 `main.ts` 应用，避免闪白。
- `npm run check` / `cargo check` 通过。

### W6 发布候选（2026-11-29）

- `productName` 改 ASCII `zimiao`，修 Debian 包名；桌面入口 `Name=字苗` 用自定义
  `linux/zimiao.desktop` 模板。
- release deb：`zimiao_1.5.0_amd64.deb` 28.70MiB，`Depends: libwebkit2gtk-4.1-0, libgtk-3-0`，
  含 `resources/fonts/*`、`resources/data/strokes/*`、许可。
- `RELEASE.md` 记录 macOS Developer ID/公证、Windows NSIS/WebView2/签名、归档与校验。
- 未完成：macOS/Windows 实机签名与产物；AppImage（linuxdeploy 下载超时）；自动更新。

## 8. 风险

| 风险 | 概率 | 对策 |
|---|---|---|
| Linux WebKitGTK 打印/字体 | 高 | W1 静态页先验；不行 Flatpak 优先，或字帖改 Rust PDF |
| 字帖 CJK 排版 | 高 | 先静态模板；`@page` + 固定 mm；逐页目检 |
| 演示多屏/缩放 | 中 | `setFullscreenOnMonitor`；16:9/16:10/4K 各测 |
| 字体体积/首屏 | 中 | WOFF2 + 分档懒加载；base 预加载 |
| macOS 公证 | 中 | W5 做，不留最后 |
| Windows 签名/SmartScreen | 中 | 早买证书；内测积累 reputation |
| 范围蔓延（练习页） | 高 | 非目标写死；桌面不做评分 |

## 9. 维护节奏

- 每次数据变更：CI 跑 `verify-data` + 桌面数据构建 + 搜索/详情 smoke；约 10 分钟；schema 没变不发桌面。
- 桌面发版：季度或按需，1–2 天回归。
- 依赖：每月 Renovate；Tauri 小版本季度升；大版本单独评估。
- 证书：Apple 每年续；Windows 到期前 1 个月。
- 文档：`RELEASE.md` 写清构建/签名/公证/数据包步骤。

## 10. 决策记录

- 2026-11-29：桌面用 Tauri 2 + Svelte 5，不用 MyGO / GPUI；桌面范围收窄为查字/演示/备课。
- 2026-11-29：不引 SQLite；现有列式 JSON 足够。
- 2026-11-29：移动端继续原生，不并入桌面代码；共享数据/规则/黄金向量。
- 2026-11-29：数据更新走 app 外数据包，避免破坏 macOS 签名。
