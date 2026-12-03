# 字苗 · 待办

> 分两条线：**上架线**（只差 AGC/主体侧操作）与**工程线**。
> 恢复工作的完整说明见 `HANDOFF.md`；动代码前先看 `NOTES.md`。

**更新时间**：2026-12-03
**状态**：**1.4.3 鸿蒙包已签，待 AGC；Android 1.4.5 已发布到
Codeberg/F-Droid（字义 + 内置字形），版本级签字原文待确认；
1.4.3/1.4.4 Android 未发布**。1.4.5 之后双端继续处理风险与 draft 简释。
1.0.1 见第〇节，1.0.2 见第一节，1.0.3 见一之五，1.1.0 见一之六，1.1.1 见一之八，
1.2.0 见一之九，1.2.1 见一之十，1.3.0 见一之十一。

> **2026-12-03 修复**：扩展字库 16,454 条 `pinyinSearch` 的音节内空格已清掉
> （骉 `biao` 可搜）；桌面笔画筛选改为按字表派生，全量档能到 52/64 画并显示
> 每画字数。版本 1.4.4 / 1.4.6 / 1.5.3，详见
> `docs/2026-12-03-拼音检索与笔画上限修复.md`。

## 发布签字 · 1.4.3（2026-11-27）—— 已签，待提审

> 这是当前发布包的常驻记录；改任何数据/重新打包后，必须重新签字。

### 产物（当前哈希，签字绑定）

| 产物 | 路径 | SHA256 |
|---|---|---|
| 鸿蒙 HAP | `../releases/1.4.3/字苗-1.4.3.hap` | `4a8004543ead3502905d85c2f788c3b0df91c4af3e7ec229a703acb1be88f8f1` |
| 鸿蒙 App Pack（AGC 提审） | `../releases/1.4.3/字苗-1.4.3.app` | `1c7689d2c871a6bd27055431caecccf10c245972c63504132906670b26676542` |
| Android APK | `../releases/1.4.3/android/字苗-1.4.3.android.apk` | `5da886349917192db5b0bdf7427595d9cfa740fa6714db8cb458f909f94557f9` |

- 鸿蒙：`1.4.3 / 1004003`，release 模式、release 证书、未申请网络权限；
- Android：`1.4.3 / 1004103`，正式 release keystore（CN=Zimiao，`ec715dd3…`）；
- 构建提交：`cc10cc1`；`BUILD.json` / `android/BUILD-android.json` 已记录。

### 签字

- 签字人：`songwupei`
- 时间：`2026-11-27T17:22:41+08:00`
- 接受原文：

  > 我接受 1.4.3 当前包：6,072 条 draft 简释、322 条内容高风险，
  > 允许带风险发布；后续 1.4.4 继续修。

- 范围：
  - 内容高风险 322 条（无来源/占位 40、简释称繁体/异体 282）
  - draft 简释 6,072 条
  - 中风险 454 条作为已知问题带入
  - 字形高风险 535 条按「字形 auto 可接受」政策纳入，不逐条签
- **签字不等于修复**：没有把 draft 改成 `reviewed`，也没有把逐条风险改成已修复。
- 风险登记仍为：857 高 / 454 中 / 0 条逐条 `acknowledged`；目标版本 `1.4.4`。
- 工作台质检面板顶部显示：
  `1.4.3 已签 · songwupei · 2026-11-27 · 内容高 322 / 字形高 535 / draft 6072`

### 记录位置

- 根目录 `README.md`：`## 1.4.3 发布签字（2026-11-27）`
- `tools/data/lexicon/README.md`：`### 1.4.3 版本签字`
- `../releases/1.4.3/RELEASE-SIGNOFF.md` / `.json`
- `../releases/1.4.3/RELEASE-CHECKLIST.md`
- DB 表：`release_signoff`（绑定上面三个 SHA256）

### 已验证 / 待办

- [x] 鸿蒙 release HAP 安装成功（模拟器 hr611），启动正常，关于页显示 1.4.3
- [x] HAP 内含 `all.json` 699KB、`poem-lines.json` 310KB；`debug=false`
- [x] `verify-data.mjs` 全部断言通过
- [x] `check-android-sync.mjs --release` 通过（371 文件一致）
- [x] Android APK 版本/签名/哈希核对通过
- [ ] AGC 提审 1.4.3（用 `.app`，更新说明 `../store/新版本特性-1.4.3.md`）
- [x] Android 1.4.3 APK 未进 F-Droid（仓库仍是 1.4.1）；字义加载漏接线，
      改出 Android 1.4.4，见下节
- [ ] 1.4.4：处理 857 高风险、454 中风险，继续审校 6,072 条 draft

**规则**：上面三个哈希是签字对象；只要重新打包/改数据，哈希变化，本签字作废，必须重新签。

---

## Android 1.4.4 · 字义同步（2026-11-28）—— 已被 1.4.5 取代，未发布

> 1.4.4 只出了包，没有签字/发布；1.4.5 在同一基础上加内置字体，直接发 1.4.5。

**背景**：鸿蒙 1.4.3 的 9,574 字字义（`lexicon/all.json`）虽然随
`android/build.sh` 同步进了 APK，但 `LexiconRepository` 仍写死读
`level1.json`，Android 1.4.3 实际只显示 3,500 个一级字的简释/组词；名句
（1,285 字 / 2,062 句）走另一条链路，已同步。F-Droid 源里最新仍是 1.4.1，
1.4.3 Android 包没有发布，因此不改 1.4.3，单独出 Android 1.4.4 补上。

- [x] `LexiconRepository` 改 `all.json` 优先、`level1.json` 兜底
      （与鸿蒙 `LexiconLoader` 同序；3,500 条老内容与 all.json 逐条一致）
- [x] 版本：Android `1.4.4 / 1004104`；`shared/version.json` 用按端
      versionName 覆盖；鸿蒙仍 `1.4.3 / 1004003`
- [x] `DICTIONARY-NOTICE.txt` 第六节改 9,574（3,500 已审 + 6,072 draft +
      167 占位），补 Unihan kDefinition 参考说明
- [x] feature-matrix 补「字义数据」行；store/listing 版本与 9,574 文案；
      Android README 对齐 1.4.4
- [x] 构建 debug + release；`LexiconParseTest` 2 项、`StrokeScorerTest` 9 项通过
- [x] release 验签（`ec715dd3…`）、归档 `releases/1.4.4/android/`、
      写 `BUILD-android.json` / `SHA256SUMS`
      （APK `33bc98ea4fc8906240cb234ede644687cf21ce73153b642279d4827a6f7b8739`，
      21,070,137 B，versionCode 1004104，非 debuggable）
- [ ] 真机 / KVM 模拟器 UI 验收：本机无 `/dev/kvm`，TCG 下
      `system_server` 在 `installd.createAppData` 阶段被 Watchdog 杀死，
      APK 装不进去；需换有 KVM 的机器或真机补验「亨」「鼙」「苗」/冷启动
- [ ] 1.4.4 版本级签字（`releases/1.4.4/RELEASE-SIGNOFF.*` 已建，待
      `songwupei` 确认新哈希；接受范围同 1.4.3 数据）
- [x] `publish-android.sh --dry-run` 通过（未动 Codeberg/F-Droid）
- [ ] F-Droid/Codeberg 发布（用户自己端源；先推 `40b143a`/`fe9425e` 到
      Codeberg `main`，再跑正式命令）

**注意**：鸿蒙 1.4.3 包内仍是旧版 DICTIONARY-NOTICE（一级 3500），1.4.3 已签、
不重打；等鸿蒙 1.4.4 出包时带上新说明。`all.json` 是生成物（`.gitignore`），
本次不重新生成，哈希以 `shared/data.sha256` 为准。

---

## Android 1.4.5 · 字义 + 内置字形（2026-11-29）—— 已发布，待签字确认

**目标**：在 1.4.4 的字义基础上，把 70,226 个可见字全部变成“有字形、可整字
描红”；字体只用于字头/列表/描红，UI 正文保持系统字体。

**字体**（详见 `android/fonts/README.md`）：
- 霞鹜文楷 v1.521：基础区 20,945 子集（12.6MB）+ 扩展 A 6,561 子集（3.9MB）；
- 遍黑体 V2.9.5795 P1：扩展 B 42,720 子集（13.8MB）；
- 三档覆盖断言 9,574 / 27,506 / 70,226 均为 0 缺字；OFL 1.1，可子集/嵌入。

- [x] `GlyphFonts` 按码位选字体；`GlyphText` 只替换单字字形
- [x] 列表字格、详情字头、无笔顺大字、描红底字、查字记录、简繁角标接入
- [x] 扩展 B 开放整字描红（`canTrace` 不再排除 ExtB）；设置页文案同步
- [x] 移除“扩展 B 会显示方框”的常驻警告；字体加载失败才回退系统字体
- [x] 关于页加「字体来源与许可」+ OFL 全文
- [x] 版本：Android `1.4.5 / 1004105`；`shared/version.json` 按端覆盖
- [x] 构建脚本：`android/fonts` → `assets/fonts`，SHA256 校验，fontTools 可用时跑覆盖断言
- [x] debug/release 构建、单测、验签、归档 `releases/1.4.5/android/`
      （APK `78d9781e…`，39,459,694 B，versionCode 1004105，非 debuggable）
- [ ] 真机/KVM 模拟器 UI 回归（本机无 `/dev/kvm`，TCG 下装不进 APK）
- [x] `publish-android.sh --dry-run` 通过
- [x] 源码推 Codeberg `main`，建 release `v1.4.5` 并上传 APK/SHA256SUMS
- [x] F-Droid 仓库更新并 push：CurrentVersionCode 1004105，
      `latest.json` 已显示 1.4.5；Pages APK 返回 200
- [ ] 1.4.5 版本级签字（发布已按 2026-11-29 指令执行，原文待确认）

**注意**：字体是 Android 端资产，不放进 rawfile，鸿蒙 HAP 不会变大；鸿蒙端
后续要用同一套字体，需要单独做 `FontCollection`/按字选择。

---

## 一之三、字库扩容到 20,945 字（2026-10-21，Plan A）—— 已完成 ✅

**口径**：CJK 基本区 U+4E00–U+9FA5 共 20,902 字 + 原字库 43 个部首补充/扩展 A
部件字。其中 9,574 字保留分笔笔顺几何（逐笔动画 + 练习打分），11,371 字为
「查字 + 整字描红」。

- [x] `tools/extract-dict.mjs`：MMAH 元数据优先，其余从 Unihan 16.0.0 补
      `kMandarin` / `kRSUnicode` / `kTotalStrokes` → `strokes/dict.json`（619KB）
- [x] `StrokeDataLoader` 改读 `dict.json`；新增 `hasStrokeData()` / `getStrokeCount()`
- [x] 无分笔数据的字：详情页显示「共 N 画」+ 说明 +「照着写」入口
- [x] 新增整字描红页 `features/trace/TracePage.ets`（不判笔顺、不打分，只留笔迹）
- [x] 关于页加 Unicode License 全文；`verify-data.mjs` 加 dict 对齐/覆盖断言
- [x] 手机 / 平板模拟器验证：龘（dá / 龍 / 48 画）详情 → 描红 → 清除；
      永 的笔顺动画不受影响
- [ ] 版本号 / 商店文案 / 提审材料随下个版本一起更新
- [ ] Plan B（可选，1～2 周技术验证）：从字体轮廓 + 笔顺码自动生成约 50 个
      生僻字的分笔几何，验证可行性与错字率后再决定是否铺开

---

## 一之四、字库分档 + 通用规范汉字表（2026-10-21）—— 已完成（手机/平板复核、已合入 main）

**口径**：数据仍然随包内置（不联网），设置页两个累加开关：

| 档位 | 开关 | 字数 | 能力 |
|---|---|---:|---|
| tier 0 | 全关（默认） | 9,574 | 查字、笔顺动画、练习打分全部可用 |
| tier 1 | 扩展字库 | 27,506 | 新增字可查、可整字描红，无分笔、不能练习 |
| tier 2 | 扩展 B 区（实验） | 70,226 | 只能查字；多数系统字体缺字形 |

- [x] `extract-dict.mjs` 产出 `dict-ext-a.json`（6,561）/ `dict-ext-b.json`（42,720）/
      `dict-manifest.json`；基础字表仍是 20,945 字（639KB）
- [x] `tghz` 字段：一级 3,500 / 二级 3,000 / 三级 1,605；一级/二级字序存
      `tools/data/`，三级由 `kTGHZ2013` 全集相减；出处见 `tools/data/README.md`
- [x] `StrokeDataLoader` 分档加载（`tier` 0/1/2、可见字表重建、`dictTierTick` 广播）
- [x] `DictSettings`（preferences 持久化，二号隐含一号）+ 设置页 `SettingsPage`
- [x] 列表页：三档字数、`dictTierTick` 热刷新、规范级别筛选（三向 faceted）
- [x] 详情页：字头下显示「一级字（常用）」等 / 「未收入通用规范汉字表」；
      扩展 B 区显示缺字提示，不显示描红/练习入口
- [x] 文档与许可：README / NOTES / HANDOFF / TODO / LICENSE / DICTIONARY-NOTICE /
      `tools/data/README.md`
- [x] 离线测试：`verify-data` / `test-scorer` / `test-layout` 全过
- [x] 手机模拟器：三档字数、扩展 A 描红、扩展 B 缺字提示、重启持久化、
      开关累加语义、永 的动画/练习回归、规范级别筛选（一级 = 3,500）
- [x] 平板模拟器（127.0.0.1:5557）复核设置页 / 列表 / 详情 / 分栏练习
- [x] 版本号 / 商店文案 / 提审材料更新：`store/listing.md`（一句话简介、
      详细介绍、更新说明）、`store/index.md`、`store/privacy.md` 第三方来源表、
      `docs/上架提审材料.md`
- [x] 商店截图：新增 `06-设置-字库范围.jpeg`；01–03 与三张大屏图重拍
      （旧图在 `store/screenshots/superseded/1.0.2-旧版-20261012/`），
      `store-check.sh zimiao` 通过
- [x] 提交：d37e94b（功能）+ 55296fa（提审材料），已合入 main
- [x] 推送 origin/main（e3514fc..531cb8b，2026-10-21）
- [x] 发布网页版隐私政策：pages 分支 1c6a1cc，线上已含 TGHZ 来源
- [x] 1.0.2 已被线上占用，改以 1.0.3 出包（见一之五）；
      `releases/1.0.2/` 的包留作历史，不再提交

---

## 一之五、1.0.3 出包（2026-10-21）

**口径**：1.0.2 已上线，versionCode 1000002 不能再用；字库分档与规范级别以
1.0.3（versionCode 1000003）提交，更新说明只写相对线上 1.0.2 的新增内容。

- [x] `AppScope/app.json5`：versionName 1.0.3 / versionCode 1000003
- [x] `store/listing.md`：版本号与更新说明改为 1.0.3
- [x] 发布包 + 归档 `releases/1.0.3/`（`字苗-1.0.3.{hap,app}`，
      App Pack sha256 `c30fa232…`，提交后重新归档以清掉 BUILD.json 的脏标记）
- [x] `store-check.sh zimiao` 通过（没有硬伤）
- [x] 包文件清理：`~/harmony/releases/` 下的重复件删除，旧 build 输出清掉，
      统一收在 `apps/zimiao/releases/1.0.3/`（上传备用包在 `upload/`）
- [x] 提交文档更新
- [ ] 推送 origin/main（等用户确认）
- [x] AGC 上传 1.0.3 —— **不再提交**：上传报「软件包解析失败」，未提交成功；
      1.0.3 的功能由 1.1.0 一并带上，更新说明合并到 `store/新版本特性-1.1.0.md`

---

## 一之六、1.1.0：一级字简释/组词 + 名句关联（2026-10-22）

**口径**：3,500 个一级字全部配原创简释与 3–4 个常用组词；1,283 个字关联
2,059 句诗词名句。数据随包内置，仍然完全离线、零权限。

- [x] 词典管线：`tools/lexicon-batch.mjs`（next/review/approve）+ `build-lexicon.mjs`
      + `tools/data/lexicon/level1.tsv`（35 批 × 100 字）
- [x] 全量严格校验：3,500 条、已审 3,500，参考释义无 8 字以上重合
- [x] `level1.json` 以 `draft=false` 生成（3,500 条，约 330KB）
- [x] 名句管线 `tools/poem-lines.mjs`：1,283 字 / 2,059 句（覆盖 36.7%）
- [x] 详情页「意思」「组词」「名句」卡；列表页、关于页与数据校验同步
- [x] 模拟器验证：茸、军、橘的简释/组词/名句显示正常
- [x] `AppScope/app.json5`：versionName 1.1.0 / versionCode 1001000
- [x] `store/listing.md`：一句话简介、详细介绍、1.1.0 更新说明
- [x] `docs/上架提审材料.md`：版本号与功能介绍
- [x] `DICTIONARY-NOTICE.txt`：补名句来源与引用说明
- [x] `tools/build-release.sh` 出包 + 归档 `releases/1.1.0/`（2026-10-30 重出）
      `字苗-1.1.0.hap`（34.2MB）/ `字苗-1.1.0.app`（15.2MB），
      App Pack sha256 `8614dfd15607…`，`gitDirty=false`，无 INTERNET 权限
- [x] 图标改透明底双色（奶油字芯 + 深褐描边）：解决深色模式米白底跳色；
      分层图标 `icon_foreground/icon_background` + 启动页 `startIcon.png`
- [x] 原 10-22 的 1.1.0 包移到 `releases/1.1.0/pre-icon-20261030/` 备查
- [x] `store-check.sh zimiao` 自查（2026-10-22 全项通过）
- [x] 提交 1.1.0 全部改动（词典、名句、UI、文案）——`c66d636`
- [x] `store/新版本特性-1.1.0.md`：合并 1.0.2 → 1.1.0 的更新说明
      （1.0.3 未上线，必须同时覆盖字库分档/规范级别与简释/组词/名句）
- [x] `releases/1.1.0/upload/SHA256SUMS`：`source-default-release.app` 校验和
- [x] 图标改造提交 `60dac24`（透明底双色 + 分层图标 + 启动页）
- [x] 推送 origin/main —— `9db68d8`（含 `60dac24` 图标提交，2026-10-30）
- [x] 图标回退（2026-10-30 晚）：桌面图标改回米白底原版，仅启动页
      `startIcon.png` 保持透明底双色；删除分层图标资源，`make-icon.mjs` 同步
- [x] 重出 1.1.0 发布包（`4cfff83`，`gitDirty=false`），App Pack
      sha256 `8ca572e0…`，AGC 上传材料与校验和已刷新；透明图标版包在
      `releases/1.1.0/pre-icon-revert-20261030/` 备查
- [x] 商店截图补拍（2026-10-30）：手机 `07-详情-字义组词名句.jpeg`（共 7 张）
      + 大屏 `23-平板横屏-字义组词.jpeg`（共 4 张），store-check 通过
- [x] `releases/1.1.0/upload/AGC-上传说明.md` + 官方模板文本
- [ ] AGC 上传 1.1.0 的 `.app` 提审（用合并版更新说明，见
      `store/新版本特性-1.1.0.md`）

---

## 一之八、1.1.1：GF 0012 部首修正 + 批量查字（2026-11-01）

**背景**：兔在康熙字典属儿部，但《通用规范汉字字典》归刀部。原数据的
`radical` 来自 MMAH / Unihan，都是康熙 214 部；不是单字 bug。

**本次口径**：基本区优先按 GF 0012-2009 归部；详情页显示「字形附形（主部首）」，
筛选取主部首；未可靠归部的字回退康熙部（`radicalSources=1`），不发布 OCR 猜测。
1.1.0 未上传，1.1.1 的 AGC 更新说明覆盖 1.0.2 → 1.1.1。

- [x] `versionName` 1.1.1 / `versionCode` 1001001
- [x] GF 0012 附录 A 全量 OCR + 数据管线 + 中间数据（`tools/data/radicals/`）
- [x] 金标：兔/免/军/彬/赣/上/甜/类/载等已固定；`verify-data` 全部断言通过
- [x] 批量查字：≥2 个汉字按码点拆字、去重、保序、上限 100
- [x] `store/listing.md`、`store/新版本特性-1.1.1.md`、`docs/上架提审材料.md`
- [x] 合并 `gf0012-radicals` 到 `main`
- [x] 1.1.1 重出包 + 归档 `releases/1.1.1/`（2026-11-03，GF 0012 75.2%）：
      HAP 34,971,382 字节 sha256 `9f73e94bad…`；APP 15,328,426 字节
      sha256 `a91bb75b…`；`BUILD.json` gitCommit `9fdef2a`、gitDirty=false；
      无 INTERNET 权限；旧包 `cb98f5a` 备份 `releases/1.1.1-old-20261101/`
- [x] 正文表字格切分：121 页 **20,375 格**，201 部连续；整页 OCR 漏的
      106/160/164/173 部用版面部标题位置补洞；大部字数分布（水 1061、艹 975、
      木 967、金 936、手 737、口 714、人 696、虫 554）与规范口径吻合
- [x] 全量 Chamfer 匹配 + 正文格↔附录同形格互认（10,984 对唯一配对）+
      附录「只裁字」重认（21,077 格）：`gf0012-main.tsv` 7,912 字
      （high 3,841 / medium 1,960 / low 2,111）
- [x] 并入 `gf0012.tsv`：正文表 + Qwen-VL 提案 **1,505 条** + 复核图批准
      **603 条**，共 **2,108 条**（vl-high 1,264 / vl-medium 844），发布口径
      基本区 **8,704/20,902（41.6%）**，默认 9,574 字覆盖 **7,196（75.2%）**；
      `meta.json` / `dict.json` / 扩展包已重生成，`verify-data` **全部断言通过**
      （Node 20 用 `npx tsx tools/verify-data.mjs`）
- [ ] 剩余默认 **2,378 字**仍回退康熙（含 43 个 GF 范围外）；15 条复核条目部首
      非法待人工（`gf0012-vl-review-skipped.tsv`）；2,070 条无模型命中已试次优格
      692 格（净提案 -1），结果存档 `qwen-vl-candidates-pass2.tsv`
- [x] 内网 Qwen-VL 辅助补覆盖：附录定位 + 小候选，48/48 目检、11/11 金标；
      接口、提示词、验收口径见 [TODO-QWEN-VL.md](TODO-QWEN-VL.md) 0.7
- [x] GF 0012 数据更新提交：`gf0012-vl-coverage` 8a99a22 → `main` 9fdef2a
      （已推送 Codeberg）
- [x] 1.1.1 重出包已在构建机完成（2026-11-03 16:54），产物同步回 cwgs；
      见上方 `releases/1.1.1/` 记录；旧包备份 `1.1.1-old-20261101/`
- [x] 1.1.1 不单独上传，并入 1.2.0（见一之九）
- [ ] 真机回归（当前无设备连接；批量查字/部首筛选只做了编译验证）
- [ ] GF 0012 完整覆盖：正文表匹配后仍缺的默认字回退康熙；`gf0012-main-report.md`
      列出低置信/多部冲突，人工复核后再决定是否接受

---

## 一之九、1.2.0：简繁对照（2026-11-09）

**背景**：常用规范字和繁体字形（国↔國、学↔學）此前互不相通；列表也没有
「字形」维度。数据源用 Unihan 16.0.0 的 `kTraditionalVariant` /
`kSimplifiedVariant`，只收规范字表一至三级里的简化字。

**口径**：2,595 对（2,510 个规范字 / 2,593 个繁体形 / 2,583 个繁体专用）。
候选 2,605 对，人工剔除 10 条 Unihan 噪声（复→覆、只→戠、采→埰、么→幺/麽、
苏→囌、向→曏、埯→垵、咤→吒、坂→阪），理由写在 `tools/build-variants.mjs`
的 `MANUAL_DROP`；候选与去留逐条在 `tools/data/variants-review.tsv`。
繁体专用 = 不在 TGHZ 且不是简化字键的目标字；乾/著/於/瞭/覆 等本身是规范字的
不标「繁体专用」，只作为繁体形出现。

- [x] `versionName` 1.2.0 / `versionCode` 1002000
- [x] `VariantLoader.ets` + `variants.json`（98KB，随包）
- [x] 列表「字形」筛选（默认可见：规范 7,589 / 繁体 1,985），可叠加部首/笔画/规范级别
- [x] 繁体专用字 9sp「繁」角标；单字搜索简繁互通、精确匹配排前
- [x] 详情页「繁体字 · 规范字」互链；宽屏 `replacePathByName`、窄屏 push
- [x] 设置页 / `DICTIONARY-NOTICE` 第七节 / `store/listing.md` /
      `store/新版本特性-1.2.0.md` / `docs/上架提审材料.md` 同步
- [x] `build-variants --check`、`verify-data` 全部断言通过
- [x] 编译 + 调试签名；手机模拟器（hm24，1320×2232）六项验收：
      搜国/國、详情互链、字形计数、繁角标、筛选叠加、设置页说明
- [x] 平板模拟器（zimiao_pad，2880×1920）宽屏互链复核：点「国」右栏就地替换，
      返回不会回到「國」，符合 `replacePathByName` 预期
- [x] 平板左栏筛选条：4 个 chip 超出宽度时横向滚动；加 `flexShrink(0)` 避免
      「字形」被压成 49px（2026-11-09 模拟器发现并修复）
- [x] 发布签名出包 / 归档 `releases/1.2.0/`（2026-11-09）：
      `字苗-1.2.0.hap` 35,097,139 字节 sha256 `5d05b27d0c201669b6c5011b3b5339f21e11ffa890db96e624fcc72eb32a1ab3`；
      `字苗-1.2.0.app` 15,361,100 字节 sha256 `5ee240611adcbe710b3b0c0955b9dd4b3ee934985f3d1e152e91dba25fff9c6c`；
      `BUILD.json` gitCommit `b1b91b7`、**gitDirty=true**（改动未提交）；
      `upload/` 已备好 ASCII 名 `1.2.0.app`、`AGC-上传说明.md`、
      `新版本特性-1.2.0-官方模板.txt`、`SHA256SUMS`
- [x] 发布包上机复验（2026-11-09，hm24 安装 `releases/1.2.0/字苗-1.2.0.hap`）：
      系统显示版本 1.2.0 / versionCode 1002000；六项验收全过
      （搜国/國、详情互链、字形筛选计数 7589/1985、繁角标、筛选叠加、设置页说明）；
      四条部首修正详情复核：瑩「玉（王）」、閡「門（门）」、函「凵」、罔「冂」；
      繁体 + 部首囗 筛得 6 字（圇、國、圍、園、圓、圖）
- [ ] AGC 提审：新建版本 1.2.0 → 上传 `releases/1.2.0/upload/1.2.0.app`
- [x] GF0012 四条误判已修（按附录原页人工核对，2026-11-09）：函→凵/凵
      （PDF 145 = 页脚 142）、瑩→王/玉（PDF 206 = 页脚 203）、
      罔→冂/冂（PDF 142 = 页脚 139；正文 p6 冂部亦收）、
      閡 GF0012 未收 → 沿用康熙部 门/門；人工覆盖写入 `gf0012-manual.tsv`，
      重跑 `extract-meta` / `extract-dict` 并双端复验（繁体+囗 由 8 字变 6 字）
- [ ] 发现（既有导航，非 1.2.0 引入）：平板 Split 下打开任意详情后按返回会
      直接退出应用，右栏空态没有接住；简繁互链用 replace 后返回同样退出。
      建议单独修 `Index.ets` 的空栈/返回处理

---

## 一之十、1.2.1：移除重复的隐私弹窗（2026-11-10）

**审核意见**：应用已接入华为标准化隐私声明托管服务，首次打开却同时出现平台
弹窗与应用自建的隐私声明弹窗。

- [x] `pages/Index.ets` 去掉自建门槛分流，启动后直接进入主界面
- [x] 删除 `features/privacy/components/PrivacyGate.ets`
- [x] 删除 `common/utils/PrivacyConsent.ets`（应用不再读取或保存同意状态）
- [x] 保留「关于 → 隐私政策」全文入口与随包政策文本
- [x] 隐私政策升至 `2026-11-10`，应用内与网页版同步说明同意状态由平台托管
- [x] `versionName` 1.2.1 / `versionCode` 1002001
- [x] release 编译、发布证书/Profile 签名、验签与归档
      `releases/1.2.1/`（2026-11-10）
- [x] 包内自查：versionCode 1002001、targetSDK API 26、release 模式、零权限；
      政策文本 2026-11-10；旧门槛按钮文案已从编译产物中消失
- [x] `upload/` 已备好 `1.2.1.app`、`AGC-上传说明.md`、`SHA256SUMS`
- [ ] AGC 更新标准化隐私声明正文后，以 1.2.1 重新提审

---

## 一之十一、1.3.0：查字记录 + 导出 / 备份 + 主题（2026-11-15）—— 代码完成，待设备回归

**口径**（2026-11-15 与用户确认）：

- 只记**打开过的字**（详情页数据加载成功后），不记搜索词；同字只留一条，
  再看 `count + 1`、提到最前；上限 500 条。
- 导出做三样：CSV 报表、TXT 报表、STD-001 JSON 备份（含导入）。
- 备份只装查字记录，不装主题/字库开关；导入合并**同字取最近时间、较大次数**，
  同一份重导幂等。
- 入口在列表底栏「记录」；设置页加「记录查字历史」开关，默认开，
  关掉只停止新增、不删已有。
- 主题三档：跟随系统 / 浅色 / 深色，默认跟随系统；选固定模式后不再随系统变。

- [x] `LookupHistory` 纯逻辑（合并/上限/分组/CSV/TXT/STD-001 编解码）
- [x] `tools/test-history.mjs`：记录、导入幂等、CSV/TXT、R8 四档、R10 两级、
      12 份样例逐档断言；`node tools/test-history.mjs` 全过
- [x] `HistoryStore`：`filesDir/lookup-history.json`、临时文件 + rename、
      坏档改名留档、突发写合并
- [x] 详情页记录钩子（`CharDetailPage`，字不存在/加载失败不记）
- [x] 记录页：按今天/昨天/日期分组、点回详情、左滑删除、清空二次确认、
      导入/导出面板；列表底栏「记录」入口（并改成常显，空结果也能进）
- [x] 设置页：「记录查字历史」开关 + 「查看查字记录」入口
- [x] CSV / TXT 导出（`DocumentViewPicker` 另存为，零权限；CSV 带 UTF-8 BOM）
- [x] STD-001 备份导出/导入：`payloadKind=zimiao.history`、`payloadVersion=1`、
      R8 四档文案、R10 未知字段（payload 级 + 记录级）、整份校验不半量导入
- [x] `docs/standards/samples/` 12 份样例；`docs/standards/implementation.md`
      状态改「符合」（设备侧已实测）
- [x] 主题：`ThemeSettings`（preferences）、设置页三段控件、
      `UIAbilityContext.setColorMode`（API 18+）、状态栏图标色、
      `PrivacyPage` 补 `colorModeTick`
- [x] 配速：`PlaybackSettings`（preferences）、详情页 0.5/1/1.5/2 四段、
      `StrokeCanvas` 播放中 `@Watch` 重启动当前笔、练习页示范同步、
      `AnimTiming` 纯函数 + `tools/test-anim.mjs`
- [x] 简繁互查提示：单字搜索框下「简 国 ⇄ 繁 國」，点对字形进详情；
      只对单字、非拼音、确有对字形时显示
- [x] 隐私政策升至 `2026-11-15`（应用内 + 网页版同源），商店文案/提审材料同步
- [x] `versionName` 1.3.0 / `versionCode` 1003000
- [x] `./tools/build-and-sign.sh` 编译 + 签名通过
- [x] 设备侧回归（2026-11-15，平板模拟器 `zimiao_pad`；DSH 沙箱 `bwrap --dev`
      遮住 `/dev/kvm`，用完整权限启动，见 `NOTES.md` 三之六）：查字记录/重启持久化、
      导出 CSV·TXT·JSON、12 份样例逐份导入、R8 文案、R10 往返、记录开关/删除/清空、
      主题深/浅/跟随、宽屏分栏全过
- [x] 手机模拟器 `lian_test`（2026-11-15）：简繁提示正反向、点 chip 进详情；
      配速 0.5×/2×、2× 重启保持、2× 播完 8 笔；练习页「一」一笔通过
- [x] 1.3.0 大屏截图 4 张（平板模拟器，1920×1280；旧图在
      `store/screenshots/superseded/1.3.0-旧大屏/`）
- [x] 1.3.0 手机截图 6 张（`lian_test`，1080×1920：列表/详情配速/练习/记录/
      设置/字义；旧图在 `store/screenshots/superseded/1.3.0-旧手机/`）
- [ ] 网页隐私政策重发：`~/harmony/bin/build-pages.sh zimiao`，确认线上版本
      `2026-11-15`；`store-check.sh zimiao`
- [x] 出包 `~/harmony/bin/release.sh zimiao market --force`，归档 `releases/1.3.0/`
      （2026-11-15，git `9c5a4bf`；`.hap` sha256 `a515c8d0…`、`.app` sha256
      `fef46e58…`；`store-check` 无硬伤）
- [ ] AGC 提审（更新说明用 `store/新版本特性-1.3.0.md`；设备回归与截图已补）

---

## 一之十二、1.4.1 双端出包（2026-11-17）

**口径**：1.4.0 未上传（线上仍 1.0.2）。1.4.1 是列表改版 + 详情页收口，鸿蒙与
安卓首次同号：鸿蒙 versionCode **1004001**、安卓 **1004101**（applicationId 不同，
可并存）。数据未变（`dataVersion` 2026-11-16）。归档：鸿蒙在 `releases/1.4.1/`
根目录，安卓在 `releases/1.4.1/android/`。

- [x] 版本：`AppScope/app.json5` 1.4.1/1004001；安卓 build.gradle.kts 1.4.1/1004101；
      `shared/version.json` 两端同号并指向 1.4.1 产物（commit `07ff047`）
- [x] 鸿蒙市场包（发布证书/Profile，`bin/release.sh zimiao market --force`，
      git `9b03460`、dirty=false；2026-11-22 修搜索刷新 + LazyForEach 后重出）：
      `字苗-1.4.1.hap` 37,801,961 B sha256 `3ba496cd…`；
      `字苗-1.4.1.app` 15,727,248 B sha256 `c842795e…`；无 INTERNET 权限
- [x] 安卓 release（`android/build.sh release`，git `fd4f8bb`）：
      `字苗-1.4.1.android.apk` 20,804,548 B sha256 `e1748442…`；
      debug keystore 签名；仅 AndroidX 的 `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`
- [x] 商店文案：`store/listing.md` 版本 1.4.1 + 1.4.1 更新段；
      `store/新版本特性-1.4.1.md`（一句话/增量/累计/简洁四版）
- [x] 离线校验：`check-android-sync --release`（两端版本+数据 370 文件一致）、
      `verify-data` / `test-scorer` / `test-layout` / `test-variant` /
      `test-anim` / `test-history` 全过；`store-check` 无硬伤
- [x] 构建脚本适配只读 `$HOME`：`android/build.sh` 支持
      `ZIMIAO_GRADLE_USER_HOME` / `ZIMIAO_ANDROID_USER_HOME`（沙箱里缓存整份拷到
      `apps/zimiao/.gradle-home`、`.android-home`）
- [x] 修复分段列表搜索/筛选不刷新（2026-11-22）：段 `ForEach` 键从笔画数改成
      `笔画:列数:字数:内容哈希`；拼音、部首/级别/字形筛选、同画换字、批量换词、
      折叠/旋转列数一并修好；简繁提示芯片键补 `label`。根因见 `NOTES.md` 三之九
- [x] 分段列表改回 LazyForEach（2026-11-22，方案 B）：`SectionSource` + 外层
      LazyForEach，List/ListItemGroup 都配 `childrenMainSize`；换段回顶、笔画定位
      改瞬时跳转——两个坑都会 `THREAD_BLOCK_6S`，细节见 `NOTES.md` 三之十
- [ ] AGC 提审：线上 1.0.2 → 1.4.1，更新说明用**累计版**
      （`store/新版本特性-1.4.1.md`），上传 `releases/1.4.1/字苗-1.4.1.app`
- [ ] 设备回归：鸿蒙真机装 1.4.1，复验分段列表滚动定位、详情页顶部练习/描红入口；
      搜索侧一起过：搜「材」只剩 1 字、「材」→「李」、全选「木材」→「树林」、
      拼音 `cai`、四类筛选立即刷新、折叠/旋转列数重排
      （2026-11-17 已装 debug 版 1004001；2026-11-22 已出修复包，待重装复验）
      **2026-11-22 模拟器已验**（`hr611` 1320×2232，装 release 包）：搜「材」→
      「七画 · 1 字」、「材」→「李」、批量「木材」→「树林」、拼音逐键 `cai`、
      部首「木」→「找到 370 字」均立即刷新；LazyForEach 版另验：全表滚动、跳
      十画/三十三画、停在三十三画搜「材」、空结果后清空，无卡死；真机仍待复验
- [ ] 安卓手感：vsync 动画与整理后的详情页在真机确认（模拟器已过）

---

## 一之十三、1.4.2：补遗空白与「可见字表」收口（2026-11-26）

**来源**：AGC 审核反馈「首页-补遗：部分汉字显示为空白」（HarmonyOS 6.0 /
nova 14 Pro / API 24）。1.4.1 已发布，问题不阻塞上架，放 1.4.2 修；这里先记口径。

**根因**：`CharListPage.reloadVisible()` 把 `traditional-library.json` 的 49 个
supplement 追加进了可见字表。这 49 个 = 46 个 Unicode 兼容汉字
（U+F907…U+2FA12）+ 3 个 Ext C（𪷿/𪾽/𫕻）；数据里 pinyin 全空、strokeCount 全 0。
NFKC 后 14 个已在默认档可见表、8 个在基础表但当前档不可见、27 个不在 70,226；
设备字体对 astral 兼容区/Ext C 缺字形 → 空白。安卓只在 tier ≥ 2 追加，鸿蒙每档
都追加，两端列表数也不一致（9,623/70,275 vs 9,574/70,226）。

**口径（三层，先定这个）**：
- **收录**：dict 70,226 + traditional 角色层 34,994（含 49 个 role-only）；
- **可见**：dict 当前档 visibleChars = 9,574 / 27,506 / 70,226 —— **列表唯一来源**；
- **可练**：9,574（hasStrokes=1）。

**1.4.2（P0，已实现，待出包）**：
- [x] 列表不再追加 supplement（鸿蒙 + 安卓）；「补遗」段消失，底栏回到 9,574
- [x] 搜索/粘贴/详情/历史对兼容汉字做 NFKC 归一（输入 `龜` 查 `龜`）；
      `GlyphFold.ets` / `SearchText.kt` + `tools/test-glyph-fold.mjs`
- [x] `verify-data` 断言：可见表不含兼容汉字、supplement 只做角色层、
      三档字数 9,574/27,506/70,226
- [x] tier 2 缺字形兜底（鸿蒙）：`GlyphCoverage` 用 `graphics.text` 的 glyph id
      判缺字（实测宽度恒为 90，不能靠 measureText），`CharGlyph` 画「□ + 码位」；
      列表/详情/记录共用；安卓默认字体画方框，保持系统行为
- [x] 文档/README/feature-matrix 的 70,275 → 70,226；安卓代码同步（NFKC + 去追加）
- [x] tier 2 性能：排序改数字数组 + 平行缓存（3.7s → 0.8s）；简繁角色/部首/级别
      预缓存，筛选面板计数改为打开面板时才算；段内行改 LazyForEach
      （tier 2 滚动/切档 RSS 1.5GB → ~350MB，切档不再 THREAD_BLOCK）
- [x] 鸿蒙模拟器 + 真机回归：默认档 9,574、无补遗段、tier 2 70,226、
      搜索/筛选/详情/记录回归
      **2026-11-26 真机**（ALN-AL10，debug 1.4.2/1004002，发布版已卸载重装）：
      搜「材」→ 七画 1 字、「材」→「李」、批量「木材」→「树林」、拼音 `cai`、
      部首「木」→ 370 字、`龜`→龜；tier 2 → 70,226，本机字体全部有字形
      （未出占位），RSS 291MB；关 tier 2/1 回 9,574，无卡死
- [ ] 安卓真机/模拟器 UI 回归：1.4.2 APK 已出，只做了编译与归档
- [x] 版本：鸿蒙 1.4.2/1004002、安卓 1.4.2/1004102、`shared/version.json`；
      商店 `新版本特性-1.4.2.md` + listing 1.4.2 更新段
- [x] 鸿蒙市场包（发布证书/Profile，git `6859f13`、dirty=false）：
      `字苗-1.4.2.hap` 37,815,853 B sha256 `0add1b75…`；
      `字苗-1.4.2.app` 15,734,978 B sha256 `26de732c…`；无 INTERNET 权限
- [x] 安卓 release（git `6859f13`）：
      `字苗-1.4.2.android.apk` 20,804,552 B sha256 `9cfc8564…`；
      正式 release keystore `ec715dd3…`；归档 `releases/1.4.2/android/`
- [ ] AGC 提审 1.4.2（更新说明用 `store/新版本特性-1.4.2.md` 增量版；
      线上 1.4.1 → 1.4.2）
- [ ] 真机回归（见上一条）

**1.4.4（P1，数据收口；1.4.3 未完成项顺延）**：
- [ ] `build-variant-data.py`：兼容汉字 NFKC 折叠/跳过；supplement 加
      `display:false` 或移出；只有带 pinyin/笔画/部首的才允许展示
- [ ] Ext B/C/D/E 缺字形策略：tier 2「只查字」口径下，列表未命中字形时用占位 /
      「系统字体缺字形」提示（`graphics.text` glyph run 检测或数据 glyphRisk）
- [x] `dataVersion`、`shared/data.sha256`、34,994 / 29,824 口径同步（1.4.3 已做）

**不做**：为 49 个兼容字打包子集字体——它们应 NFKC 归一，不是独立的字。

---

## 一之十四、全字字义（方案待定，2026-11-26，暂停）

**需求**：详情页现在只有一级 3,500 字有「意思」卡，希望所有可见字都有字义。
本轮只做数据核查与方案，未改代码。

**数据核查**（`Unihan_Readings.txt` 的 kDefinition + 现有 `lexicon/level1.json`）：

| 范围 | 字数 | 有 Unihan 定义 | 无定义 |
|---|---:|---:|---:|
| 默认档（可练/可见） | 9,574 | 9,406（98.2%） | 168 |
| tier 1（扩展 A/基础） | 27,506 | 20,600（74.9%） | 6,906 |
| tier 2（全部可查） | 70,226 | 21,618（30.8%） | 48,608 |

- 默认档去掉已审 3,500 后还剩 6,074：5,907 有 Unihan 定义，167 无；
  167 里只有 6 个能借异体/统一字关系，151 个真没有可靠来源；
- 这 6,074 条的 Unihan 英文定义里：25 条 variant-like、132 条 surname、
  50 条 used-in，其余是正常义项，适合做改写底稿；
- 现有 MOE 繁体释义 2,523 条（CC BY-ND，只能原样展示 + 署名）；
- 组词目前只覆盖一级 3,500 字，和「字义」是两件事。

**方案**：
- **A（推荐）9,574 全量简释**：3,500 保留；5,907 用 Unihan 作语义锚，LLM 改写
  10–30 字、按现有 100 字/批审校（约 60 批，2–4 周）；167 无源字标「暂无简释」
  或按统一字说明。组词仍只一级字。数据约 0.8–1.0MB，可一次加载。
- **B：9,574 + 27,506**：再加 17,932 字、约 180 批、6,900 无源；周期数月；
  建议只给简释、自动 + 抽检，并标「简明释义（自动整理）」。
- **C：70,226 全部**：48,608 字没有 Unihan 定义，只能「暂无」或编造，违背质量
  底线，不建议；扩展 B 继续按「只能查字」口径。
- **D：先自动后审**：批量生成 9,574/27,506 草稿，标「自动整理」先上线再分批审；
  快，但质量风险要产品侧拍板。

**A 落地时的管线/App 改动**：
- [ ] 数据：`tools/data/lexicon/all.tsv`（char/pinyin/gloss/words/reviewed/source），
      `level1.tsv` 保留；`lexicon-batch.mjs` 支持全量目标与 Unihan 参考；
- [ ] 构建：`build-lexicon.mjs` 产 `lexicon/all.json`；`LexiconLoader` 改读全量；
      `words` 允许为空；详情「意思」卡条件改为 gloss 非空；
- [ ] 校验：`verify-data` 断言 9,574 每条有 gloss 或 `NO_GLOSS` 标记；
      来源/许可字段；关于页/DICTIONARY-NOTICE 补「简释参考 Unihan kDefinition 改写」；
- [x] 版本：1.4.3；数据 version/data SHA 同步；商店文案改「9,574 字有简释」。

**2026-11-26 续做（方案 A 默认口径）**：
- [x] 范围先按 A：9,574；新字只给简释；167 个无源字标「暂无简释」；MOE 暂不做
- [x] 工作单脚本 `tools/lexicon-plan.mjs`：`beyond-level1.tsv` 6,074 行，
      Unihan 有 5,907 / 无 167；`--check` 校验 9,574 口径
- [x] 首批 29 条 + 第 1–16 批（第 6–10 批各 400、第 11–15 批各 600 并行）
      **6,074 条全部填完**（含 167 个无 Unihan 定义的「生僻字，暂时没有简释」）
- [x] 构建/加载链路：`tools/build-lexicon-all.mjs` 产 `lexicon/all.json`（生成物，
      .gitignore）；`LexiconLoader` 优先 all.json、回退 level1.json；预览 debug HAP
      已构建（38.5MB，含 129 条草稿）
- [x] 模拟器预览验证（2026-11-26，debug 包）：搜「亨」→ 字义卡显示
      「顺利、通达，事情办得很顺当。」，说明 all.json 已能被详情页读到；
      截图 `entry/build/verify-screens/u6.jpeg`
- [ ] 真机预览验证：手机安装时 Wi-Fi 掉线，待重连后装 debug 包复验
- [x] 最终 545 条收尾：378 条定义 + 167 条无源占位
- [x] `all.json` 预览生成：9,574 条、无空简释、`draft=true`；
      3,500 条 `reviewed=1`（一级字），6,074 条 `reviewed=0`（本轮草稿）
- [x] 构建校验：debug HAP 构建成功；`verify-data` / `test-*` / `test-glyph-fold` 通过
- [x] 审核界面：`tools/lexicon-review.mjs` + `lexicon-review.html`
      （确认/改正/存疑，直接写回 TSV，自动备份；2026-11-26 本地验证通过）
- [x] 接入本机 ChineseToken 参考词典（只读）：`chinese-xinhua` 覆盖 4,025/6,074，
      其中 111/167 无源字可查；`dict_mini` 覆盖 743；审核页并排显示，不复制/不进包
- [x] 用 10-dicts 参考给 127 个无源字起原创草稿：`source=ref`、`reviewed=0`；
      保留用户已审的「仌」自定义简释；剩 39 个无源占位
- [x] 接入 10-dicts 多源库（SQLite 只读）：5,990/6,074 有参考，纯中文源 5,902；
      167 个无源字中 128 个能查；按拼音选义项，多源参考 + 1–3 条建议
- [x] 参考建议提取：从参考释义抽 1–3 条短建议，一键填入草稿；不自动确认，
      直接保存参考原句/建议会被服务端拒绝（标点归一化比对）
- [x] P0 四栏工作台（2026-11-27）：SQLite `tools/data/lexicon/lexicon.db`
      （9,574 条；意思 3,502 reviewed、组词 3,500、名句 1,283 字/2,059 句必学；
      字形 auto 9,574），`tools/build-lexicon-db.mjs` 迁移，
      `tools/lexicon-workbench.mjs` + 暖纸四栏 UI，已本地验证 1440/390
- [x] N/A/待考口径：N/A 不计完成、进长期复核；待考独立状态、留缺口队列；
      字形 auto 可接受、单独质量；高风险按版本、可带风险发布但需签字
- [x] P1 第一块：组词候选取 10-dicts + jieba 词频，词 tab 一键加入；
      暖纸/深色主题切换（localStorage 记住）；候选过滤专名/地名后缀，
      表外按候选词频给 2–4 或 0–2 目标
- [x] P1 第二块：公版名句候选（chinese-poetry 78,768 首；6,097/9,574 字、
      62,528 条；唐诗三百首/名家/搜索知名度排序；课本句标必学）
- [x] P1 第三块：质检风险面板 + 1,311 条风险种子
      （高 857 / 中 454；内容 552 / 字形 759），逐条签字，不自动关闭
- [x] P1 第四块：`export-lexicon.mjs` 从 DB 导 `all.json` / `poem-lines.json`
      （当前 9,574 / 3,502 reviewed / 1,283 字名句；默认写缓存，`--write-raw` 覆盖）
- [x] P1 第五块：`--write-raw` 写入 rawfile，`verify-data` 全部断言通过，
      unsigned/signed HAP 均构建成功（38MB，HAP 内 all.json 699KB /
      poem-lines 310KB）；名句扩到 1,285 字/2,062 句（含鼙/鼗用户新增）
- [x] 模拟器回归（2026-11-27）：hr611 启动、安装 signed HAP、启动成功；
      搜「鼙」→ 字义显示「古代骑兵随身带的小鼓。」、组词「鼓鼙/惊鼙」、
      名句「须臾动地鼙鼓。」「旧业已随征战尽，更堪江上鼓鼙声。」，
      截图 `tools/.cache/lexicon/emulator-meaning.jpeg`
- [x] 1.4.3 版本级签字：songwupei，2026-11-27；接受 6,072 draft、
      322 条内容高风险；字形 535 按 auto 政策纳入；绑定 HAP/app/APK 哈希；
      详见顶部「发布签字 · 1.4.3」与 README / `release_signoff`
- [ ] 1.4.4：处理风险登记中的内容/字形问题，继续审校 draft 简释；
      真机安装回归（模拟器已过）—— 详见顶部发布签字段
- [ ] 人工审校 6,074 条（按批过 `reviewed=1`）；167 条确认是否保留占位
- [ ] 审校完成后生成正式 `all.json`（draft=false）、版本/商店文案/详情页回归
- [ ] 全量审完后生成正式 `all.json`（draft=false）、`verify-data` / 版本 / 商店文案

**Android 同步（2026-11-28）**：
- [x] `LexiconRepository` 改 `all.json` 优先、`level1.json` 兜底；Android 1.4.4
      与鸿蒙 1.4.3 用同一份数据（9,574 条，3,502 reviewed / 6,072 draft）
- [ ] Android 1.4.4 模拟器回归、release/归档、签字、F-Droid 发布

**待你拍板**：
- [ ] 范围：9,574（推荐）/ 27,506 / 70,226
- [ ] 质量与节奏：全审 2–4 周 / 自动先上 / 自动 + 抽检
- [ ] 新字是否也配 3–4 个组词（推荐先只给简释）
- [ ] 161 个无源字：标「暂无简释」还是隐藏「意思」卡
- [ ] 是否用 MOE 2,523 条做繁体「辞典释义」独立卡（CC BY-ND 原样 + 署名）

---

## Android 分支（2026-11-16）—— 可装测试包

**口径**：鸿蒙 1.4.0 平移成 Android 版（Kotlin + Jetpack Compose），
applicationId `com.songwupei.zimiao.android`，产物 `字苗-<版本>.android.apk`，
数据与鸿蒙工程同源（构建时同步 rawfile），可与鸿蒙版并存。

- [x] 工程 `android/`：Gradle 8.11 / AGP 8.7 / Compose BOM 2024.12，复用咿呀毅芽工具链
- [x] 字库三档 + 49 个 role-only 兼容字（不进可见列表，可见 70,226）；分片 LRU
- [x] 列表：搜索/拼音/批量、三模式、四类 faceted 筛选、繁/正/异/台角标、滚动收起标题
- [x] 详情逐笔动画（0.5×–2×）、字形卡、字义/组词/名句
- [x] 练习 v2 评分（逐行移植 `StrokeScorer`）、整字/逐笔提交、回退、示范
- [x] 整字描红、查字记录与 CSV/TXT/STD-001 JSON 导入导出、设置、关于/隐私浮窗
- [x] Android 12 模拟器回归：三档字数、`三` 动画、练习一笔通过、描红、记录、深色、台湾角标
- [x] `StrokeScorerTest` 9 项断言通过
- [x] 单仓双端：`android/` 并入本仓库；`shared/version.json`、`shared/feature-matrix.md`、`shared/data.sha256`；`tools/check-android-sync.mjs` 构建前校验
- [x] 列表改版：去掉浏览/笔画/部首三模式，改 1–48 画分段长列表（吸顶段头、段内部首聚集、部首只做筛选面板）
- [x] 动画：vsync 帧时钟（withFrameNanos + 兜底）+ 复用路径缓冲
- [x] 平板/横屏列表分栏（左 300dp 字表 + 右详情/空态，1080dp 模拟器实测）
- [x] 自适应图标（`mipmap-anydpi-v26`）
- [x] 导出 CSV/JSON 落盘、清空后导入恢复（模拟器实测）
- [ ] 练习页平板双栏
- [x] 鸿蒙备份样例导入（example-self R10 保留、重复导入幂等、foreign-lian 拒绝）；反向待鸿蒙设备
- [ ] release keystore

当前测试包：`android/dist/字苗-1.4.0.android.apk`（debug 签名，可卓易通安装）。

---

## 一之六、1.4.0：简繁分层与地区设置（2026-11-16 设计稿）

**状态**：1.4.0 已出包（2026-11-16，git `39b91e0`；`.hap` sha256 `808b694d…`、
`.app` sha256 `fc4e34a9…`；`store-check` 无硬伤）。手机已装三模式/角标修复版；
待 1.4.0 截图与 Android 分支。数据仍是 05-data 评审版。
**已定**：地区只控字形标注；选项 `自动 / 大陆 / 台湾`；默认跟随系统 + 手动覆盖；
香港/澳门 1.4.0 不做（无香港字形表，`Region` 枚举预留）；
34,994 繁体字库 + 29,824 台湾异体移入 1.4.0（角色叠加，不新增笔顺）。
规格：`docs/data/APP-INTEGRATION.md`；设计/数据合同：`docs/data/1.4.0-简繁分层.md`。

- [ ] 数据评审收口：17 个繁体待复核、46 组异体缺口、424 个别名、
      282 个释义缺口；核心 3,103/3,120 的 17 个缺口记录在案
- [x] 从 `hanzi.db` 导出 `variants-region.json`（cnTrad/cnVariants/cnAliases/
      twStandard/twShared/conflict/status），带 generated/source/hash
- [x] `VariantIndex`（`searchMap` 用 multimap：鍾 → 钟/锺）+ `RegionSettings`
      （自动/大陆/台湾，默认跟随系统地区，可手动覆盖；香港/澳门预留）
- [x] `traditional-library.json`（34,994 角色/字符集/映射；29,824 台湾异体；
      3,297 tw-unmapped；99 tw_only），叠在 70,226 字库上；原型 1.38MB
- [x] 50 个 70,226 外字符：`〓` 排除；兼容字 NFKC；Ext C/D/E 用
      `traditional` 的拼音/笔画/部首补 supplement
- [x] 列表「繁/正/异/常」角标与字形筛选（繁体/异体/台湾异体）；
- [x] 浏览 / 笔画 / 部首三模式；滚动收起导航栏「字苗」；
      搜索框提示；详情页「字形」卡；无分笔字走现有「共 N 画」状态
- [x] `tools/test-variant.mjs`（10 用例 × 2 地区 + 坏文件回退）通过
- [ ] 设备实测/截图（手机回来后，或模拟器修好）
- [x] 1.4.0 出包：`releases/1.4.0/字苗-1.4.0.hap`（37,802,783 B，
      sha256 `808b694d…`）、`字苗-1.4.0.app`（15,720,751 B，sha256 `fc4e34a9…`）

**1.4.0 不做**：繁体释义（1.4.x，CC BY-ND + MOE 署名）、edukai 字体
（CC BY-ND、不能子集化、覆盖 37.4%）。34,994 / 29,824 已并入 1.4.0 角色层。

## 一、1.0.2：工具链升级 + 折叠屏/平板适配（2026-10-12 起）

**目标**：让折叠屏展开态与平板都得到「为它设计过」的布局，并且能装在平板上。
**决策**（2026-10-12）：`compatibleSdkVersion` 抬到 `6.0.0(20)`（放弃 HarmonyOS 5.1.x
及更早的设备）、`targetSdkVersion` 到 `26.0.0`、宽屏用 Navigation Split + 详情/练习
双栏；**不做**悬停态专属布局与手写笔。

### A 段：工具链升级 —— 已完成 ✅

- [x] 工具链切到 `command-line-tools-26.0.0`（API 26 / hvigor 6.26.8），切换点收在
      本工程两个构建脚本里，**没动工作区共享的 `env.sh`**
- [x] `build-profile.json5`：`compatibleSdkVersion: "6.0.0(20)"` +
      `targetSdkVersion: "26.0.0"`，`compileSdkVersion` 故意不写（写了报 00303313）
- [x] 编译 / 签名 / 装机 / 冒烟全过（折叠屏 Mate X5 内屏、HarmonyOS 7.0.0 模拟器）：
      首启门槛 → 列表 → 详情 → 练习 → 关于
- [x] 踩到的坑与版本串格式分叉记进 `NOTES.md` 一之二
- [ ] **深色模式回归**（A 段没测：系统没有 shell 开关，要过设置界面点；B 段的
      截图轮次会覆盖，届时一并确认）
- [ ] 打 git 检查点（A 段结束时工作树 = 纯升级）

### B 段：折叠屏 / 平板适配 —— 代码与验证已完成 ✅（2026-10-12）

- [x] `module.json5` 加 `deviceTypes: ["phone","tablet"]` + `supportWindowMode`
- [x] `LayoutMath.ets`（纯函数）+ `Breakpoints.ets`（**window API，不是 mediaquery**，
      原因见 NOTES.md 一之三）+ `tools/test-layout.mjs`（40+ 断言 / 12 种真机形态）
- [x] 列表列数/字号按**自己盒子的实测宽度**自适应（手机 6 列 × 56vp 不变）
- [x] 田字格边长改 `min(宽预算, 高预算, 上限)`；练习页边长**算出来再钉死**，
      不再从 `ctx` 反读（折叠/旋转后不再错位）
- [x] 练习页笔迹改存字形坐标（`GlyphTransform.fromGlyph` 逆变换），尺寸变化不丢笔迹
- [x] Navigation Split（`.mode()` 跟**我们的断点**，不用 `Auto`）+ `splitPlaceholder`
      （API 20 官方空态）；`navBarWidth + minContentWidth ≤ 600` 由测试守着
- [x] 详情/练习双栏（判据 `盒子宽≥840 且 高≥500`，与窗口级断点分开）
- [x] 关于/隐私/门槛卡片加行宽上限
- [x] **整字写完再提交**（用户 2026-10-12 提的新需求）：抬手即一笔、可攒着；
      提交时逐笔**前缀验收**，对的落墨、遇到第一笔不对就停下并指出来
- [x] 端到端验证（真机级）：平板（MatePad Pro 13 1440×960）与折叠屏（Mate X5）
      逐屏截图核对；**用真实触摸画了「二」「一」并提交**，打分与落墨都对；
      折叠↔展开往返时断点跟随、用户手里的字不丢；深色模式（含分栏空态）正常

### B 段剩余

- [x] 版本号 1.0.2（versionCode 1000002）；出包 + store-check 无硬伤 + 归档
      （`releases/1.0.2/字苗-1.0.2.{hap,app}`，`gitDirty: false`）
- [x] 上架材料：`store/listing.md`（版本 / 支持设备 / 系统要求 / 更新日志）与
      `docs/上架提审材料.md`（大屏适配 + 截图说明）都同步了
- [x] **截图就位**（2026-10-12 被 AGC 退回一次后改正）：
      **大屏槽 3 张** `store/screenshots/大屏/`（平板原图 2880×1920 = 正 3:2，**不裁**）；
      **手机槽 5 张** `store/screenshots/`（1080×1920，含折叠屏那张）。
      大屏槽连退两次才对：**要按 1920×1280 一比一缩放，别交更大的图**
      （成交命令 `magick in.jpeg -resize 1920x1280 -strip -quality 92`）。
      规格、三次对照表与「为什么不能裁」都记在
      `docs/上架提审材料.md` 的「截图规格」一节
- [x] 提交工作区（1.0.2 改动，`6a96acf`）

### 待用户侧（AGC）

- [x] 1.0.2 提审并上线（2026-10-21 确认）
- [x] 系统要求写 HarmonyOS 6.0.0+（已生效，客服话术已备）

**验证环境**（2026-10-12 摸清）：SDK 自带 `Emulator` 能做折叠态切换与截图——
`-create <name> -deviceType foldable -screenProfile "Mate X5"`、`-instance <name>
-foldedState`、`-screenshot`、`-rotation`；foldable/triplefold/widefold 镜像已下载，
tablet 镜像沿用 `-install -deviceType tablet` 拉取。截图用
`hdc shell snapshot_display -f /data/local/tmp/x.jpeg` + `hdc file recv`。

---

## 〇、1.0.0 打回 → 1.0.1 修复（2026-10-09）

2026-10-09 收到审核意见（单号 461323198993524096），两条：

| # | 审核意见 | 真因 | 修复 |
|---|---|---|---|
| 1 | 应用在首次启动、注册登录界面均未明确提示用户阅读隐私政策（指南 7.5） | 首启直接进字帖列表；「关于 → 隐私政策」入口存在，但**首启那一下没有任何提示** —— 审核看的正是首次进入 | 新增首启隐私门槛：`common/utils/PrivacyConsent.ets` + `features/privacy/components/PrivacyGate.ets`，`pages/Index` 分流；未同意进不了应用，「不同意」退出。结构对齐「奁」1.0.1 的门槛 |
| 2 | （可提升项，**不影响上架**）建议使用标准化隐私声明托管服务 | AGC 侧可选服务 | 暂不动；回复客服时说明后续评估 |

说明：

- 本应用**无注册、无登录**："注册登录界面"不适用（原句是"首次启动弹窗**或**
  注册登录界面展示"的并列句式），回复客服时主动说明。
- **版本 1.0.0 → 1.0.1**（versionCode 1000000 → 1000001）。市场侧要求重提的
  versionCode 必须大于上一版（同「奁」1.0.1 的结论）。
- 隐私政策文本同步加了「二、数据在哪里 → 同意记录」一条（本机保存同意时间与
  政策版本号、不上传）；**两份副本一起改**：`rawfile/licenses/PRIVACY-POLICY.txt`
  （主，随包分发）与 `~/harmony/apps/zimiao/store/privacy.md`（网页版）。
  网页版已重发 pages（`0cfc642`，2026-10-09，线上已验证）；政策再改要重跑
  `~/harmony/bin/build-pages.sh zimiao`。
- 同意判定 = 已同意 && 记录版本 === `PrivacyConsent.POLICY_VERSION`（现
  `2026-10-09`，与政策文本头部一致）。政策一改版换版本号，老用户自动重弹。
- 关于页版本号改为从 bundleInfo 动态读（原来写死「版本 1.0.0」）。
- Nutstore 又把 4 个工具的 exec 位吞了（`build-and-sign.sh` 报 Permission
  denied 才暴露），`chmod +x` 已恢复 —— 同「奁」TODO 里那条提醒。

模拟器冒烟（hm24，127.0.0.1:5555，调试包，2026-10-09，全过）：首启显示门槛 →
「查看《隐私政策》全文」展开新版全文、返回后门槛还在 →「不同意」进程退出、
任务销毁、不写状态（重启仍是门槛）→「同意并继续」进列表、
`preferences/privacy` 落盘（238 字节）→ 强杀重启直进列表 → 删掉
`preferences/privacy` 门槛重现 → 关于页显示「版本 1.0.1」、隐私政策入口仍通 →
深色模式门槛渲染正常。证据截图 4 张在
`~/harmony/apps/zimiao/store/screenshots/验证/`。

### 1.0.1 提审前还要做的

- [x] 提交工作区：`a91ffb1`（`gitDirty: false`）
- [x] 出市场包并复核：`releases/1.0.1/字苗-1.0.1.app`（14519363 字节，
      sha256 `ddad531b…`）。独立验签通过：发布证书（`CN=宋吴培…, Release`）、
      profile `release`/`app_gallery`；包内 versionCode 1000001、`buildMode:
      release`、零权限；BUILD.json `gitCommit a91ffb1`。store-check 无硬伤
- [x] 重发隐私政策网页版：pages `0cfc642`，线上已验证含「版本 2026-10-09」
      与「同意记录」
- [x] 补提审截图：首启门槛 → `store/screenshots/04-首启隐私门槛.jpeg`
      （1080×1920 深色，与 01/02/03 同套；裁自模拟器证据图，裁法记在
      上架提审材料·截图节）
- [ ] AGC 上传 1.0.1 → 提审；回复客服话术已备好：
      `~/harmony/apps/zimiao/store/客服回复话术.txt`

---

## 一、上架线（AGC / 主体侧）

- [x] **AGC 建应用**：包名 `com.songwupei.zimiao`（2026-10-06，随发布 Profile 一并确认）
- [x] **发布证书已定位**（2026-10-06）：`habit-racetrack-harmony/signature/habit-push.cer`
      就是 AGC 签发的**发布证书**，私钥在同目录 `habit-debug.p12`（公钥已验证匹配）——
      **账号级可复用**，字苗 不需要新办证书。
- [x] **发布 Profile 已就位**（2026-10-06）：`signature/zimiaoRelease.p7b` +
      `signature/zimiao-release.cer`，`tools/build-release.sh` 已改用它出包。
      2026-10-08 独立验签复核：包里是**发布证书**（`CN=…,Release`），Profile
      `type: release`、`app-distribution-type: app_gallery`、bundle 名对得上、
      有效期到 2029-10-03 —— 市场会认的那一种。
- [x] **提审整包定版**：`~/harmony/apps/zimiao/releases/1.0.0/字苗-1.0.0.app`（14.5MB）。
      2026-10-08 复核：sha256 与 `BUILD.json` 一致、包内 `buildMode: release`、
      零权限、源码对应 commit `747e185`（工作区干净）。
      → 2026-10-08 提审、**2026-10-09 被打回**（首启无隐私提示，
      **改用 1.0.1 重提**，见第〇节）。
- [x] **站点品牌修复**（2026-10-08）：公开页原先署着「奁」——描述、返回链接、
      页脚源代码链接都是站点生成器里写死的。已抽到 `app.conf` 的
      `SITE_TITLE` / `SITE_DESC` / `SITE_BRAND` / `SOURCE_URL` 并重发 pages；
      `bin/store-check.sh` 新增检查：隐私政策页标题必须含本应用名。
- [ ] 确认 **APP 备案**：AGC 提审流程里是否需要备案号？（咿呀毅芽的提审清单里没写，
      如果那次没有要，字苗大概率也不用，但值得在 AGC 里看一眼）
- [ ] **上传提审包**：AGC → 版本管理 → 上传 **1.0.1 的 .app**（1.0.0 已打回，见第〇节）→ 提审
- [ ] **邀请测试**一轮（注意：邀请测试也要用发布签名的 .app 上传；自装用调试签名那版）
- [x] **提审截图已就位**（2026-10-07）：3 张 1080×1920 —— 列表 / 详情动画 / 练习，
      在 `store/screenshots/`（深色一套；市场要求 ≥3 张，够）。
      原计划的「浅色整套」没拍，要补就切浅色后照 `docs/上架提审材料.md` 重拍
- [ ] **商标查询**：「字苗」第 9 / 41 / 42 类（中国商标网）

## 一之二、1.0.0 发布审查（2026-10-06）已补/结论

- [x] 版本号 → **1.0.0 / versionCode 1000000**（应用内关于页同步；1.0.0 为首次发布版）
- [x] 商店用**隐私政策链接页**：`docs/privacy.html`（与应用内文本一致）——
      需把它托管到可公网访问的地址（可放咿呀毅芽同款 Codeberg Pages），AGC 提审时填链接
- [x] 测试员说明：`docs/给测试员的三步说明.md`（邀请测试要发的那种）
- [x] 自动审查通过项：零权限、四条许可/政策文本齐、图标 512×3、仓库无签名材料/构建产物
- [x] **提审截图**（2026-10-07）：3 张深色（列表/详情/练习），见 `store/screenshots/`
- [!] 已知可接受项：多机型未测（在下面工程线里）
      —— **方向校验已补上**（2026-10-06，见工程线），这条不再是可接受项
      —— **MMAH 字典许可核实完了：写法是错的，必须改**（见工程线，2026-10-08）

## 二、工程线（产品与质量）

- [x] **隐私政策页真机目视确认**（2026-10-08）：关于 → 隐私政策 渲染正常；
      与应用商店版一致（差异只有线上版多一节「第三方数据来源」，这在
      `store/privacy.md` 的引言里已注明，应用内「关于」页展示同样的信息）
- [x] **练习页改版视觉复查**（2026-10-08）：绿格 + 朱砂待写提示 + 写对后落墨都对
      （写对第一笔后进度 1/14 → 2/14、笔迹落墨、朱砂提示移到第二笔）
- [x] **评分加书写方向校验**（2026-10-06 完成，**2026-10-08 真机复验通过**）：
      起点/首尾向量双条件判反向，提示"笔顺反了：这一笔要从另一头起笔"；
      离线断言 16 项全绿。真机上倒着写「奁」第一笔 → 提示正确弹出；
      同一笔正着写 → 通过。（注：合成手势点数 <3 时会被判"这一笔太短了"——
      真人手指不会这样，属测试手法问题）
- [ ] **多机型验证**：目前只有 ALN-AL10 一台的实测；AGC 的云测可以补
- [x] **MMAH 字典许可核实并修正**（2026-10-08 完成，`f8d5c74`）：
      上游 `COPYING`（两个独立镜像逐字一致）：**dictionary.txt 衍生自 Unihan + CJKlib，
      许可 LGPL-3.0-or-later** —— 此前写的 "CC-CEDICT / CC BY-SA" 是错的，
      而且 LGPL 全文（含 Unihan 声明）没随包。
      修法：新增 `rawfile/licenses/LGPL.txt`（上游原文）、重写 notice、
      重新生成 `meta.json`（数据字段逐字节未动）、关于页加「LGPL-3.0 全文」一节。
      6 处副本一并改：`LICENSE` / `README.md` / `NOTES.md` / `tools/extract-meta.mjs` /
      工作区 `store/privacy.md` 第六节 / `store/index.md`。
      真机复验通过；**市场包已重出归档**（sha256 `895c0ff4…`，旧包挪进 `superseded/`）；
      源码与站点均已推送（远端 main `f8d5c74`、pages `4e5d5b5`）。
      笔画数据那条 Arphic 的写法本来就是对的，未动。
- [ ] 小：`StrokeScorer.ets` 开头注释还写着"已知局限：不校验笔画方向"，已过时（方向校验 2026-10-06 就加了）—— 下个版本顺手改掉
- [ ] 可选：HAP 包体压缩（现在 ~31MB，rawfile 未压缩；可预压缩分片或按需下载）
- [ ] 可选：字卡/详情的**拼音发音（TTS）**
- [ ] 可选：练习进度/错题本（v2 起，需先定"进度存哪"）

## 三、操作备忘（容易忘的）

- `versionCode` 只能递增（当前 **1001001**，对应 1.1.1；0.2.0 时是 2000）；降级安装会报
  `install version downgrade`，需先 `hdc uninstall com.songwupei.zimiao`
- 站点文案在 `~/harmony/apps/zimiao/app.conf` 的 `SITE_TITLE` / `SITE_DESC` /
  `SITE_BRAND` / `SOURCE_URL`；改完跑 `~/harmony/bin/build-pages.sh zimiao` 重发
  pages（CDN 约 3～5 分钟），再跑 `bin/store-check.sh zimiao` 核对
- 手机无线调试：`hdc tconn 192.168.43.1:<手机显示的端口>`（端口重启会变）
- 详情页动画节奏：朱砂落墨时长 `AppConstants.ANIM_SETTLE_MS`（现 10ms≈瞬切）；
  整段笔画时长 `ANIM_MS_PER_UNIT` / `ANIM_MAX_MS`
- 发布包铁律：**不得含 INTERNET 权限**（`build-release.sh` 已内置自查）
- 本仓库外的相关目录：
  - `~/harmony/releases/` 出包归档
  - `~/harmony/apps/yiyayiya/source/` 咿呀毅芽（上架流程与提审材料的参照）

---

## 一之七、规范部首（GF 0012）+ 批量查字（2026-11-01，进行中）

**背景**：兔在康熙字典属儿部，但《通用规范汉字字典》归刀部。当前 `radical`
来自 Make Me a Hanzi / Unihan `kRSUnicode`，都是康熙 214 部；基本区 9,574 字
（以及扩展基本区 11,371 字）都存在同类口径问题，不是单字 bug。

**决定**：基本区按 GF 0012-2009 归部；详情页显示「字形附形（主部首）」，如
`⺈（刀）`；筛选取主部首，标签 `水（氵）`；扩展 A/B 保留 Unihan 康熙部并标来源。
多字查询先做「批量查字」：≥2 个汉字按码点拆、去重、保序，点字进详情。

- [x] 根因排查 + 官方 PDF（GF 0012 附录 A，PDF 127–236 页）逐格 OCR 原型
- [x] 数据/脚本骨架：`tools/fetch-radical-sources.mjs`、`tools/ocr/gf0012_extract.py`、
      `tools/build-gf0011-groups.mjs`、`tools/build-gf0012-table.mjs`
- [x] 中间数据保留：PDF/页图/逐页 JSONL 在 `tools/.cache/gf0012/`；最终表、
      OCR 表、diff、provenance、人工覆盖在 `tools/data/radicals/`
- [x] `meta.json` / `dict.json` 增加 `radicalMains`、`radicalSources`；详情页/筛选/
      loader 已适配（编译通过）
- [x] 批量查字 MVP（`CharListPage`）：码点拆字、去重、100 字上限、缺字提示、
      批量模式隐藏筛选；编译通过
- [x] GF 0012 附录 A 全量逐格 OCR（110 页）；`gf0012-manual.tsv` 已固定 32 个金标/复核字
- [ ] 默认 9,574 字仍有约 4,305 字没有可靠归部（回退康熙）；完整覆盖需正文归部表/人工复核
- [x] 管线端到端：`gf0012.tsv` → `extract-meta.mjs` → `extract-dict.mjs`；`verify-data.mjs` 全部断言通过
- [x] `node tools/verify-data.mjs` + 金标用例（兔/免/军/彬/赣…）通过；`tools/build-and-sign.sh --unsigned` 编译通过
- [ ] 真机回归（当前无设备连接）；批量查字和部首筛选只做了编译验证
- [ ] README/NOTES/关于页数据说明与许可文案随发布更新
