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
| 笔画名数据 | `cnchar-order` 3.2.6（MIT，author theajack，`github.com/theajack/cnchar`）的内嵌笔画名称序列，归一化为 GF 0012 五类（横 1、竖 2、撇 3、点/捺 4、折/钩 5）；本仓库只保留派生的 `cnchar-stroke-order.tsv`（6,939 字） |

**许可说明**：GF 0012 / GF 0011 是公开发布的国家语言文字规范。应用只使用其中的
**事实性归部结果**，不复制规范正文、不随包分发 PDF；关于页会注明出处。扩展 A/B 区
不在 GF 0012 范围内，继续使用 Unihan `kRSUnicode`（Unicode License）的康熙部首，
并在数据说明里标明。`cnchar-stroke-order.tsv` 派生自 cnchar-order 3.2.6
（MIT License，Copyright (c) theajack）；原始包不进仓库，只保留归一化后的
笔画类型事实数据，并在本 README 与 `tools/build-stroke-order.mjs` 注明来源。

## 文件

| 文件 | 提交 | 说明 |
|---|---|---|
| `gf0011-groups.json` | 是 | 201 主部首、附形、Unicode 部首补充区写法；筛选面板分组和「主部首↔附形」归一化用 |
| `gf0012.tsv` | 是 | **最终成果**：`char	main	form	page	confidence	oldRadical	oldMain	changed`，20,902 行；`confidence` = high / medium / main-high / main-medium / verified / vl-high / vl-medium / conflict / proxymismatch / strokemismatch / missing |
| `gf0012-main.tsv` | 是 | 正文归部表（PDF 6–126）按版面切格 + 字形匹配后的**每字一条**结果：`char	main	page	num	score	margin	confidence	support	alt	candidates	stroke	oldMain	changed	bbox` |
| `gf0012-main-report.md` | 是 | 正文表低置信/多部冲突的复核清单 |
| `cnchar-stroke-order.tsv` | 是 | `char count types`：cnchar-order（MIT）笔画名归一化为 GF 0012 五类的排序 key，6,939 字；部内笔画序对齐用 |
| `gf0012-ocr.tsv` | 是 | 中间成果：逐格 OCR 的 `char	main	form	rawRadical	page	row	col	score	recovered	why`，保留下来方便以后复核/重跑 |
| `gf0012-form-overrides.tsv` | 是 | 人工确认的显示附形（兔→⺈、化→亻）；只用于归部变化且字里出现的不是主部首本身的字 |
| `gf0012-diff.md` | 是 | 与旧 `meta.json` / Unihan 康熙部的差异清单，按「旧→新」分组，便于审校和以后查回归 |
| `gf0012-form-review.tsv` | 是 | 归部变化、需要人工确认显示附形的字 |
| `gf0012-default-review.tsv` | 是 | 默认 9,574 字里归部变化或 OCR 非 high 的待审清单（带页码/格子，供复核图用） |
| `gf0012-missing-default.tsv` | 是 | OCR 没抓到的默认字，按旧部/笔画列出，人工核对后填 `gf0012-manual.tsv` |
| `gf0012-provenance.json` | 是 | 生成日期、PDF/JSON 校验和、OCR 版本、页范围、覆盖率/冲突/缺字统计；`vl` 段记录 Qwen-VL 增补 |
| `gf0012-vl-proposal.tsv` | 是 | Qwen-VL 增补提案：1,505 条（`vl-high` 661 / `vl-medium` 844），`build-gf0012-table.mjs` 与 `apply-vl-proposals.mjs` 的输入 |
| `gf0012-vl-review.tsv` | 是 | VL 复核队列：2,688 条（无模型命中 2,070 / 冲突 357 / 归部变化 261） |
| `gf0012-vl-review-priority.tsv` | 是 | 618 条优先复核（冲突 + 归部变化），带页码/行/列，供复核图用 |
| `gf0012-vl-review-cells.tsv` | 是 | 全量复核队列的格子坐标（2,688 条，含无模型命中） |
| `gf0012-vl-audit.md` | 是 | 48 格人工目检 + 11 条人工金标；复核图批准 603 条；覆盖 53.1% → 75.2% |
| `gf0012-vl-approved.tsv` | 是 | 复核图人工同意的 603 条（按 `vl-high` 并入），`apply-vl-proposals.mjs`/build 的输入 |
| `gf0012-vl-review-skipped.tsv` | 是 | 15 条部首不在 GF0011 闭集、待人工的复核条目 |
| `gf0012-rebuild-analysis.md` | 是 | 全量 build 沙盒对比（1,505 基线）：新 OCR 附录-only 8,089/6,587，低于当时 8,101/6,593；结论不采用 |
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

> ⚠️ `build-gf0012-table.mjs` 读的 `tools/.cache/gf0012/raw/cells.jsonl` 只能是
> **附录 127–236 页**（旧口径 21,135 格）。`gf0012_extract.py --pages 6-126` 是
> 正文表布局/整页 OCR 的输入，**不要**把 6–236 拼进 `cells.jsonl`；否则正文页
> 会被当成附录格，冲突和误判明显增加（2026-11-03 沙盒实测：8,101→8,086）。

### 正文归部表（PDF 6–126，201 部顺序）

附录 A 是「字（部首）」检索表，单格 OCR 容易把「字」和「（部首）」串在一起；
正文表每格只有一个字，部首由**所在部段落**决定，是补全回退字的可靠来源。

```bash
# 4a. 按版面切格：六列横向投影 + 笔画小标题（得到字格 bbox / 笔画标题）
uv run --python 3.12 tools/ocr/gf0012_main_layout.py --pages 6-126

# 4b. 整页 OCR 读部号：逐页 `N X部` 的段落变化（PDF 6–126）
uv run --python 3.12 tools/ocr/gf0012_main_extract.py --pages 6-126
#    已有 6–71 的旧结果、只补 72–126 时：
# uv run --python 3.12 tools/ocr/gf0012_main_extract.py --pages 72-126 --start-current 90

# 4c. 用整页 OCR 的部号 + 版面笔画标题给字格重新标部号/笔画组；
#     版面漏掉的字格用整页 OCR 格子补洞
uv run --python 3.12 tools/ocr/gf0012_main_relabel.py

# 4d. 字形匹配：笔画组内候选字渲染成 64×64，Chamfer 距离取 top-k
uv run --python 3.12 tools/ocr/gf0012_main_match2.py \
  --cells tools/.cache/gf0012/main-raw/relabel-cells.jsonl

# 4e. 每字一条：同一字多格时按字形分 + 旧部首/附录先验取最可信的一格
node tools/build-gf0012-main.mjs

# 4f. 重新生成最终表（正文表 high/medium 优先，附录/旧部首兜底）
node tools/build-gf0012-table.mjs
```

正文表的版面约定（实测）：部标题 `N X部` 上下有整列横线；笔画小标题
`N画`/`N至M画`/`N画以上` 印在**组与组之间**，标题给它**上面**那一组用
（`一画` 后面是 2 画字，`二画` 后面是 3 画字）；每部**最后一组**没有收尾
标题，笔画数未知，只能用「不低于最后一个标题的下界」作提示。字格识别
用 Chamfer 距离而不是 OCR：扫描件的单字 OCR 会把「桌」读成「卓」、
「鳪」读成「鸠」，字形距离对形近字更稳。6–42 页的逐格慢 OCR
（`main-slow.tsv`）只作交叉校验：同一格同字加分、异字略减分；部号一致
也加分，不覆盖 Chamfer 的字形结论。

中间数据（不进仓库）：`tools/.cache/gf0012/mainpages/`（页图）、
`main-raw/layout/`（逐页切格）、`layout-cells.jsonl`（全部字格）、
`main-match2.tsv`（逐格匹配）、`main-chamfer-templates.npz`（渲染模板缓存）。
删除缓存后按 4a–4d 可重建；页图用 poppler `pdftoppm` 300 dpi 重新渲染。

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
5. 金标用例：兔→刀、免→刀、争→刀、元→一、充→亠、克→十、六→亠、冬→夂、
   军→冖、化→人、去→土、意→音、居→尸、电→田、彬→木、赣→音、闻→门、颖→页、
   都→邑、阳→阜。

## 当前状态

- [x] 根因确认（康熙 214 部 vs GF 0011/0012 201+99 部）
- [x] 官方 PDF / GF 0011 JSON 下载与校验
- [x] 附录 A 页范围确认（PDF 第 127–236 页，逐页有「四画」「五画」等笔画头）
- [x] 逐格 OCR 原型（6 列 × 32 行，固定列位）
- [x] 全量逐格 OCR（35–40 页/进程并行；复杂字页约 2 分钟/页）
- [x] `extract-meta.mjs` / `extract-dict.mjs` 接入 `radicalMains` / `radicalSources`
- [~] 默认 9,574 字人工复核：金标 18 字已固定在 `gf0012-manual.tsv`；
      `gf0012-default-review.tsv` 里仍有 conflict / proxymismatch 队列
- [x] 正文归部表版面切格（PDF 6–126，201 部顺序，部标题横线 + 笔画小标题）
- [x] 字格 Chamfer 字形匹配（笔画组候选 + 部先验），逐字一条汇总
- [x] 正文格↔附录同形格互认（10,984 对唯一配对）+ 附录「只裁字」重认
- [x] 正文表 201 部跑完并接入 `gf0012.tsv`：high/medium 优先，
      低置信/缺字回退附录 A high/verified/medium → 旧康熙部
- [x] Qwen-VL 附录定位 + 小候选：1,505 条提案 + 603 条复核图批准，共 **2,108 条**
      `vl-high`/`vl-medium` 并入（manual 之后、正文表/附录之前）；发布数据默认
      **7,196/9,574（75.2%）**，基本区 **8,704/20,902（41.6%）**；
      `verify-data` 全部断言通过（Node 20 用 `npx tsx tools/verify-data.mjs`）
- [ ] 剩余默认 2,378 字仍回退康熙（含 43 个 GF 范围外）；15 条复核条目部首非法
      待人工（`gf0012-vl-review-skipped.tsv`）；2,070 条无模型命中已试次优格
      692 格（净提案 -1），结果存档 `qwen-vl-candidates-pass2.tsv`
