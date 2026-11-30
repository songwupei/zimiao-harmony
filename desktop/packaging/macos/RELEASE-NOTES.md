# macOS 1.5.2 发布材料（未签名）

产物由 `tools/mac-build.sh --universal` 在 macOS 12.7.6（2015 款 Intel Mac）上构建。
没有 Apple 开发者账号，所以**不签名、不公证**，用户首次打开要手动放行。

## 一、上传前检查清单

在 Mac 上逐项过一遍，全绿再传：

- [ ] 双击 `.app` 能被 Gatekeeper 拦下后「右键 → 打开」成功启动
- [ ] 三档字库切换正常：9,574 / 27,506 / 70,226
- [ ] 查字：拼音、汉字、部首面板（输入 `shui` 应筛出水部 485 字）
- [ ] 详情：笔顺播放、上一笔/下一笔、简繁异体卡
- [ ] 备课：新建字表、批量粘贴、生成字帖、打印对话框「存为 PDF」
- [ ] 深色模式切换后画布与文字颜色正常
- [ ] 设置里显示版本 `1.5.2`、数据 `2026-11-29 · schema 3`
- [ ] 冷启动无网络请求（断网后重启仍可用）
- [ ] 记录 dmg 的 sha256 与体积

已知未验证：arm64（Apple Silicon）部分只能确认编译通过，Intel 机器上跑不了。

## 二、Release 追加段落

贴到现有 `v1.5.2` Release 说明的末尾（不要新建 tag）：

```markdown
### macOS 12 及以上（Universal，未签名）

- 下载：`zimiao_1.5.2_universal.dmg`（<体积>）
- sha256：`<待填>`
- 覆盖 Intel 与 Apple Silicon；在 macOS 12.7.6 上验证

未签名的应用首次打开会被 Gatekeeper 拦下，属正常现象：

1. 在 Finder 里**右键**「字苗」→ **打开** → 再点「打开」；
2. 若提示“已损坏，无法打开”，执行：

   ```bash
   xattr -dr com.apple.quarantine /Applications/字苗.app
   ```

应用完全离线，不联网、不申请权限。
```

上传要点：

- 附件名统一 ASCII：`zimiao_1.5.2_universal.dmg`（Tauri 默认产物名可能是
  `zimiao_1.5.2_universal.dmg` 或带架构后缀，上传时改成这个）。
- 传到**现有** `v1.5.2` Release，tag 不动；Linux deb 已在里面。
- 传完把体积、sha256 回填到上面段落。

## 三、下载页文案

放在项目主页的 Linux 区块下面：

```markdown
### macOS 12+

[zimiao_1.5.2_universal.dmg](<release 链接>) · Universal（Intel / Apple Silicon）· 未签名

首次打开：右键 → 打开。若提示“已损坏”：
`xattr -dr com.apple.quarantine /Applications/字苗.app`
```

## 四、以后怎么办

- 想免掉“右键打开”：Apple Developer Program $99/年，用 `RELEASE.md` 第 2 节的
  Developer ID 变量走签名 + 公证即可，构建命令不变。
- 2015 款最高只能到 Monterey，Xcode 停在 14.2；将来 Tauri 要求新 SDK 时改用
  GitHub Actions 或云 Mac 出包，代码不用改。
