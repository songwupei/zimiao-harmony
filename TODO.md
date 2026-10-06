# 字苗 · 待办

> 分两条线：**上架线**（只差 AGC/主体侧操作）与**工程线**。
> 恢复工作的完整说明见 `HANDOFF.md`；动代码前先看 `NOTES.md`。

## 一、上架线（AGC / 主体侧）

- [ ] **AGC 建应用**：包名 `com.songwupei.zimiao`（应用名：字苗）
- [ ] **发布证书**（账号级，和调试证书是两套）：
      - 先确认咿呀毅芽的**发布证书**在哪里（`habit-racetrack-harmony/signature/` 里只有 debug 和 push 的）
      - 找不到就新办：可复用 habit-debug 的密钥库，或重新生成密钥对/CSR
        （`hap-sign-tool generate-keypair / generate-csr`，需要时让 Claude 出命令）
      - AGC → 证书管理 → 新增**发布证书**，上传 CSR → 下载 `.cer`
- [ ] **发布 Profile**：AGC → Profile 管理 → 新增，类型选**发布**（不绑设备）→ 下载 `.p7b`
- [ ] 把发布材料放进 `signature/zimiao-release.cer` + `signature/zimiao-release.p7b`
      → `tools/build-release.sh` 会自动改用发布签名（会自动检查包内无 INTERNET 权限）
- [ ] 确认 **APP 备案**：AGC 提审流程里是否需要备案号？（咿呀毅芽的提审清单里没写，
      如果那次没有要，字苗大概率也不用，但值得在 AGC 里看一眼）
- [ ] **邀请测试**一轮（`tools/build-release.sh --install` 装给自己先用）
- [ ] 拍**提审截图**（≥3 张：列表/详情动画/练习，深浅色各一套；拍摄命令见
      `docs/上架提审材料.md`）→ 提交提审（文案/分级/隐私要点都在那份文档里）
- [ ] **商标查询**：「字苗」第 9 / 41 / 42 类（中国商标网）

## 二、工程线（产品与质量）

- [ ] **隐私政策页真机目视确认**（列表页「关于」→「隐私政策」）
- [ ] **练习页改版视觉复查**：绿格 + 淡朱"待写"提示 + 提交写对后的落墨过渡
- [ ] **评分加书写方向校验**（现在倒着描也能通过，对"教笔顺"是硬伤）
- [ ] **多机型验证**：目前只有 ALN-AL10 一台的实测；AGC 的云测可以补
- [ ] **MMAH 字典许可条款核实**（项目 README 当时网络拉不到；上架前确认一次）
- [ ] 可选：HAP 包体压缩（现在 ~31MB，rawfile 未压缩；可预压缩分片或按需下载）
- [ ] 可选：字卡/详情的**拼音发音（TTS）**
- [ ] 可选：练习进度/错题本（v2 起，需先定"进度存哪"）

## 三、操作备忘（容易忘的）

- `versionCode` 只能递增（当前 **2000**，对应 0.2.0）；降级安装会报
  `install version downgrade`，需先 `hdc uninstall com.songwupei.zimiao`
- 手机无线调试：`hdc tconn 192.168.43.1:<手机显示的端口>`（端口重启会变）
- 详情页动画节奏：朱砂落墨时长 `AppConstants.ANIM_SETTLE_MS`（现 10ms≈瞬切）；
  整段笔画时长 `ANIM_MS_PER_UNIT` / `ANIM_MAX_MS`
- 发布包铁律：**不得含 INTERNET 权限**（`build-release.sh` 已内置自查）
- 本仓库外的相关目录：
  - `~/harmony/releases/` 出包归档
  - `~/NutstoreFiles/projects/habit-racetrack-harmony/` 咿呀毅芽（上架流程与提审材料的参照）
