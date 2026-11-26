# 实现记录

与 `ds.md`（工程搭建指令文档）的偏离、以及踩过的坑。动代码前先看这个。

## 〇、设计系统（练字本方向）

视觉身份从「田字格 + 描红」长出来，不用通用 App 模板：

| 令牌 | 值 | 含义 |
|---|---|---|
| 纸 | `#FAFAF7` / 白卡片 / 发丝线 `#E4E1D9` | 近白纸底，用发丝线分隔，不用阴影和圆角卡片流 |
| 墨 | `#23211E`（文字/已写好的笔画/主动作按钮） | 墨色 = 已完成、可落定 |
| 朱砂 | `#C4392A` | **唯一强调色**：正在写的那一笔、成功反馈、选中态 |
| 练字格绿 | `#86AE92` / `#A9C7B3` | 田字格用作业本的绿 |

**深色模式**：同一套语义反相（`Theme.ets`）——纸变砚色 `#17171A`、墨变骨白 `#E9E6E0`
（像粉笔字）、朱砂提亮 `#DE5A3C`、格绿压暗。颜色全部走 `AppConstants.COLOR_*`
（getter 委托 Theme），`AppStorage.setOrCreate('colorModeTick')` 通知各页面与画布
`@StorageProp + @Watch` 重建/重绘；启动窗口深色值在 `resources/dark/element/color.json`。

1.3.0 起主题有**用户选择**（`ThemeSettings`：跟随系统 / 浅色 / 深色，默认跟随）。
强制模式走 `UIAbilityContext.setColorMode()`（API 18+）——它改的是应用级配置，
底部 sheet、AlertDialog、TextInput、Toast 这些系统组件才会跟着换；只换 Theme
调色板会出现「页面黑了、弹层还是白的」。`EntryAbility` 在 `loadContent` 之前把
模式定下来，`onConfigurationUpdate` 按 `darkForMode(用户选择, 系统值)` 求值，
所以固定模式不会被系统变化撬走。系统栏图标颜色是窗口属性，单独用
`setWindowSystemBarProperties` 的 `statusBarContentColor` / `navigationBarContentColor`
设；不设就会在「强制深色 + 系统浅色」时黑底黑图标。

- 列表是**字帖页**：无间隙方格 + 发丝线，不是卡片网格；搜索框是一条书写下划线
- 练习页是**描红本**：底图淡灰，当前目标笔给淡朱底（预告这笔会用朱砂写），
  通过后朱砂笔迹 220ms 淡出露出底下的墨色（"落墨"）
- 刻意避开的默认套路：米色奶油底 + 陶土色强调、圆角卡片 + 统一阴影、
  标题里的 `·` 分隔（"练习 · 块"改成了 `写「块」`）、胶囊搜索框
- 图标：甲骨文「字」（宀+子），字形取自 Wikimedia Commons 公有领域 SVG，
  `tools/make-icon.mjs` 可复现；版本 0.1.x 阶段保持克制

## 〇之二、搜索与筛选

- 数据：`tools/extract-dict.mjs` 产出基础字表 `strokes/dict.json`（20,945 字，约 639KB）、
  扩展包 `dict-ext-a.json`（6,561 字，约 196KB）、`dict-ext-b.json`（42,720 字，约 1,145KB）
  和 `dict-manifest.json`（各档字数）。数组与 `chars` 按下标一一对齐：
  `pinyin` / `pinyinSearch`（去声调小写）/ `radical`（字形附形，如 ⺈氵扌）/
  `radicalMains`（规范主部首，如 刀水手）/ `radicalSources`（0 = GF 0012，1 = 康熙）/
  `strokeCounts` / `hasStrokes` / `tghz`（规范级别 1/2/3/0）
  - 拼音：现有 9,574 字沿用 `meta.json` 的 MMAH 字典值（多音字更完整）；
  - 部首：CJK 基本区全部按 **GF 0012-2009《GB13000.1字符集汉字部首归部规范》**
    （201 主部首 + 99 附形）归部，数据在 `tools/data/radicals/gf0012.tsv`，
    生成/复核流程见该目录 README；扩展 A/B 区不在该规范范围，继续用
    Unihan `kRSUnicode` 的康熙部首，`radicalSources` 标 1；
  - 其余 11,371 字从 Unihan 16.0.0 补拼音/笔画：`kMandarin`（拼音）、
    `kTotalStrokes`（笔画数），部首仍走 GF 0012；
  - 范围 U+4E00–U+9FA5 共 20,902 字，后面保留原字库 43 个部首补充/扩展 A 部件字；
  - 扩展 A 区 U+3400–U+4DBF（去掉与基础区重复的 31 字）、扩展 B 区
    U+20000–U+2A6DF 只补元数据，`hasStrokes` 全为 0；
  - 19 字上游本来就没有拼音（兙兡嗧…），不编造；搜索按汉字仍可命中
  - 部首显示：详情页 `字形附形（主部首）`，如 `⺈（刀）`、`氵（水）`；
    筛选按主部首分组，标签取该组里出现最多的附形，如 `水（氵）`、`手（扌）`
  - 金标用例（改数据后先跑 verify-data）：兔→刀、免→刀、争→刀、化→人、
    军→冖、冬→夂、去→土、意→音、居→尸、电→田、彬→木、赣→音、闻→门、颖→页
- **字库范围三档**：设置页两个开关（累加），加载器里对应 tier 0/1/2：
  - tier 0（默认，全关）9,574 字，只放出 `hasStrokes=1` 的字；
  - tier 1（扩展字库）27,506 字 = 基础区 20,945 + 扩展 A 6,561；
  - tier 2（扩展 B 区，实验）70,226 字 = tier 1 + 扩展 B 42,720。
  开关存在 preferences 的 `dict` 库（`extendedLibrary` / `extendedLibraryB`，
  二号隐含一号）；切换后加载器重建可见字表并广播 `dictTierTick`，列表页据此重载。
  扩展 B 的系统字形多半缺失，详情页明示「只能查字」，不显示描红/练习入口。
- 《通用规范汉字表》标注：`kTGHZ2013` 定成员（8,105 字），`tools/data/` 的一级/
  二级字表定级别，三级由全集相减；详情页在字头下显示「一级字（常用）」等，
  表外字明示「未收入通用规范汉字表」。字表出处见 `tools/data/README.md`。
- 没有分笔几何的扩展字：详情页显示「共 N 画」+「照着写」→ 整字描红页
  （`features/trace/TracePage`）。描红不判笔顺、不打分，只保留笔迹；笔迹存
  字形坐标，折叠/旋转/分屏不丢。扩展 B 区连字形都可能没有，只给提示、不给入口。
- 搜索：含汉字 → 字面匹配；纯字母 → 拼音全拼（去声调、v→u，多音字任一读音命中，
  子串匹配："shui"→水睡税谁，"miao"→苗妙庙）；搜索词归一化与
  `extract-dict.mjs` 的 stripTone 保持一致
- 筛选：部首 / 笔画数 / 规范级别 三个入口（同构的半模态面板：字符/数字 + 各自字数，
  按频次降序；规范级别固定为一级/二级/三级/未收入四格），与搜索取交集；
  空结果显示指路文案而不是空网格
- **三个选择器联动（faceted）**：每类面板只列另外两类与搜索词下真实存在的选项，
  计数实时重算，零选项隐藏——面板里选不出空结果（`refreshFacets()`）；
  切换字库档位后同样重算
- 列表是 `List + ListItemGroup + LazyForEach` 做吸顶分段（2026-11-22 从 ForEach
  换回懒加载，见三之十）。**段的键必须带内容**（`笔画:列数:字数:逐字哈希`），不能
  只用笔画数：搜索/筛选前后同一个笔画数的段一直都在，ArkUI 见到键没变就直接复用旧
  组件、不把新数据同步给子组件（见三之九）。同理，简繁提示芯片的键带上了 `label`。
- 数据源许可：MMAH 字典衍生自 **Unihan / CJKlib**，许可 **LGPL-3.0-or-later**
  —— 2026-10-08 按上游 `COPYING` 核实（两个独立镜像逐字一致）并修正；
  此前记的 "CC-CEDICT / CC BY-SA" 是错的。新增的 Unihan 字段按
  **Unicode License** 分发（可商用，保留版权与许可声明）；两份全文随包在
  `licenses/LGPL.txt`、`licenses/UNICODE-LICENSE.txt`，关于页可读
- 版本：`AppScope/app.json5` versionName **1.0.1** / versionCode **1000001**
  （1.0.0 已提审被打回，重提见 `TODO.md` 第〇节）；
  升级安装注意 versionCode 只能递增（降级会被设备拒装，需先卸载）

## 一、与 ds.md 的偏离

| ds.md 的说法 | 实际做法 | 原因 |
|---|---|---|
| DevEco Studio 建工程 / API 26 (HarmonyOS 7) | 手工搭标准 hvigor 工程；**1.0.2 起**用 26.0.0.851 工具链编译，`compatibleSdkVersion: 6.0.0(20)`（此前 `5.1.0(18)`） | 本机没有 DevEco GUI，走命令行套件；一开始只有 5.1.0.840（API 18），2026-10-12 才有第二套 26.0.0.851 并把编译线切过去（坑见上一节） |
| 笔画数据从 cnchar 源码提取 | 改用 `hanzi-writer-data`（Make Me a Hanzi 衍生） | 实测 cnchar 系（`cnchar-order` 70KB、`cnchar-draw` 56KB）里 **0 条 SVG 路径**，只有笔画数/笔画名等元数据，做不了轮廓动画。hanzi-writer-data 的 `strokes`（轮廓）+ `medians`（中线）正是需要的格式 |
| `product/default/src/main/ets/...` 目录 | 标准 `entry/src/main/ets/`，内部分 `common/` `features/` | ds.md 的布局不是可编译的 hvigor 布局；分层思想保留 |
| medians 是 `"M ..."` 字符串 | medians 是点数组 `[[x,y],...]` | 数据实际格式如此，且点数组更好做采样/打分 |
| 平面单文件 JSON | 按 64 码点分 353 个分片 + LRU 缓存 | 全量 29MB，启动时整包解析会卡；分片后详情页只解析 ~200KB |

## 一之二、工具链升级：SDK API 18 → 26（1.0.2，2026-10-12）

本机两套 Command Line Tools 并存（分工写在 `~/harmony/env.sh` 头部）。1.0.2 起本工程
从 **5.1.0.840 / API 18** 切到 **26.0.0.851 / API 26（hvigor 6.26.8）**。切换点只在
本工程的两个构建脚本里（`source env.sh` 之后显式覆盖 `HARMONY_HOME` **和 `PATH`**），
**没动 `env.sh`** —— 工作区里其他应用还在用 API 18 那套。只改 `HARMONY_HOME` 不改
`PATH` 会「一半新一半旧」（SDK 指新的、hvigorw 还是老的），报错很难懂。

**三个版本字段是独立的**（新 hvigor 的 build-profile schema），别当一件事：

| 字段 | 值 | 管什么 |
|---|---|---|
| `compileSdkVersion` | **故意不写** | 编译器与可见 API 范围。写了会与工具链自带 SDK 比较、报 `00303313`；不写则默认用工具链那套，以后升工具链也不用回来改 |
| `compatibleSdkVersion` | `"6.0.0(20)"` | **低于此值的设备装不上**。1.0.2 起放弃 HarmonyOS 5.1.x 及更早的设备 |
| `targetSdkVersion` | `"26.0.0"` | 系统按哪个版本的行为兼容层跑 |

**版本串格式在 API 26 处分叉**（是报了 `00306042 Specification Limit Violation`
才知道的）：API 10~25 用 `'5.0.0(12)'` 这种带括号的产品版本串；**API 26 起是
`'26.0.0'`，没有括号**。而 `targetSdkVersion` 又额外只认纯版本号形式 —— 写 `26`
报 `00308018 api version parameter is illegal`，`26.0.0(26)` 两边都不认。

其余实测结论：

- hvigor 6.26.8 **原样接受** `modelVersion: 5.0.0`，`hvigor-config.json5` 不用迁移
- 新 SDK 的 `hap-sign-tool.jar` 在**同样的相对路径**（`sdk/default/openharmony/toolchains/lib/`），
  签名单里的 `-compatibleVersion` 跟着从 18 改成 20
- 新编译器的告警 `Function may throw exceptions. Special handling is required.`
  指向 `PrivacyConsent.record()`（35~39 行）与 `RawFile.readText()`（8 行）——
  两处都在 async 函数里、调用方都有 `.catch()`，抛出来是 rejected promise，
  **不是 bug**，暂不处理
- `deviceInfo.apiAvailable(20)`（API 26 引入）是「低 compatible + 用新 API」的官方解药：
  编译器在 ets-loader 里专门识别它来豁免 since 检查。本次把 compatible 抬到 20，
  API ≤ 20 的能力可以直接用，不必写这个分支；API 21+ 仍会触发 since 检查
- **没人 import 的 `.ets` 文件不会被类型检查**（实测：往一个未引用的文件里写
  `const x: number = "字符串"`，`assembleHap` 照样 BUILD SUCCESSFUL）。新写的工具
  文件在被引用之前，编译通过**不能**当成它没问题 —— 要么先接上引用，要么单独验

⚠️ **行为变更清单没有离线来源**（华为开发者联盟的文档抓不到）。`targetSdkVersion`
从 18 抬到 26 会启用新的行为兼容层，本次以「升级后逐页冒烟」作为回归证据；
若后续发现某条行为变更影响本应用，再单独处理。

升级当天在折叠屏（Mate X5 内屏 712×799vp）上的冒烟结论：首启门槛 → 列表 → 详情 →
练习 → 关于全部正常渲染。**但恰好暴露出详情/练习页在大屏上溢出**（`width('88%')
.aspectRatio(1)` 算出的 627vp 方块超过可用高度，压在控制按钮下面）—— 这是
大屏适配要修的东西，不是升级引入的。深色模式回归见 `TODO.md`。

## 一之三、折叠屏 / 平板适配（1.0.2 B 段）

### 断点用 window API，**不要用 mediaquery**（实测踩过）

第一版断点用 `UIContext.getMediaQuery().matchMediaSync('(min-width: 600vp)')`，
在平板上（窗口实测 1440×960vp）**恒为 false**，而且换五种条件串写法
（`(min-width: 600vp)` / `(width>=600vp)` / `(width >= 600vp)` / `(min-width:600vp)`
/ `(width>600vp)`）全部 false、之后也没有 change 回调。
对照日志能确认窗口就是 1440×960vp，所以**不是时机问题**：`matches` 是注册那一刻的
快照（`aboutToAppear` 时 UI 还没排布，量到 0×0），首帧排布完成后没人再刷新它。
掉进这个坑的现象是「断点永远是窄屏」，而所有尺寸相关的代码看起来都对。

现在走 `window.getLastWindow(ctx)` + `getWindowProperties().windowRect` +
`on('windowSizeChange')`，px2vp 换回 vp 后判定，并把**真实尺寸打进日志** ——
断点不对时一眼看得出是尺寸没拿到还是判定写错了。

### 两条判据管两件不同的事

| 判据 | 粒度 | 阈值 | 管什么 |
|---|---|---|---|
| 分栏 | **窗口**（window API） | 宽≥600 且 高≥600vp | 字表要不要常驻在左边 |
| 双栏 | **页面自己的盒子**（onAreaChange） | 宽≥840 且 高≥500vp | 这个页面有没有地方摆两栏 |

分开的理由：Split 之后内容区只剩「窗口宽 − 导航栏宽」（折叠屏展开 712−280=432vp），
在那里硬凑双栏，田字格只剩 ~190vp，还不如单栏的 ~406vp。所以折叠屏展开走单栏、
只看得到横屏平板摆双栏。高度下限顺带挡掉手机横屏（744×440）。

### 尺寸一律「量自己」，绝不从画布 ctx 反读

`width('88%').aspectRatio(1)` 那套是**用宽度反推高度**，横屏/展开/悬停都会顶破屏幕
（1.0.1 在折叠屏展开态实测：627vp 的方块把「上一笔/播放笔顺」压在底下）。
现在改成：量取容器 → `LayoutMath.boardSide(宽,高)` 算出边长 → **钉死**在内层 Stack 上。
再也不从 `ctx.width/height` 反读边长 —— 反读拿到的是上一次排布的结果，
而它是打分坐标系的原点，折叠/旋转后的头一帧就是错的。

练习页的笔迹因此全部改存**字形坐标**（`GlyphTransform.fromGlyph` 投影回屏幕绘制），
尺寸变化不用清空、不丢写到一半的笔。

### 练习页：整字写完再提交

抬手即一笔，`pendingStrokes` 攒着，提交时从 `progress` 起**逐笔前缀验收**：
对的笔落墨，遇到第一笔不对就停，已对的部分留着。于是「一笔一提交」和
「整字写完再提交」是同一套逻辑的两个特例，不需要分成两种模式。

### 怎么验的（1.0.2）

- **离线**：`tools/test-layout.mjs` 40+ 断言（12 种真机档位、坐标往返闭合、
  Navigation 硬约束）；`test-scorer.mjs` / `verify-data.mjs` 回归全过
- **模拟器**：`Emulator` 自带 `-screenProfile`/`-foldedState`/`-screenshot`，
  折叠屏（Mate X5）和平板（MatePad Pro 13）各建一个实例，逐屏截图核对
- **真触摸**：`hdc shell uinput -T -m x1 y1 x2 y2 <smooth>` 能画出真笔画 ——
  按标准中线的屏幕坐标画「二」「一」并提交，判定通过、落墨正常。
  **这是坐标系改动的关键证据**：若 `side` 或投影错了，画在正位置的笔也会被判歪
  （注意：`uinput -T -m` 的平滑时间只能给一个参数，多给会被当成 keep time 而失效；
  分三条命令发 down/move/up 也不行 —— 进程一退触摸就被系统取消）
- **折叠往返**：`-foldedState close/open`，断点跟着变（712×799 宽屏 ⇄ 346×801 窄屏），
  用户手里的字不丢
- **深色**：设置里切 Dark，列表/详情/分栏空态都正常（空态是 ComponentContent，
  不在组件树里，主题切换时得主动重建，见 `Index.onThemeChanged`）

## 二、关键实现决策

- **坐标变换**：数据是 1024×1024、y 轴朝上。画布用
  `setTransform(s, 0, 0, -s, 0, size - s*OFFSET_Y)` 一步翻转+缩放。
  实测 9574 字轮廓包围盒中心在 y≈399（几何中心 512），数据集整体偏下 113，
  统一上移（`GlyphTransform.OFFSET_Y`）让字落在田字格正中；**画布绘制与练习打分
  必须都走 `GlyphTransform`**，否则笔迹与标准字形会错位。水平方向实测居中，不动。
- **逐笔动画**：两层 Canvas。底层画已完成笔画；顶层只画当前笔——先整笔填充轮廓，
  再 `globalCompositeOperation = 'destination-in'`，用沿中线推进的粗折线（带宽 150/1024）
  做遮罩求交。进度 ≥ 0.93 时直接整笔落墨，抹掉遮罩前缘毛刺。
  这样得到的运笔视觉接近 hanzi-writer，且不依赖 OffscreenCanvas。
- **落墨过渡**：一笔写完不再瞬间由朱变墨，朱砂在 180ms 里淡出、露出底下 done 层的
  墨色（`ANIM_SETTLE_MS`）。淡出与下一笔的起笔重叠，动画层 `redrawAnimLayer`
  同时画"淡出中的上一笔"和"书写中的当前笔"；最后一笔没有后续计时器，
  由独立 fade 计时器收尾（同时修掉了"最后一笔画完朱砂残留在动画层"的旧 bug）。
- **动画接力**：父页在 `onStrokeDone` 里递增 `playToken` 触发下一笔（子组件不做连播调度）。
- **离线验证**：`tools/preview-render.mjs` 复用真实 PathParser（node 直接跑 .ets 复制出的 .ts）
  生成 SVG 帧转 PNG，装机前已核对过 一/口/永/女/赢 的静态与半程运笔帧（见 tools/.cache/preview）。
- **签名**：沿用 habit/奁 的账号级 p12/cer，`keyAlias` 仍是 `habit-debug`；
  p7b 按包名单独生成，等 AGC 下载。
- **许可合规**：首页右上「关于」→ 关于页展示数据来源/改动说明与 Arphic Public License
  全文（运行时从 `rawfile/licenses/` 读取，不重复维护文本）。
- **练习评分**（`StrokeScorer` v2）：原则是「容忍手抖，不容忍涂画」。软分仍是对称平均
  距离（用户点→中线、中线重采样点→用户折线，取平均；按 1024 归一化，比值 ≤ 0.115），
  但通过与否先过结构硬门：起收笔锚点、中线覆盖率（≥90%，保留“收笔短 15% 宽容通过”）、
  离群点 p95/max、平滑后路径长度比（≤2.0）、回退率（≤25%）、倒写方向。涂画在判定顺序
  里排最前，避免“乱涂但碰到了端点”被报成端点错误。点画（中线 <160）不判方向，单点
  轻点也接受。每个失败原因有独立常量（`StrokeFailReason`），提示不再出现数字；通过且
  各项干净才给 `praise`。离线断言 32 项：`node tools/test-scorer.mjs`，含来回涂/绕圈/
  大波浪/两笔连写等对抗样例；`--all` 另跑全量 9574 字 / 112,617 笔完美描摹回归。
- **练习交互**：可一次攒多笔提交，也可一笔一提交；按 target 下标逐笔验收，遇到第一笔
  不通过就停——已通过的落墨，未通过的留着重写。判对的笔可以「回退」逐笔退回：先清
  pending 草稿，再 pop 已通过的笔；整字写完后也能退最后一笔。「再练一遍」才清空全部。
- **示范与触摸守卫**：提交失败自动播一次中线示范（朱砂小圆点沿中线跑），「看示范」可
  手动重播，孩子一落笔就停。只认单指；`TouchType.Cancel`（系统/手势抢走触摸）丢弃半截
  笔迹而不是提交；第二根手指加入时作废当前笔。画的过程中路径长超过目标笔 2.2 倍会即时
  提示“不要来回涂”（真正的判定仍以提交时的评分为准）。
- **练习页视觉**：底下是同一个 `PathParser` 出的淡灰整字底图，当前目标笔加深并在起笔处
  画一个朱砂圆点；用户笔迹线宽 34/1024（`AppConstants.PRACTICE_INK_WIDTH`）。

## 三、许可义务（不要删）

笔画数据是 Arphic Public License：可商用、App 代码不必开源，但要求
① 随分发附 `ARPHICPL.TXT`（已在 `rawfile/licenses/`）；
② 格式转换算“修改”，须注明改动并提供数据获取途径（已在
`rawfile/licenses/STROKE-DATA-NOTICE.txt` 与各分片的 `meta` 字段注明；
**如果上架，建议在应用内“关于/开源许可”页展示这两份文本**——v1 尚未做这个页面）。

## 三之二、上架准备（2026-10-06 起）

- **隐私政策**：应用内页面 + 商店文本同源（`rawfile/licenses/PRIVACY-POLICY.txt`）。
  字苗是纯离线：无网络权限、零收集、练习笔迹仅驻内存——比咿呀毅芽的合规面还小。
- **提审材料**：`docs/上架提审材料.md`（照咿呀毅芽的同名文档改，那份是实际走通过
  华为审核流程的清单；注意里面**没有软著这一步**，个人开发者该流程未要求）。
- **发布构建**：`tools/build-release.sh`——release 模式编译；签名发布证书优先
  （`signature/zimiao-release.{cer,p7b}`，未就位则退回调试签名并警告）；
  自带发布不变式自查：**发布包不得含 INTERNET 权限**（现在是零权限）。
- 待办（AGC/主体侧）：建应用、发布证书 + 发布 Profile、邀请测试一轮、
  「字苗」商标查询（9/41/42 类）、（若商店要求）应用备案。

## 三之三、首启隐私门槛（2026-10-09，已于 2026-11-10 由平台托管取代）

- **打回意见**：指南 7.5——"首次启动、注册登录界面均未明确提示用户阅读隐私政策"。
  字苗**无注册、无登录**，要满足的是"首次启动弹窗"这一支（回复话术见
  `TODO.md` 第〇节）。
- **结构**：`common/utils/PrivacyConsent.ets`（状态存取）+
  `features/privacy/components/PrivacyGate.ets`（门槛 UI），`pages/Index` 按
  `agreed` 分流——**未同意不构造主界面**（Navigation 都不建）；「不同意」接
  `terminateSelf()` 退出。「查看全文」在**应用内**渲染 rawfile 政策文本
  （字苗纯离线，不跳系统浏览器）。结构对齐「奁」1.0.1 已过审的门槛。
- **状态**：preferences 库 `privacy`，记 `agreed / version / agreedAt`。
  判定 = `agreed === true && version === POLICY_VERSION`（现 `2026-10-09`，
  与政策文本头部一致）。**读失败按未同意处理**（fail-closed）。
- **首帧无闪**：`Index.aboutToAppear` 用 `getPreferencesSync` 同步读，首帧即
  分流——不会先闪一下主界面再弹门槛。
- 政策文本改动 = 升 `PrivacyConsent.POLICY_VERSION` → 老用户自动重弹。
  **两份副本一起改**：`rawfile/licenses/PRIVACY-POLICY.txt`（主）+
  `~/harmony/apps/zimiao/store/privacy.md`（网页版，改完重发 pages）。
- 关于页版本号改为 `bundleManager.getBundleInfoForSelfSync` 动态读（原写死 1.0.0）。

## 三之四、改用平台隐私声明托管（2026-11-10，1.2.1）

- **审核意见**：应用已接入华为标准化隐私声明托管服务，但应用自身仍构建首启
  隐私门槛，首次打开会连续出现两个隐私弹窗。
- **处理**：删除 `PrivacyGate.ets` 与 `PrivacyConsent.ets`，`pages/Index`
  直接进入主界面；首启同意完全交给平台托管服务，应用不再读取或保存同意状态。
- **保留**：「关于 → 隐私政策」继续读取随包的
  `rawfile/licenses/PRIVACY-POLICY.txt`，用户随时可查看完整政策。
- **隐私政策**：版本升至 `2026-11-10`；应用内与网页版同步把「同意记录」
  改为由平台托管服务处理、应用本身不读取不保存。

## 三之五、查字记录 / 导出 / 主题（2026-11-15，1.3.0）

### 数据层

- **为什么不用 preferences**：`preferences.MAX_VALUE_LENGTH = 8192` 字符，
  500 条记录会顶满（现有设置只存两个 bool 正是因为这个约束）。改用
  `filesDir/lookup-history.json`（内部 `{v, records, keep}`，约 25KB），
  临时文件 + rename 原子写，串行化 + 合并突发写盘。
- 读坏了（JSON 坏 / `v > 1`）改名 `*.bad-<ts>` 留档，从空开始；坏文件不会
  被下一次写盘悄悄覆盖。
- 记录钩子在 `CharDetailPage.aboutToAppear` 的数据加载成功处（字不存在、
  加载失败不记）；`HistorySettings` 开关默认开，关掉只停止新增，已有记录不删。
- 上限 500 条；同字只留一条，再看 `count + 1`、提到最前。
- 导入合并：同字 `at = max`、`count = max`，所以同一份备份重导幂等；
  两台设备的次数不累加（用户 2026-11-15 定的口径）。

### STD-001 备份

- `payloadKind = zimiao.history`，`payloadVersion = 1`；payload 只装
  `{ records: [{ char, at, count }] }`，不装主题/字库开关。
- `at` 用 epoch 毫秒（R5 登记），`exportedAt` 用 ISO UTC；`appVersion` 从
  `bundleManager` 读、`device` 从 `deviceInfo.productModel` 读，失败给空串。
- R8 四档文案在 `LookupHistory.parseBackup()`；整份校验，任何一条坏就拒绝，
  不半量导入。R10 的未知字段存本机文件的 `keep` 段（payload 级 + 记录级），
  导出时先铺未知键再压认识键，清空记录时一起清。
- 样例在 `docs/standards/samples/`（12 份），`node tools/test-history.mjs`
  逐份断言；贯标声明 `docs/standards/implementation.md` 已改「符合」。
- 报表（CSV/TXT）不是备份：文件名 `字苗-查字记录-*.csv/.txt`，不套 R1；
  备份文件名 `字苗-备份-YYYY-MM-DD.json`。CSV 带 UTF-8 BOM，Excel/WPS 直开。

### 配速

- `StrokeCanvas` 早就有 `speed`，但详情页写死 `1×`；1.3.0 把它接到 UI：
  详情页「配速 0.5× / 1× / 1.5× / 2×」，`PlaybackSettings` 存 preferences，默认 1×。
- 时长计算抽到 `AnimTiming.strokeDuration(len, speed)`：基础 350–1100ms，除以配速，
  再钳 200–2400ms；2× 短笔不会一闪而过，0.5× 长笔不会拖太久。
- 播放中改配速：`@Prop @Watch` 重启动当前笔，chaining 保持；静态时只影响下一次。
- 练习页「看示范」按同一配速缩放 600–1500ms 的底时长。
- `tools/test-anim.mjs` 断言四档 / 上下限 / 退化输入。

### 简繁互查提示

- 底层 1.2.0 已有 `VariantLoader.family` + 单字互搜；1.3.0 在搜索框下加一条
  `简繁 [简 国] ⇄ [繁 國]`，只对单字、非拼音、有对字形时显示。
- 对字形 chip 点击走 `openDetail`（宽屏 replace，窄屏压栈），不新增数据、不改排序。
- 一简多繁（发 → 發/髮）全摆出来；繁体专用字反向显示「简」。
- 乾/著/於这类本身也是规范字的，不做反向提示（数据有意不登记，避免「乾 → 干」
  脱离语境误配）。

### 主题

- `ThemeSettings` 存三档；设置页三段控件；切换时**先把 cached 改成新模式**再
  `setColorMode`（它可能同步触发 `onConfigurationUpdate`，那里读 cached() 决定
  系统栏），固定浅/深立刻 `applyPalette`，跟随系统交给回调。
- `EntryAbility` 在 `loadContent` 前定模式，避免首帧闪；系统栏图标色单独设
  （`statusBarContentColor` / `navigationBarContentColor`）。
- `PrivacyPage` 补了 `colorModeTick`（之前系统切深浅时它不刷新）。
- 已知：启动图走 `resources/dark` 限定符，强制深色而系统浅色时会闪一下白，
  时间很短，不处理。

### 验证

- `node tools/test-history.mjs` 全过（含 12 份样例逐档文案、R10 往返）；
  `./tools/build-and-sign.sh` 编译 + 签名通过。
- 2026-11-15 平板模拟器 `zimiao_pad` 实测：12 份样例逐份导入、CSV/TXT/JSON 导出、
  R10 往返、记录/重启/删除/清空/开关、主题深/浅/跟随/重启/状态栏全过。
- 2026-11-15 手机模拟器 `lian_test` 实测：简繁提示正反向、点 chip 进详情；
  配速 0.5×/2×、2× 重启保持、2× 播完 8 笔；练习页「一」一笔通过；6 张截图已重拍。
  `node tools/test-anim.mjs` 全过。
- 模拟器起不来的根因与绕法见 **三之六**。

## 三之六、模拟器 / KVM：DSH 沙箱遮住了 `/dev/kvm`（2026-11-15）

**现象**：`Emulator -start` 报 `KVM device not found`，`devecocli emulator start`
返回成功但实例仍 `stopped`；`/dev/kvm` 不存在，但 `lsmod` 有 `kvm_intel`/`kvm`，
`/proc/misc` 有 `232 kvm`，`/sys/devices/virtual/misc/kvm/dev` 是 `10:232`。

**根因**：DSH 的 bash 沙箱每条命令都用
`bwrap --ro-bind / / --dev /dev --unshare-pid ...` 包一层。`--dev /dev` 用最小
tmpfs 覆盖 `/dev`（只有 null/zero/random/tty…），宿主 devtmpfs 里的 `/dev/kvm`
被藏起来；容器 `CapEff=0`、`NoNewPrivs=1`，`mknod` 也补不了。

**绕法**：`bash` 工具的 `sandbox_permissions: danger-full-access` 会绕过 bwrap。
在完整权限下 `ls -l /dev/kvm` 可见（`crw-rw-rw- root kvm 10,232`），
`Emulator` 日志出现 `KVM is supported and accessible`。启动命令：

```bash
# 用后台作业跑，进程才不会被命令结束时收走；普通沙箱里的 hdc 仍可连 127.0.0.1:10002
/home/songwp/harmony/command-line-tools-26.0.0/emulator/Emulator \
  -start zimiao_pad -noWindow -hdcPort 10002
```

- `-accel tcg` / `-qemu -accel tcg` 都不认；x86_64 镜像必须 KVM。
- `zimiao_pad` 是 2880×1920 平板；`hr611` 是 1320×2232 手机。
- 普通沙箱里 `ps` 看不到模拟器（`--unshare-pid`），判断是否在跑用
  `hdc list targets` 或 `hdc tconn 127.0.0.1:10002`。
- 停止：在完整权限下 `Emulator -stop zimiao_pad`（或 `devecocli emulator stop`）。

**主题的另一处时序坑**：`setColorMode` 可能同步触发 `EntryAbility.onConfigurationUpdate`，
那里用 `ThemeSettings.cached()` 决定 palette / 系统栏。若等 `save()` 之后才更新缓存，
切回浅色会出现「页面浅了、状态栏还是黑底白图标」。修法是 `setCached(mode)` 放在
`setColorMode` 之前（`SettingsPage.changeTheme`），失败回退时同样先 `setCached(prev)`。

## 三之七、1.4.0 简繁分层（设计，2026-11-16）

- 决策：加「字形标准」地区设置，**只控字形标注**；选项 `自动 / 大陆 / 台湾`；
  默认跟随系统 + 手动覆盖；完整 CN/TW/异体分层；1.4.0 等评审。
- 香港/澳门 1.4.0 不做：DB 只有台湾标准层 + HKSCS 字符集，没有香港字形表；
  `Region` 枚举预留 `hk/mo`。
- 关键：`variants-official.json` 三份导出没有 `tw_standard`/`conflict_type`，
  这两列在 `hanzi.db`；1.4.0 必须新增 `variants-region.json`，不能只接三份文件。
- 设计/数据合同/测试：`docs/data/1.4.0-简繁分层.md`；
  原始规格归档：`docs/data/APP-INTEGRATION.md`。
- 数据 gate：17 个繁体待复核、46 组异体缺口、424 个别名、282 个释义缺口；
  收口前不改 App、不动 1.3.0 包。
- 核心范围：8,105 规范字的关系层 + 34,994 繁体/异体角色层 +
  29,824 台湾异体（含 3,297 tw-unmapped、99 tw-only），叠在 70,226 字库上；
  字体不随包。
- 原型（`docs/data/prototype/`）：34,994；29,824；3,297；99；2,523 有释义；
  紧凑角色层 1.38MB；34,944 在 70,226 内，50 个在外（1 个 〓 + 49 个兼容/Ext C/D/E，
  后者 1.4.2 起只做角色层，不再进可见列表）。

## 三之八、1.4.0 落地（2026-11-16）

- 数据：`variants-region.json` 7,507 条（3,177 官方附件1 + 4,330 只有台湾标准形）；
  `traditional-library.json` 34,994（29,823 台湾异体，DB 29,824 含 `〓`；
  3,297 无大陆映射；99 tw-only；50 个 70,226 外字符，49 supplement，`〓` 跳过）；
  rawfile 合计约 2.8MB。
- 代码：`VariantIndex` / `TraditionalIndex` / `RegionSettings` / `VariantStore`；
  列表繁/正/异/台角标、字形筛选、提示；详情字形卡；设置「字形标准」。
- 浏览/笔画/部首三模式：笔画/部首横向索引；`Grid.onScroll` 触发
  `AppStorage('listTitleCollapsed')`，`Index` 的 Navigation `.hideTitleBar`
  收起「字苗」；`onReachStart` 恢复。
- 测试：`test-variant.mjs`（10 用例 × 2 地区 + 重复/回退/计数）通过；
  `test-history` / `test-layout` / `test-scorer` 通过；debug 构建通过。
- 1.4.0：versionCode 1004000；已出包（git `39b91e0`，`.hap` `808b694d…`、
  `.app` `fc4e34a9…`；`store-check` 无硬伤）；浏览/笔画/部首三模式、滚动
  收起「字苗」、台角标修复已进包；手机已装，截图待补。
- 数据仍是 05-data 2026-11-15 评审版：17 个繁体、46 组异体、424 个别名、
  282 个释义未收口；`variants-region` 的 review 条目不显示繁/正体。

## 三之九、1.4.1 单字搜索不刷新：ForEach 段键只用了笔画数（2026-11-22）

**现象**：1.4.1 真机上输入单个汉字（如「材」），底栏变成「找到 1 字」，但网格
仍是首屏那一大片，材埋在七画几百字里；输入两个汉字（如「木材」）却正常。
拼音、部首/级别/字形筛选也都不刷新。

**根因**：分段列表外层 `ForEach` 的键写的是 `` `${sec.stroke}` ``。ArkUI 的规则是
非首次渲染时键值已存在就**不创建新组件，直接渲染上次那个组件**，也不会把新数据
同步给子组件（`ForEach` 文档「非首次渲染」「数据变化不渲染」）。首屏已经把 1–48
画的键全建过，搜「材」得到的新「七画」段键仍是 `7`，于是复用的是首屏
「七画 · 589 字」那一段。批量段的键 `-1` 首屏不存在，所以两个字反而正常。
1.4.0 及以前用的是 `LazyForEach` 平列表，`2e1a6ae` 改分段列表时引入，1.4.1 回归。

**修法**：`ListSection.key = 笔画:列数:字数:逐字哈希`，外层 `ForEach` 用 `sec.key`。
内容或列数一变键就变，该段重建；没变的段继续复用。批量段同样带内容，顺带修掉
「木材」全选换成「树林」还显示木材、折叠/旋转后列数不重排。另：简繁提示芯片的键
补了 `label`，切换地区（繁/正/陆/台）时标签不再留在旧值。

**回归**：`tools/build-and-sign.sh` 编译 + 签名通过；2026-11-22 在 `hr611`
模拟器（1320×2232）装 **release 包**复验：搜「材」→「七画 · 1 字」、「材」→「李」
（同为七画）、批量「木材」→全选换「树林」、拼音 `cai`、部首「木」→「找到 370 字」
都立即刷新；截图留在 `entry/build/verify-screens/`（构建产物，不入库）。
真机待复验——搜「材」只剩 1 字；折叠/旋转列数；吸顶段头与笔画定位不受影响。

## 三之十、分段列表改回 LazyForEach（2026-11-22）

**为什么**：1.4.1 的分段列表用 `ForEach` 生成 `ListItemGroup`。按 ArkUI 的规则，
List/ListItemGroup 与 ForEach 结合会**一次性创建所有子组件**（只是按需布局/渲染）：
默认档 9,574 字就是 9,574 个格子节点，tier 2 的 70,226 字更重。1.4.0 之前本来就有
`CharListSource`（LazyForEach）——分段改版把它留成了死代码。

**做法**：
- `SectionSource implements IDataSource` 持有 `ListSection[]`；`setSections()` 同时
  更新 `this.sections`、总高信息和数据源（只改数组 LazyForEach 不知道）；
- 外层 `LazyForEach(this.source, sec => ListItemGroup(...))`，内层仍是 `ForEach`
  （单段行数有限；滑出屏幕的段会连节点带格子一起销毁）；
- **`childrenMainSize` 必须给 List 和每个 ListItemGroup 都设**：段头固定
  `SECTION_HEADER_VP = 32`，行高 = 格子边长，段高 = 32 + 行数×行高；
  否则跳远处的段时 List 只能靠估算，实测会卡死主线程。

**两个坑（都在模拟器上踩到并修掉）**：
1. **深滚动位置换数据源**：停在十画时搜「材」，LazyForEach 还按旧偏移算可见区，
   先显示旧段，随后主线程卡死（`THREAD_BLOCK_6S`）。对策：`setSections()` 末尾
   `scroller.scrollToIndex(0, false)` 回顶；搜索/筛选/改列数后都从顶部开始。
2. **笔画定位不能平滑滚动**：`scrollToIndex(i, true)` 会在动画途中把跨过的每一段
   逐段建出来，从一画跳到三十三画（`i = 32`）直接 6 秒无响应。对策：改为
   `scrollToIndex(i, false)` 瞬时跳转。**改这里前先想清楚跨了多少段。**

**验证**：`hr611` 模拟器（1320×2232）装 release 包：全表滚动、跳十画 / 三十三画、
停在三十三画搜「材」、手动滚到五画再搜「材」、「木材」→「树林」、逐键输入 `cai`、
部首「木」筛选、空结果（`zzzz`）后清空，均正常；没有新增 appfreeze 日志。
真机与折叠屏（列数变化）仍待复验。

**注意**：列数变化（折叠/旋转）会让列表回顶；改段头视觉高度必须同步
`SECTION_HEADER_VP`，否则笔画定位会偏。

## 三之十一、1.4.2：可见字表收口与缺字形占位（2026-11-26）

**来源**：AGC 审核「首页-补遗：部分汉字显示为空白」（HarmonyOS 6.0 / API 24）。
1.4.1 已发布，问题不阻塞上架，1.4.2 修。

**根因**：`CharListPage.reloadVisible()` 把 `traditional-library.json` 的 49 个
supplement 追加进了可见字表。它们是 46 个 Unicode 兼容汉字（U+F907…U+2FA12）
+ 3 个 Ext C（𪷿/𪾽/𫕻），pinyin 空、strokeCount 0；系统字体对 astral 兼容区
/Ext C 缺字形 → 空白。安卓只在 tier ≥ 2 追加，鸿蒙每档都追加，两端列表数也
不一致（9,623/70,275 vs 9,574/70,226）。

**口径（三层）**：
- 收录：dict 70,226 + traditional 角色层 34,994（49 个 role-only）；
- 可见：dict 当前档 `visibleChars` = 9,574 / 27,506 / 70,226，**列表唯一来源**；
- 可练：9,574（`hasStrokes=1`）。

**实现**：
- 两端删掉运行时追加 supplement；鸿蒙 `metaOf` 的 supplement 兜底一并删掉；
- 兼容汉字 NFKC 折叠：`GlyphFold.ets` / `SearchText.kt`，入口 `splitHanChars`、
  单字关键字、`CharRouteParam`、Android `openDetail/openPractice/openTrace/recordView`；
  只折兼容区、且要求结果仍是一个汉字（`㍿` 不折成「株式会社」）；
- 鸿蒙缺字形兜底：`GlyphCoverage` 用 `graphics.text` 组最小段落取 glyph run，
  **glyph id 0 = 字体链里没字形**；`CharGlyph` 统一画「□ + 码位」，列表/详情/
  记录共用；详情标题缺字形时显示「缺字形」，字头小注给出 `U+XXXX`；
- 安卓保持系统行为：字体缺字时默认画方框 □，与设置页说明一致，不加占位组件。

**探针（2026-11-26，hr611 模拟器）**：`measureText` 对缺字/有字**宽度恒为 90**，
不能靠宽度判；glyph id：木 13912、龜 28364、龘 28360、U+2ADFF 61615（有字形），
U+20000 / U+2F81D / U+FFFF 为 0（缺字）。故检测只对风险区（Ext A/B…、兼容区）
做，按字缓存；常用汉字零成本。

**验证**：默认档底栏 9,574、补遗段消失；tier 2 底栏 70,226，缺字格显示
「□ + U+码位」（U+20000、U+20110 等），有字形的照常显示；详情页/查字记录同样
占位；搜 `龜` 得到「十八画 · 1 字」的 龜；`verify-data` / `test-glyph-fold` 通过。

**真机补充（2026-11-26，ALN-AL10 / debug 1.4.2）**：发布版 1.4.1 卸载后装 debug
（查字记录清空）；默认 9,574、搜「材」/「李」/批量/拼音/部首 370、`龜`→龜
均正常；tier 2 70,226，本机系统字体**能显示全部可见字**（没有出现占位，
说明 glyph id 检测没有误伤）；RSS 291MB；关 tier 2/1 回 9,574，无卡死。

**tier 2 性能（同一轮踩到，均已修）**：
- 排序比较器里调 `metaOf`/`radicalMainOf`：70,226 字 3.7s。改成预计算
  `charMain`/`cp` 等数字数组后 ~0.8s；
- 每次筛选重算四个 facet 计数 + 简繁角色：70,226 字 6.9s。改成
  角色/部首/级别与 allChars 平行缓存、排序数组平行缓存；筛选面板计数改为
  **打开面板时才算**（`applyFilter(true, false)`，不重建列表/不回顶）；
  常用搜索的 applyFilter 降到 ~237ms；
- `ListItemGroup` 内部 ForEach 改为 `LazyForEach`（`SectionRowSource`）：即使段
  被建出来也只创建屏幕内的行。tier 2 滚动/切档 RSS 从 ~1.5GB 降到 ~350MB，
  切换字库档位不再 `THREAD_BLOCK_6S`；
- 简繁角色跟着地区走，换地区时 `reloadVisible()` 重建缓存。

**注意**：改鸿蒙 `SECTION_HEADER_VP` 会动笔画定位；`GlyphCoverage` 走 UI 线程的
`graphics.text`，如果以后要扫全量 70k 字，得改成后台/批量，别在 build 里全量调。

## 四、待办

- [ ] 练习页改版后的真机视觉复查（绿格 + 加深的目标笔/起笔点 + 落墨过渡 + 示范圆点）
- [x] 评分 v2：结构硬门 + 方向校验（来回涂/绕圈/大波浪拒绝）；练习页回退、示范、
      触摸 Cancel/多指守卫（2026-10-21）
- [ ] 上线前核实 MMAH 字典的许可条款（README 未取到）
- [ ] HAP 里 rawfile 是未压缩的（31MB）。可选优化：预压缩分片 + 运行时解压，或改按需下载
- [ ] 字卡/详情可考虑加拼音发音（TTS）、手写笔迹留存等
