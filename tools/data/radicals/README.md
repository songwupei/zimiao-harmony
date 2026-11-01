# tools/data/radicals — 规范部首归部数据（GF 0012-2009）

字苗原来的 `radicals` 来自 Make Me a Hanzi / Unihan `kRSUnicode`，是**康熙 214 部**；
《通用规范汉字字典》用的是 **GF 0011-2009《汉字部首表》**（201 个主部首 + 99 个附形）
和 **GF 0012-2009《GB13000.1字符集汉字部首归部规范》**（20,902 字归部表）。
两者不是同一套口径：兔在康熙属「儿」部，规范归「刀」部；免、元、充、克等也一样。

这份目录只放**可提交的数据和说明**。原 PDF、页图、逐页原始 OCR 放在
`tools/.cache/gf0012/`（`.gitignore` 已忽略），需要时按下面的步骤重新生成；
不要把 PDF 或页图提交进仓库。

## 标准与来源

| 项 | 内容 |
|---|---|
| 归部规范 | GF 0012-2009《GB13000.1字符集汉字部首归部规范》，教育部、国家语委 2009-01-12 发布，2009-05-01 实施，语文出版社 |
| 部首表 | GF 0011-2009《汉字部首表》，201 主部首 + 99 附形部首 |
| 覆盖范围 | GB 13000.1 字符集 20,902 个汉字（即 U+4E00–U+9FA5 基本区） |
| 官方 PDF | 236 页扫描件，无文本层；来源镜像 `github.com/docrealm/docs-standard-gf`，文件名 `GF 0012-2009 GB13000.1字符集汉字部首归部规范.pdf` |
| PDF SHA-256 | `3ae1063127f2e25feb5769a08d368459bc5af58f80cb590bedd692b81c0d4484` |
| 部首表 JSON | `github.com/leonsilicon/table-of-indexing-chinese-character-components`（MIT），由 GF 0011 文本转 JSON；本仓库只保留归一化后的 `gf0011-groups.json` |
| 部首表 JSON SHA-256 | `7b5daf46dff313bab4b1e146abf97891c36b8080b79a1bfa34a5f26d56668b88` |

**许可说明**：GF 0012 / GF 0011 是公开发布的国家语言文字规范。应用只使用其中的
**事实性归部结果**，不复制规范正文、不随包分发 PDF；关于页会注明出处。扩展 A/B 区
不在 GF 0012 范围内，继续使用 Unihan `kRSUnicode`（Unicode License）的康熙部首，
并在数据说明里标明。

## 文件

| 文件 | 提交 | 说明 |
|---|---|---|
| `gf0011-groups.json` | 是 | 201 主部首、附形、Unicode 部首补充区写法；筛选面板分组和「主部首↔附形」归一化用 |
| `gf0012.tsv` | 是 | **最终成果**：`char	main	form	page	confidence	oldRadical	oldMain	changed`，20,902 行；`confidence` = high / medium / conflict / missing |
| `gf0012-ocr.tsv` | 是 | 中间成果：逐格 OCR 的 `char	main	form	rawRadical	page	row	col	score	recovered	why`，保留下来方便以后复核/重跑 |
| `gf0012-form-overrides.tsv` | 是 | 人工确认的显示附形（兔→⺈、化→亻）；只用于归部变化且字里出现的不是主部首本身的字 |
| `gf0012-diff.md` | 是 | 与旧 `meta.json` / Unihan 康熙部的差异清单，按「旧→新」分组，便于审校和以后查回归 |
| `gf0012-form-review.tsv` | 是 | 归部变化、需要人工确认显示附形的字 |
| `gf0012-default-review.tsv` | 是 | 默认 9,574 字里归部变化或 OCR 非 high 的待审清单（带页码/格子，供复核图用） |
| `gf0012-missing-default.tsv` | 是 | OCR 没抓到的默认字，按旧部/笔画列出，人工核对后填 `gf0012-manual.tsv` |
| `gf0012-provenance.json` | 是 | 生成日期、PDF/JSON 校验和、OCR 版本、页范围、覆盖率/冲突/缺字统计 |
| `../../.cache/gf0012/` | 否 | PDF、页图、逐页 JSONL；`tools/fetch-radical-sources.mjs` + `tools/ocr/gf0012_extract.py` 可重建 |
| `../../.cache/gf0011/` | 否 | GF 0011 原始 JSON；可重建 |

## 重新生成

```bash
# 1. 下载并校验 PDF 和 GF 0011 JSON（缓存在 tools/.cache/）
node tools/fetch-radical-sources.mjs

# 2. 生成归一化部首分组（提交物）
node tools/build-gf0011-groups.mjs

# 3. 渲染附录 A 页图 + 逐格 OCR（需要 poppler 的 pdftoppm）
uv run --python 3.12 tools/ocr/gf0012_extract.py

# 4. 归一化、闭集校正、校验、生成 gf0012.tsv / diff / provenance
node tools/build-gf0012-table.mjs
```

第 3 步的 Python 依赖写在脚本头的 PEP 723 元数据里（`rapidocr-onnxruntime`、
`pillow`、`numpy`），`uv run` 会自动装到临时环境，不污染项目。

## 数据口径

- `main`：GF 0011 的 201 个主部首之一（如 `刀`、`水`、`人`）。
- `form`：字里实际出现的写法（如 `⺈`、`氵`、`亻`）；没有附形时等于 `main`。
  详情页显示 `form（main）`，筛选按 `main` 分组，标签用 `main（代表附形）`。
- 扩展 A/B 区、以及基本区里 43 个不在 GB 13000.1 归部表内的部首补充/扩展 A 部件字：
  `main = form = 当前 Unihan 康熙部首`，`confidence = kangxi`，UI/关于页标注来源。

## 人工复核

OCR 不是终审。`gf0012-default-review.tsv` 列出默认 9,574 字里归部变化或
置信度不是 high 的条目；`tools/ocr/gf0012_review_sheet.py` 会按
`char old→new confidence page` 拼成复核图，每格是附录 A 的原始
「字（部首）」裁剪：

```bash
awk -F'\t' 'NR==1 || (($6=="high" || $6=="conflict") && $4!="" && $3!=$4)' \
  tools/data/radicals/gf0012-default-review.tsv > /tmp/review.tsv
uv run tools/ocr/gf0012_review_sheet.py --review /tmp/review.tsv \
  --out tools/.cache/gf0012/review --per-sheet 40
```

看图确认后：

- 主部首对、显示附形也对：不用动；
- 主部首对、但字里实际是附形（兔→⺈）：写 `gf0012-form-overrides.tsv`；
- 整条都要改/OCR 没抓到：写 `gf0012-manual.tsv`（`char main form note`），
  它的优先级最高，会被标成 `verified`；
- 不能确认：留在 `conflict` / `medium`，数据管线会退回康熙口径，
  不会把没把握的改动写进发布包。

`gf0012-missing-default.tsv` 是 OCR 完全没抓到的默认字，按旧部/笔画列出，
可据此在 PDF 里定位后补 `gf0012-manual.tsv`。

### 快慢两种 OCR

- 默认 `tools/ocr/gf0012_extract.py`：逐格识别，约 60 秒/页，char/部首最准；
- `--fast`：整页检测一次再按网格归位，约 10–20 秒/页，快一个数量级，
  但复杂字/小部首的误识明显更多。**发布数据以逐格结果为准**；fast 只适合
  先跑通或做交叉校验。

## 校验底线

1. `gf0012.tsv` 必须正好覆盖 20,902 个基本区字，每个字只出现一次；
2. `main` 必须是 `gf0011-groups.json` 里的 201 个主部首之一；
3. `form` 必须能归一到对应的 `main`（允许 `form` 是附形或等于 `main`）；
4. 与 `meta.json` / `dict.json` 的旧值做 diff；`confidence=verified` 的差异要逐条人工看过；
5. 金标用例：兔→刀、免→刀、元→二、充→亠、克→十、六→亠、冬→夂、军→冖、
   刘→文、化→人、去→土、意→音、居→尸、电→田、彬→木、赣→音、闻→门、颖→页。

## 当前状态

- [x] 根因确认（康熙 214 部 vs GF 0011/0012 201+99 部）
- [x] 官方 PDF / GF 0011 JSON 下载与校验
- [x] 附录 A 页范围确认（PDF 第 127–236 页，逐页有「四画」「五画」等笔画头）
- [x] 逐格 OCR 原型（6 列 × 32 行，固定列位）
- [x] 全量逐格 OCR（35–40 页/进程并行；复杂字页约 2 分钟/页）
- [x] `extract-meta.mjs` / `extract-dict.mjs` 接入 `radicalMains` / `radicalSources`
- [~] 默认 9,574 字人工复核：金标 18 字已固定在 `gf0012-manual.tsv`；
      `gf0012-default-review.tsv` 里仍有 conflict / proxymismatch 队列
- [ ] 完整覆盖：附录 A 的小部首 OCR 对复杂字仍会串字/误读；下一步建议提取
      **正文归部表**（PDF 1–126 页，按 201 部顺序、每部以大字「N X部」起段），
      用「部首段落 + 单字格」交叉校验附录 A，而不是继续逐条人眼校 proxymismatch
- [ ] 扩展到 20,902 字全量（当前发布数据只使用 high/verified 行，其余回退康熙）
