# 字苗 · 汉字笔顺学习（HarmonyOS）

> 桌面版（macOS → Linux → Windows）在 `desktop/`，Tauri 2 + Svelte 5；
> 方案、升级矩阵与 W1–W6 进度见 `desktop/PLAN.md`。桌面只做查字/演示/备课，
> 练习与评分仍只在移动端。

给用常用字表学写字的场景做的 ArkTS 应用：汉字列表（搜索 / 拼音 / 部首 / 笔画 /
规范级别 / 规范字·繁体字筛选，简繁互通）→ 详情（田字格 + 逐笔动画 + 简繁互链）→
手写练习（描红校验）。安装包内置 70,226 字，
按「设置 → 字库范围」分三档打开：

- 默认 **9,574 字**：全部有分笔笔顺几何，查字、笔顺动画、练习打分都能用；
- 打开「扩展字库」→ **27,506 字**：新增字可查、可整字描红，但没有分笔数据，不能进练习；
- 再打开「扩展 B 区字库（实验）」→ **70,226 字**：只能查字，多数系统字体缺字形。

扩展字库默认关闭，保证默认状态下每个字都能「满分使用」。视觉是「练字本」方向，
见 NOTES.md 设计系统一节。

1.3.0 起还有三块本地功能：**查字记录**（看过的字自动记在本机，按天分组回看，
可导出 CSV / TXT 报表，或按 STD-001 导出 JSON 备份并导入恢复）、**主题切换**
（跟随系统 / 浅色 / 深色，选固定模式后不再随系统变化）和**笔顺配速**
（详情页 0.5× / 1× / 1.5× / 2×，选择记住，练习页「看示范」同步）。
单字搜索时，搜索框下会直接提示对字形（简 国 ⇄ 繁 國），点一下进详情。
这些功能都不联网、不申请权限。

1.4.0 把简繁对照扩成**完整繁体字库**：34,994 个繁体/异体字（29,824 个台湾异体、
3,297 个无大陆规范字映射、99 个 tw-only；另有 49 个 70,226 外的兼容/Ext C
字只做映射角色、不进可见列表），
按「字形标准：跟随系统 / 大陆 / 台湾」标注；详情有字形卡，列表可按
繁/正/异/台和「规范字 / 繁体 / 异体 / 台湾异体」筛选。列表有浏览 / 笔画 /
部首三种模式；滚动时导航栏「字苗」收起，回顶恢复。字形标准只存本机。

## 1.4.3 发布签字（2026-11-27）

1.4.3 是字义数据版：**9,574 字全量简释**、名句 **1,285 字 / 2,062 句**，
新增「鼙」「鼗」等字的组词与名句；UI、权限、网络行为不变。发布产物在
`../releases/1.4.3/`。

版本级签字已记录（签字人 `songwupei`）：

> 我接受 1.4.3 当前包：6,072 条 draft 简释、322 条内容高风险，
> 允许带风险发布；后续 1.4.4 继续修。

签字范围与处置：

- 内容高风险 322 条、draft 简释 6,072 条：接受带风险发布；
- 中风险 454 条：作为已知问题带入发布；
- 字形高风险 535 条：按既有「字形 auto 可接受」政策纳入本次发布，
  不逐条签字，风险记录保留；
- 没有把 draft 改成 `reviewed`，也没有把风险改成已修复；
- 风险目标版本 1.4.4，后续继续处理。

绑定产物：

| 产物 | SHA256 |
|---|---|
| `字苗-1.4.3.hap` | `4a8004543ead3502905d85c2f788c3b0df91c4af3e7ec229a703acb1be88f8f1` |
| `字苗-1.4.3.app` | `1c7689d2c871a6bd27055431caecccf10c245972c63504132906670b26676542` |
| `android/字苗-1.4.3.android.apk` | `5da886349917192db5b0bdf7427595d9cfa740fa6714db8cb458f909f94557f9` |

完整签字文件：`../releases/1.4.3/RELEASE-SIGNOFF.md`、`RELEASE-SIGNOFF.json`。
重新打包后必须重新签字。

> **Android 1.4.3/1.4.4 未发布**：1.4.3 的 APK 里虽带 `all.json`，但
> `LexiconRepository` 仍读 `level1.json`，详情页只有 3,500 字简释。Android 改出
> **1.4.5 / 1004105**：补上全量字义（`all.json` 优先、`level1.json` 兜底），
> 并内置三档字形字体（霞鹜文楷 + 遍黑体，70,226 字显示/描红），鸿蒙 1.4.3
> 包不动。详见 `TODO.md`「Android 1.4.5」。
>
> 1.4.5 已发布：`../releases/1.4.5/android/`（39,459,694 B，release 签名、
> 非 debuggable，SHA256 `78d9781e…`）。Codeberg release
> <https://codeberg.org/songwupei/zimiao-harmony/releases/tag/v1.4.5>，
> F-Droid <https://songwupei.codeberg.page/fdroid/>。版本级签字原文待确认。

- 包名：`com.songwupei.zimiao`
- 目标：手机（phone）+ 平板（tablet）；折叠屏照常支持（折叠屏就是 phone，
  展开态按窗口尺寸走响应式布局）
- `compatibleSdkVersion` 6.0.0(20)——**HarmonyOS 5.1.x 及更早的设备装不了 1.0.2**，
  版本字段之间的区别与踩过的坑见 `NOTES.md` 一之二
- 环境：`~/harmony/command-line-tools-26.0.0`（命令行套件 API 26，无需 DevEco Studio）。
  **构建脚本会自己切工具链**，`source env.sh` 那步照旧（它的默认指向是给其他应用用的）
- 大屏适配（折叠屏展开 / 平板）的设计与踩过的坑见 `NOTES.md` 一之三

## 目录

```
entry/src/main/ets/
├── entryability/EntryAbility.ets
├── pages/Index.ets                     # Navigation 路由壳；宽屏 Split 分栏
├── common/
│   ├── constants/AppConstants.ets      # 颜色 / 尺寸 / 动画参数 / 断点阈值
│   ├── utils/PathParser.ets            # SVG path（M/L/Q/C/Z）→ Path2D；中线采样
│   ├── utils/StrokeScorer.ets          # 练习评分 v2：结构硬门（端点/覆盖/涂画/方向）+ 软分
│   ├── utils/StrokeDataLoader.ets      # 分档字表 + rawfile 分片加载 + LRU 缓存
│   ├── utils/LexiconLoader.ets         # 全量简释/组词（优先 all.json，回退 level1）
│   ├── utils/VariantLoader.ets         # 简繁对照（读 rawfile/strokes/variants.json）
│   ├── utils/DictSettings.ets          # 字库范围开关（preferences 持久化）
│   ├── utils/ThemeSettings.ets         # 主题三档（preferences + setColorMode）
│   ├── utils/PlaybackSettings.ets      # 笔顺配速（0.5×–2×，preferences）
│   ├── utils/RegionSettings.ets        # 字形标准（auto/cn/tw，preferences + tick）
│   ├── utils/VariantIndex.ets          # 简繁关系纯索引（7,507 条，multimap）
│   ├── utils/TraditionalIndex.ets      # 34,994 繁体/异体角色层纯索引
│   ├── utils/VariantStore.ets          # 读 rawfile 的两份 1.4.0 数据
│   ├── utils/VariantLoader.ets         # 旧 variants.json 回退
│   ├── utils/AnimTiming.ets            # 笔顺时长纯函数（基础 350–1100ms → 配速 → 200–2400ms）
│   ├── utils/HistorySettings.ets       # 记录查字历史开关（默认开）
│   ├── utils/LookupHistory.ets         # 查字记录纯逻辑：合并/上限/CSV/TXT/STD-001 编解码
│   ├── utils/HistoryStore.ets          # 记录落盘（filesDir JSON、原子写、坏档留档）
│   ├── utils/HistoryExport.ets         # 导出/导入：系统选择器 + URI 读写
│   ├── utils/LayoutMath.ets            # 排版几何纯函数（列数/字号/板面边长/双栏判据）
│   ├── utils/Breakpoints.ets           # 窗口断点广播（window API → AppStorage）
│   └── components/
│       ├── TianZiGe.ets                # 田字格（外框 + 十字虚线）
│       └── StrokeCanvas.ets            # 笔顺绘制：静态层 + 动画层
└── features/
    ├── char-list/pages/CharListPage.ets
    ├── char-detail/pages/CharDetailPage.ets
    ├── practice/pages/PracticePage.ets # 手写练习：淡灰底图 + 整字/单笔提交校验
    ├── trace/pages/TracePage.ets       # 整字描红：无分笔数据的扩展字，照着灰字描
    ├── settings/pages/SettingsPage.ets # 主题 / 字库范围 / 记录开关
    ├── history/pages/HistoryPage.ets   # 查字记录：分组 / 删除 / 清空 / 导出 / 导入
    └── about/pages/
        ├── AboutPage.ets               # 关于 / 数据来源 / 许可全文
        └── PrivacyPage.ets             # 隐私政策（文本与商店提审同源）
entry/src/main/resources/rawfile/
├── strokes/dict.json                   # 基础字表：20,945 字（9,574 字有分笔）
├── strokes/dict-ext-a.json             # 扩展 A 区：6,561 字（仅元数据）
├── strokes/dict-ext-b.json             # 扩展 B 区：42,720 字（仅元数据）
├── strokes/dict-manifest.json          # 各档字数清单（设置页显示用）
├── strokes/variants.json               # 简繁对照（约 2,600 组；列表筛选/搜索/互链）
├── strokes/index.json                  # 管线中间产物：9574 字 + 笔画数（extract-dict 输入）
├── strokes/meta.json                   # 管线中间产物：拼音 + GF0012 部首（同上）
├── strokes/b<hex>.json                 # 按 64 码点分桶的笔画数据（9574 字）
├── lexicon/all.json                    # 全量简释/组词（生成物；1.4.3 起优先加载）
├── lexicon/level1.json                 # 一级字简释/组词（回退数据）
└── licenses/                           # Arphic / Unicode / LGPL 许可 + 数据改动说明
tools/
├── data/lexicon/                       # 简释/组词 TSV（说明与样例见该目录 README）
├── data/radicals/                      # GF 0012 归部表、附形覆盖、复核报告（见该目录 README）
├── build-lexicon.mjs                   # 校验 TSV → rawfile/lexicon/level1.json
├── build-variants.mjs                  # Unihan → rawfile/strokes/variants.json（带 --check）
├── data/tghz-level-1.txt               # 通用规范汉字表一级字（3,500，出处见 data/README.md）
├── data/tghz-level-2.txt               # 通用规范汉字表二级字（3,000）
├── extract-strokes.mjs                 # 笔画数据管线：hanzi-writer-data → rawfile
├── extract-meta.mjs                    # 元数据管线：拼音（MMAH）+ GF0012 部首 → meta.json
├── extract-dict.mjs                    # 字表管线：基础区 + 扩展 A/B + 规范级别 → rawfile
├── make-icon.mjs                       # 生成甲骨文「字」应用图标
├── oracle/                             # 图标用的甲骨文字形（公有领域，附来源）
├── preview-render.mjs                  # 离线渲染预览（SVG → PNG，装真机前自检几何）
├── test-scorer.mjs                     # 评分器断言测试（复用真实实现与真实中线数据）
├── test-layout.mjs                     # 排版几何断言（12 种真机形态 / 坐标往返闭合）
├── test-history.mjs                    # 查字记录 / 报表 / STD-001 备份逐档断言
├── test-anim.mjs                       # 配速时长断言（四档 + 上下限 + 退化输入）
├── test-variant.mjs                    # 简繁分层 / 繁体字库 / 回退断言
├── test-glyph-fold.mjs                 # 兼容汉字 NFKC 折叠断言（龜 → 龜）
├── build-variant-data.py               # 05-data → rawfile 的 1.4.0 数据导出
├── verify-data.mjs                     # 全量数据端到端校验（设备端取数公式 + 全路径解析）
├── build-and-sign.sh                   # 编译 + 签名（+ 装机，自用/调试线）
└── build-release.sh                    # 发布构建（发布证书优先，含发布不变式自查）
```

## 构建 / 装机

```bash
source ~/harmony/env.sh

# 只编译
./tools/build-and-sign.sh --unsigned

# 编译 + 签名 + 装到手机（需要 signature/zimiao-debug.p7b，见 signature/README.md）
./tools/build-and-sign.sh --install

# 发布构建（release 模式；有发布证书则用发布签名，没有则降级并警告）
./tools/build-release.sh
```

设备用无线调试时先 `hdc tconn <ip>:<端口>`。装机后启动：
`hdc shell aa start -a EntryAbility -b com.songwupei.zimiao`。

## 上架准备

- 提审材料（介绍文案/隐私要点/内容分级/截图清单/提审清单）：`docs/上架提审材料.md`
- **市场文案**（往 AppGallery 表单里贴的那份）：`~/harmony/apps/zimiao/store/listing.md`
- 备份格式贯标声明（STD-001）：`docs/standards/implementation.md`；验收样例在
  `docs/standards/samples/`，离线断言 `node tools/test-history.mjs`
- 隐私政策：
  - 应用内「关于 → 隐私政策」读的是 `rawfile/licenses/PRIVACY-POLICY.txt`
  - 首次启动的隐私同意由华为标准化隐私声明托管服务负责，应用内不再另弹
    自建隐私门槛
  - 网页版 <https://songwupei.codeberg.page/zimiao-harmony/privacy/>，
    由 `~/harmony/bin/build-pages.sh zimiao` 从 `store/privacy.md` 生成
  - **两处内容必须一致**；网页版比应用内多一节「第三方数据来源」，
    应用内「关于」页有同样的信息
  - 查字记录（汉字、查看时间、次数）与主题、配速、字形标准、字库设置只存在本机；记录可在
    「查字记录」页清空或导出，导出位置由用户在系统面板选择，不上传
- 发布签名：AGC 的发布证书 + 发布 Profile 放到 `signature/zimiao-release.{cer,p7b}`
  后 `build-release.sh` 自动启用
- 出包和归档走工作区的统一入口：

  ```bash
  ~/harmony/bin/release.sh zimiao market   # 发布签名 + .app 整包，归档到 apps/zimiao/releases/
  ~/harmony/bin/store-check.sh zimiao      # 提审材料自查
  ```

> **改过工程目录名的话要注意**：hvigor 按目录名给 App Pack 命名，所以本工程
> 原来叫 `zimiao-app` 时产出的整包叫 `zimiao-app-default-*.app`。改名后目录里
> 会同时有新旧的未签名包，而旧的按字母序排在前面（`zimiao-app-…` <
> `zimiao-harmony-…`）—— 曾经因此把几天前那个旧包签名归档，全程无报错。
> `build-release.sh` 现在用 `pwd -P` 取**物理目录名**拼路径（工作区那边本工程
> 是软链接，逻辑路径会得到 `source`），名字对不上直接报错，不再猜。

## 许可

代码是 MIT（见 `LICENSE`）。**汉字数据不适用 MIT** —— 笔画数据是 Arphic
Public License，字典数据是 LGPL-3.0-or-later，从 Unihan 补的拼音/笔画数是
Unicode License；基本区部首归部依据 GF 0012-2009（教育部、国家语委发布的
推荐性语言文字规范，本应用只使用事实性归部结果，不随包分发规范原文）。
各自的要求独立生效。详见 `LICENSE` 末节和
`entry/src/main/resources/rawfile/licenses/`。

## 数据管线

笔画数据来自 `hanzi-writer-data`（Make Me a Hanzi 衍生，**Arphic Public License**，
可商用但要附许可文件并注明改动）。许可文本随包放在 `rawfile/licenses/`，
应用内「关于」页会展示全文。

```bash
node tools/extract-strokes.mjs               # 自动下载（缓存到 tools/.cache）
node tools/extract-strokes.mjs --source DIR  # 或指定已解包目录
node tools/extract-meta.mjs                  # 拼音/部首（同上，自动下载或 --source FILE）
node tools/extract-dict.mjs                  # 字表：基础区 + 扩展 A/B + 规范级别 → rawfile
node tools/build-variants.mjs                # 简繁对照：Unihan → rawfile/strokes/variants.json
node tools/build-variants.mjs --check        # 只校验，不写盘（出包前跑）
```

`extract-dict.mjs` 必须在后两个脚本之后跑：它沿用现有 9,574 字的 MMAH 元数据
（多音字与课本部首写法更完整），其余字从 Unihan 16.0.0 的 `kMandarin` /
`kRSUnicode` / `kTotalStrokes` 补齐，产出：

- `strokes/dict.json`：20,945 字（CJK 基本区 + 原字库 43 个补充字）；
- `strokes/dict-ext-a.json`：扩展 A 区 6,561 字；
- `strokes/dict-ext-b.json`：扩展 B 区 42,720 字；
- `strokes/dict-manifest.json`：三档字数清单（设置页直接读）。

《通用规范汉字表》级别来自 Unihan 的 `kTGHZ2013` 与 `tools/data/` 里的一级/二级
字表（三级由全集相减得出），逐字写入 `tghz` 字段（0–3）。一级/二级字表的出处与
许可见 `tools/data/README.md`。Unihan 部分按 **Unicode License** 分发，许可全文
随包在 `rawfile/licenses/UNICODE-LICENSE.txt`。

坐标系 1024×1024、y 轴朝上；每个字有 `strokes`（轮廓 SVG 路径，M/L/Q/C/Z）
和 `medians`（中线点列）。输出按 64 码点分桶，详情页按需加载单桶（~200KB）并做 LRU 缓存，
避免启动时解析 29MB 全量数据。

## 离线预览

不装机也能核对渲染几何：用真实数据 + 真实 PathParser 生成 SVG 帧，转成 PNG 看：

```bash
node tools/preview-render.mjs   # 产物在 tools/.cache/preview/*.png
```

## 测试

```bash
node tools/verify-data.mjs   # 基础/扩展字表与 manifest 对账；9574 字按设备端公式取数、11 万条路径全解析
node tools/build-variants.mjs --check  # 简繁对照与 Unihan 数据源对账
node tools/test-scorer.mjs   # 评分器：贴准/抖动/写歪/写一半/乱涂/来回涂/绕圈/点画 共 32 项断言
node tools/test-scorer.mjs --all  # 另跑全量回归：9574 字 / 112617 笔完美描摹不得误拒（约 5 秒）
```

脚本会先把对应的 `.ets` 源码同步到 `tools/.cache/*.ts`，再由 node 直接执行
（TypeScript 直跑），保证测的就是设备上跑的同一份实现。
