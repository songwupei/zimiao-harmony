# Windows 1.5.2 发布材料（未签名）

产物：NSIS per-user 安装包 `zimiao_1.5.2_x64-setup.exe`，不需要管理员权限。
WebView2 用 `downloadBootstrapper`：Win11 自带；Win10 首次安装会联网拉运行时。

## 一、怎么构建（三选一）

| 路线 | 适用 | 成本 |
|---|---|---|
| **Windows 机器/虚拟机** | 最稳，能实测 | 一台 Win10/11 |
| **GitHub Actions** | 没有 Windows 机器 | 公开仓库免费；需把仓库镜像到 GitHub |
| Linux 交叉编译 | 最后手段，不保证 | 要自备 NSIS + lld + cargo-xwin |

### A. Windows 本机

```powershell
powershell -ExecutionPolicy Bypass -File tools\windows-build.ps1
```

脚本会检查 Node/Rust、缺 `all.json` 时从 deb 里补、`npm ci` → `data` → `check` →
`tauri build --bundles nsis`，最后打印体积与 sha256。

### B. GitHub Actions

`.github/workflows/windows.yml` 已就绪，触发方式 `workflow_dispatch` 或推 `v*` tag。
需要先把 Codeberg 仓库镜像到 GitHub（公开仓库 Actions 免费）；产物在 Actions 的 artifact 里。

### C. Linux 交叉编译（不推荐）

需要 `cargo-xwin`、`lld-link`、`makensis` 和 NSIS 的 Stubs/Plugins
（Arch 官方仓库没有 nsis，AUR 有）。命令：

```bash
rustup target add x86_64-pc-windows-msvc
npm run tauri build -- --runner cargo-xwin --target x86_64-pc-windows-msvc --bundles nsis
```

Tauri 官方明确说这不是常规路径，MSI 更是只能在 Windows 上出。能用 A/B 就别用 C。

## 二、上传前检查清单

- [ ] Win11 双击安装、开始菜单出现「字苗」、能卸载
- [ ] Win10（无 WebView2）首次安装能自动拉运行时
- [ ] 三档字库切换：9,574 / 27,506 / 70,226
- [ ] 查字、笔顺播放、简繁卡
- [ ] 备课、打印对话框「打印成 PDF」
- [ ] 深色模式
- [ ] 微软拼音输入、125% / 150% 缩放不糊不越界
- [ ] 设置里版本 `1.5.2`
- [ ] 记录体积与 sha256

## 三、Release 追加段落

贴到 `v1.5.2` Release（不要新建 tag）：

```markdown
### Windows 10/11（x64，未签名）

- 下载：`zimiao_1.5.2_x64-setup.exe`（<体积>）
- sha256：`<待填>`
- 每用户安装，不需要管理员权限；Win10 首次装会联网获取 WebView2

未签名安装包会触发 SmartScreen：

1. 双击安装包 →「Windows 已保护你的电脑」→ **更多信息** → **仍要运行**；
2. 或先在 PowerShell 里：`Unblock-File .\zimiao_1.5.2_x64-setup.exe`

应用完全离线，不联网、不申请权限。
```

## 四、签名（以后再说）

- Windows 没有"免费但用户无感"的签名途径。可选 Azure Trusted Signing（按月）或
  EV 代码签名证书（一次性 + 年费），给 `.exe` 和安装包都签。
- 新证书仍有 SmartScreen 信誉积累期，EV 证书能缩短。
- 不签名的代价只是首次运行的红色提示，不影响功能。

## 五、发布渠道

- 官网/Codeberg Release：安装包 + sha256。
- `winget`：提交 manifest（`winget-pkgs`），用户 `winget install songwupei.zimiao`。
- Microsoft Store：以后再说，需要 MSIX 打包与商店审核。
