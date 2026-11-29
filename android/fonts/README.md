# 字苗 Android 内置字形字体

这些字体只用于「单字字形」：列表字格、详情字头、无笔顺大字、描红底字、
查字记录、简繁角标。**UI 正文（按钮、说明、标题）仍用系统字体。**

## 文件

| 文件 | 来源 | 覆盖 | 字形数 | SHA256 |
|---|---|---|---:|---|
| `LXGW-base.ttf` | 霞鹜文楷 LXGW WenKai v1.521 Regular，子集 | 基础区 20,945 字 | 20,949 | `48cb7c8d…` |
| `LXGW-extA.ttf` | 同上，子集 | 扩展 A 6,561 字 | 6,563 | `e434fcd8…` |
| `Plangothic-ExtB.ttf` | 遍黑体 Plangothic V2.9.5795 P1，子集 | 扩展 B 42,720 字 | 42,708 | `7d6327df…` |

三档覆盖（`verify.py` 每次构建前断言）：

| 档位 | 可见字 | 使用字体 | 缺字 |
|---|---:|---|---:|
| 默认 | 9,574 | `LXGW-base.ttf` | 0 |
| 扩展 A | 27,506 | base + `LXGW-extA.ttf` | 0 |
| 扩展 B | 70,226 | base + extA + `Plangothic-ExtB.ttf` | 0 |

## 源字体与许可

- **霞鹜文楷**：<https://github.com/lxgw/LxgwWenKai>，v1.521，SIL Open Font License 1.1。
  源文件 `LXGWWenKai-Regular.ttf`，SHA256
  `b64b7add297672bf04c54ce229678ddf09b4f9671cb1ece1f24c868f4226edd0`。
- **遍黑体**：<https://github.com/Fitzgerald-Porthmouth-Koenigsegg/Plangothic_Project>，
  V2.9.5795 P1，SIL Open Font License 1.1，基于思源黑体补充扩展区。
  源文件 `PlangothicP1-Regular.ttf`，SHA256
  `550b5d0775b15405946b18f4843df439a51e69508d7e6778d94c1f7a53dc5ad6`。

许可全文见 `OFL-LXGW.txt`、`OFL-Plangothic.txt`；应用内「关于」页读
`assets/licenses/FONT-NOTICE.txt` 和 `OFL.txt`。

## 重新生成子集

需要 Python 3 + `fonttools`：

```bash
python3 -m venv .venv && .venv/bin/pip install fonttools
python3 fonts/make-subsets.py \
  --lxgw  /path/to/LXGWWenKai-Regular.ttf \
  --plangothic /path/to/PlangothicP1-Regular.ttf
python3 fonts/verify.py
```

`make-subsets.py` 按 `entry/src/main/resources/rawfile/strokes/` 的三份字表
（`dict.json`、`dict-ext-a.json`、`dict-ext-b.json`）生成上面三个文件。
`verify.py` 会断言 9,574 / 27,506 / 70,226 三档全部有字形。

## 说明

- 字体是 Android 端资产，**不要放进 `entry/src/main/resources/rawfile/`**，
  否则鸿蒙 HAP 也会带上 30MB。
- `build.sh` 在 `rsync --delete` 之后把本目录的 `.ttf` 拷进
  `app/src/main/assets/fonts/`；`assets/` 本身不入库。
- 字体子集只删除字表外的字形，不改字形轮廓；OFL 允许子集与随应用分发。
  两份源字体都没有声明 Reserved Font Name。
