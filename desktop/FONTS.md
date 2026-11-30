# 桌面版字体

只用于**单字字形**（列表字格、详情字头、无分笔大字、简繁互链）；UI 正文仍用系统字体。

字体源文件在 `android/fonts/`（与 Android 共用子集），桌面端转成 WOFF2 后放在
`src-tauri/resources/fonts/`，由 Rust 的 `read_resource_bytes` 读给 WebView，
前端用 `FontFace` 注册：

| 文件 | 家族 | 覆盖 | 大小 | SHA256 |
|---|---|---|---:|---|
| `LXGW-base.woff2` | Zimiao LXGW | 基础区 20,945 字 | 4.7MB | `301a3a6b…` |
| `LXGW-extA.woff2` | Zimiao LXGW ExtA | 扩展 A 6,561 字 | 2.1MB | `2f434fe6…` |
| `Plangothic-ExtB.woff2` | Zimiao Plangothic ExtB | 扩展 B 42,720 字 | 5.6MB | `ff286971…` |

按码位选家族：

- `U+3400–U+4DBF` → ExtA
- `U+20000+` → ExtB
- 其余 → base

默认档只加载 base；扩展档（27,506）加 ExtA；全量档（70,226）再加 ExtB。
加载失败自动退回系统字体，不阻塞查字。

## 来源与许可

- 霞鹜文楷 LXGW WenKai v1.521，SIL OFL 1.1：
  <https://github.com/lxgw/LxgwWenKai>
- 遍黑体 Plangothic V2.9.5795 P1，SIL OFL 1.1：
  <https://github.com/Fitzgerald-Porthmouth-Koenigsegg/Plangothic_Project>

子集生成、覆盖断言与源 TTF 的 SHA256 见 `android/fonts/README.md`。
许可全文随包放在 `resources/data/licenses/`（`FONT-NOTICE.txt`、`OFL-LXGW.txt`、
`OFL-Plangothic.txt`）。

## 重新生成 WOFF2

需要 `woff2`（Debian/Ubuntu: `apt install woff2`；macOS: `brew install woff2`）：

```bash
cd desktop
for f in LXGW-base LXGW-extA Plangothic-ExtB; do
  woff2_compress ../android/fonts/$f.ttf
  mv ../android/fonts/$f.woff2 src-tauri/resources/fonts/
done
```

WOFF2 是无损压缩，不删字形；覆盖断言沿用 `android/fonts/verify.py`。
