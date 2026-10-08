# 字苗 · 待办

> 分两条线：**上架线**（只差 AGC/主体侧操作）与**工程线**。
> 恢复工作的完整说明见 `HANDOFF.md`；动代码前先看 `NOTES.md`。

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
      零权限、源码对应 commit `747e185`（工作区干净）。**提审就交这个文件。**
- [x] **站点品牌修复**（2026-10-08）：公开页原先署着「奁」——描述、返回链接、
      页脚源代码链接都是站点生成器里写死的。已抽到 `app.conf` 的
      `SITE_TITLE` / `SITE_DESC` / `SITE_BRAND` / `SOURCE_URL` 并重发 pages；
      `bin/store-check.sh` 新增检查：隐私政策页标题必须含本应用名。
- [ ] 确认 **APP 备案**：AGC 提审流程里是否需要备案号？（咿呀毅芽的提审清单里没写，
      如果那次没有要，字苗大概率也不用，但值得在 AGC 里看一眼）
- [ ] **上传提审包**：AGC → 版本管理 → 上传上面那个 .app → 提审（**唯一剩的发布动作**）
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
- [ ] **MMAH 字典许可条款核实 —— 已核实（2026-10-08），结论是要改**：
      上游 `COPYING`（两个独立镜像逐字一致）写的是 **dictionary.txt 衍生自 Unihan + CJKlib，
      许可 LGPL-3.0-or-later**；**不是 CC-CEDICT，也不是 CC BY-SA** —— 我们一直写错了，
      而且 **LGPL 全文 + Unihan 声明没随包**（上游要求那个 `LGPL` 文件跟 dictionary.txt 一起分发）。
      要改的地方（6 处，都是同一句错话的副本）：
      - `rawfile/licenses/DICTIONARY-NOTICE.txt`（应用内「关于」页正在展示这段）
      - 新增 `rawfile/licenses/LGPL.txt`（上游 `LGPL`，含 Unihan COPYRIGHT AND PERMISSION NOTICE）
      - `LICENSE` 末节表格与正文、`README.md`、`NOTES.md`
      - `tools/extract-meta.mjs`（notice 和 `strokes/meta.json` 的内嵌 meta 都是它生成的）
      改完要重出 debug/市场包 —— **已归档的 `字苗-1.0.0.app` 里就是旧文字，不能拿它提审**
      （好在还没上传）。笔画数据那条 Arphic 的写法是对的，不动。
- [ ] 小：`StrokeScorer.ets` 开头注释还写着"已知局限：不校验笔画方向"，已过时（方向校验 2026-10-06 就加了）—— 下个版本顺手改掉
- [ ] 可选：HAP 包体压缩（现在 ~31MB，rawfile 未压缩；可预压缩分片或按需下载）
- [ ] 可选：字卡/详情的**拼音发音（TTS）**
- [ ] 可选：练习进度/错题本（v2 起，需先定"进度存哪"）

## 三、操作备忘（容易忘的）

- `versionCode` 只能递增（当前 **1000000**，对应 1.0.0；0.2.0 时是 2000）；降级安装会报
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
  - `~/NutstoreFiles/projects/habit-racetrack-harmony/` 咿呀毅芽（上架流程与提审材料的参照）
