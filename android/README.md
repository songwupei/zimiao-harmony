# 字苗 · Android 版

鸿蒙 1.4.3 的 Android 移植（Kotlin + Jetpack Compose）。1.4.5 起同步鸿蒙的
全量字义（`all.json`，9,574 字），并内置三档字形字体（70,226 字）；
鸿蒙端仍是 1.4.3。与鸿蒙版：

- 应用名：字苗
- **applicationId**：`com.songwupei.zimiao.android`（可与鸿蒙版并存）
- **产物名**：`字苗-<版本>.android.apk`
- 数据：构建时从 `../entry/src/main/resources/rawfile/` 同步，**不在这里改数据**

## 构建

```bash
cd ~/harmony/apps/zimiao/source/android
./build.sh debug      # 或 release
# 产物：dist/字苗-1.4.5.android.apk（release 用正式 release keystore 签名）
```

工具链复用咿呀毅芽那套（`~/harmony/apps/yiyayiya/.android-sdk`、`.gradle-dist`、
`.gradle-home`），不额外下载 SDK/Gradle。要求 JDK 17。

`$HOME` 只读的沙箱/CI 里，先把缓存整份拷到可写目录，再用两个环境变量指过去
（默认行为不变）：

```bash
cp -a ~/harmony/apps/yiyayiya/.gradle-home ~/harmony/apps/zimiao/.gradle-home
cp -a ~/.android ~/harmony/apps/zimiao/.android-home
ZIMIAO_GRADLE_USER_HOME=~/harmony/apps/zimiao/.gradle-home \
ZIMIAO_ANDROID_USER_HOME=~/harmony/apps/zimiao/.android-home ./build.sh release
```

本工程已并入鸿蒙仓库（单仓双端）：`source/android/`，与 `entry/` 同一个 git。

## 已实现（对齐鸿蒙 1.4.3 数据）

| 模块 | 说明 |
|---|---|
| 字库 | 三档 9,574 / 27,506 / 70,226；70,226 外 49 个兼容/Ext C 只做角色层、不进列表；分片 LRU |
| 列表 | 汉字 / 拼音 / 批量查字；1–48 画分段长列表（段头吸顶、段内按部首聚集、顶部笔画定位）；部首·笔画·规范级别·字形四类筛选（faceted）；繁/正/异/台角标；滚动收起「字苗」；简繁提示 |
| 详情 | 田字格 + 逐笔动画（0.5×–2×，上一笔/下一笔/播放/重置）；字形卡；字义 9,574 字 / 组词一级字 / 名句 1,285 字；无分笔字的整字描红态 |
| 练习 | 整字或逐笔提交、v2 结构评分（`StrokeScorer` 逐行移植）、回退、看示范、涂画提示 |
| 描红 | 整字淡淡垫底 + 墨迹，清除重来 |
| 记录 | 同字一条、+1、上限 500；今天/昨天/日期分组；删除/清空；CSV（BOM）/ TXT / STD-001 JSON 导出与导入（与鸿蒙版互通） |
| 设置 | 主题（跟随系统/浅色/深色）、字形标准（自动/大陆/台湾）、字库范围、记录开关 |
| 关于 | 数据来源 + Arphic / Unicode / LGPL 全文；隐私政策；首启隐私浮窗 |

## 验证情况（2026-11-16，Android 12 x86_64 模拟器）

- 字库加载：`base=20945 / strokes=9574`；三档切换 27,506 / 70,226（列表 70,226）
- 详情动画：`三` 三笔逐笔落墨；运笔遮罩正常（录屏抽帧核对）
- 练习：沿中线写「三」第一笔 → 提交通过，进入第 2 笔；看示范红点正常
- 描红、查字记录、主题深色、字形标准台湾（「正/异」角标）均正常
- 导出 CSV / JSON 落盘 Downloads 成功；清空后导入 JSON 恢复 4 条记录
- 鸿蒙样例互导：`example-self.json` 导入成功（永/苗，R10 payload/记录级未知字段原样保留）；重复导入提示「记录没有变化」；`foreign-lian.json` 正确拒绝并提示「这是「奁」的备份」
- 平板分栏：`wm density 160`（1080dp 宽）下左列表 300dp + 右详情/空态正常
- 自适应图标：`mipmap-anydpi-v26`（奶油底 + 居中前景）

## 内置字形字体（1.4.5）

三份字体只用于单字字形：列表字格、详情字头、无笔顺大字、描红底字、查字记录、
简繁角标；UI 正文仍用系统字体。字体源文件、许可、SHA256、子集生成命令见
`android/fonts/README.md`。

| 档位 | 可见字 | 字体 | 原始体积 |
|---|---:|---|---:|
| 默认 | 9,574 | `LXGW-base.ttf`（霞鹜文楷，基础区 20,945 子集） | 12.6MB |
| 扩展 A | 27,506 | + `LXGW-extA.ttf`（6,561） | 3.9MB |
| 扩展 B | 70,226 | + `Plangothic-ExtB.ttf`（遍黑体，42,720） | 13.8MB |

- `build.sh` 在 rawfile 同步后把 `android/fonts/*.ttf` 拷进 `assets/fonts/`，
  并校验 `fonts/SHA256SUMS`；不装 fontTools 时跳过覆盖断言（release 前单独跑）。
- `GlyphFonts` 按码位选字体，`GlyphText` 只替换单字显示；扩展 B 现在也能
  整字描红，不再显示方框。
- `android/fonts/verify.py` 断言 9,574 / 27,506 / 70,226 三档 0 缺字。

## 1.4.5 字义 + 字体验证（2026-11-29）

- [x] `LexiconParseTest`：`all.json` 9,574 条解析通过；「亨」草稿简释/组词、
  「鼙」小鼓释义/组词、新字空组词；一级 3,500 条与 `level1.json` 逐条相等
- [x] 字体覆盖：9,574 / 27,506 / 70,226 三档 0 缺字（`fonts/verify.py`）
- [x] 字体文件 SHA256 与 `fonts/SHA256SUMS` 一致；三个子集共 30.7MB
- [x] release APK：`1.4.5 / 1004105`，39,459,694 B，正式 release keystore
  签名，非 debuggable；包内 `all.json` 699,042 B + 三份字体
  （SHA256 `78d9781e…`）
- [x] 已发布：Codeberg release `v1.4.5`、F-Droid `1004105`
- [x] `check-android-sync.mjs --release` 通过（371 文件）
- [ ] 真机 / KVM 模拟器 UI 回归：本机无 `/dev/kvm`，TCG 软件模拟下
  `system_server` 被 Watchdog 杀死（`installd.createAppData` 超 60s），
  APK 装不进去；需要在有 KVM 的机器或真机上补验

## 已知待办

- [ ] 练习页平板双栏（详情/列表已分栏）
- [ ] 与鸿蒙版备份互导（Android 侧已导出/导入自测；鸿蒙包待互测）
- [ ] 字义 6,072 条 draft 待人工审校（与鸿蒙共用同一份数据）

## 单元测试

```bash
./gradlew :app:testDebugUnitTest   # 或复用外部 gradle
```

`StrokeScorerTest` 覆盖：直线通过、倒写、涂画、半程、偏离、点画、动画时长。

## 仓库历史说明

2026-11-17 并入鸿蒙仓库（单仓双端）前的 Android 独立 git 提交：

- `704d940` 补鸿蒙备份样例互导记录
- `7a8163e` 平板列表分栏、自适应图标、导出导入回归
- `0b30be3` 按笔画分段长列表 + vsync 动画

并入时未保留独立历史，以本文件记录节点。
