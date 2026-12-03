# tools/data/lexicon — 一级字简释与组词

字苗 1.1.0 起，详情页在拼音、部首、笔画之外，再显示一张「意思」卡和一组
「组词」。一级字 3,500 条已审；1.4.3 起补默认档其余字，目标 **9,574 字都有简释**
（工作单见下，进行中）。二级、三级字暂不配组词。

## 文件

| 文件 | 说明 |
|---|---|
| `sample.tsv` | 20 条样例，用来定语气和长度，不参与构建 |
| `level1.tsv` | 全量 3,500 条，构建输入（批量起草后生成） |
| `tools/.cache/lexicon/batch-NNN.tsv` | 每批 100 字的草稿，不进仓库 |
| `tools/.cache/lexicon/batch-NNN.reference.tsv` | 参考读音/释义/候选词，不进仓库 |
| `tools/.cache/lexicon/batch-NNN.review.md` | 审查表（必审 + 抽检 + 全表），不进仓库 |
| `entry/src/main/resources/rawfile/lexicon/poem-lines.json` | 一级字 → 1–2 句名句，`tools/poem-lines.mjs` 生成 |

## 列

```
char	pinyin	gloss	words	reviewed
```

- `char`：单个汉字，必须在一级字表里。
- `pinyin`：与 app 里 `meta.json` 的常用读音一致。多音字**只解释常用读音**，
  另一个读音留到以后做多音字卡片时再说。
- `gloss`：一句话简释，10–30 字，小学生能懂；尽量不在释义里用本字。
- `words`：3–4 个组词，用 `|` 分隔；必须含本字、常用、和释义对得上，
  不收专名、成语和生僻词。虚词可以用短语（如「我的」「来了」「好吗」）。
- `reviewed`：`0` 待审，`1` 已审。只有 `1` 的条目才会进发布包。

以 `#` 开头的行是注释，构建时跳过。

## 内容来源与许可

- **简释全部原创**：LLM 起草 + 人工审校，不复制任何字典、词典的句子。
- **组词候选**用 jieba 词典（MIT）的词频筛选，再人工删改；发布包里只存词，
  不存 jieba 的释义或词频。
- `chinese-xinhua`、`mapull/chinese-dictionary`、萌典等只放在
  `tools/.cache/` 里做**校对参考**，不进仓库、不进安装包。它们要么是爬取数据、
  授权不明，要么是 CC BY-ND（禁止改写），不能作为发布内容。
  参考词典只用来核对读音/义项、找候选词；简释必须自己写，不能照抄或改写原句。
  `--ref` 指定的词典也按同样规则处理，**不要提交到仓库**。
- 详情页「关于」里的数据来源说明需要补一行：组词由 jieba 词典（MIT）辅助筛选。

## 四栏工作台（P0，SQLite 真源）

2026-11-27 起，四栏（字形 / 意思 / 组词 / 名句）的主数据在：

```
tools/data/lexicon/lexicon.db
```

字段状态：

```
missing / draft / reviewed / flagged / na / pending（待考）
```

- 内容完成度只统计 `gloss` / `words` / `quotes` 的 `reviewed`；
- `na` 和 `pending` 都不算完成；`na` 进长期复核，`pending` 留在缺口队列；
- 字形单独 `glyph_status`：`auto / reviewed / flagged`，不计内容完成度；
- 名句 `tag='必学'` 表示中小学语文课本；公版诗词 `tag=''`；
- 高风险按版本在 `risk` 表维护，可带风险发布但必须签字。

建库/重建（会用现有 TSV/JSON 覆盖 DB，先备份）：

```bash
node tools/build-lexicon-db.mjs --check   # 只校验
node tools/build-lexicon-db.mjs           # 建库，旧库自动备份
```

工作台：

```bash
node tools/lexicon-workbench.mjs
# 打开 http://127.0.0.1:8787；端口占用：PORT=8788 ...
```

四栏、四灯、N/A/待考、10-dicts 多源参考、参考建议都在里面；支持暖纸/深色
主题（右上角切换，`localStorage` 记住）；组词 tab 有 10-dicts + jieba 词频候选；
名句 tab 有公版诗词候选。

### 公版名句候选

```bash
node tools/build-poem-candidates.mjs --check
node tools/build-poem-candidates.mjs
```

- 源：`/home/songwp/NutstoreFiles/8-MyData/Poems/canonical/poems.jsonl`
  （chinese-poetry，MIT；78,768 首公版诗词）；
- 输出：`tools/data/lexicon/poem-candidates.db`（每字最多 12 句）；
- 覆盖：6,097 / 9,574 字，62,528 条；
- 排序：唐诗三百首/宋词三百首/水墨唐诗 + 课本句 + 名家 + 搜索知名度 + 句长；
- 课本句仍只从 `poem-lines.json` 迁移，`tag=必学`；候选默认 `tag=''`，
  只有和已选课本句完全相同的才在 UI 标「必学」；
- 候选只供编辑选，不自动进 `quote` 表；诗文本身公版，但 `chinese-poetry`
  的整理/知名度数据仅作排序参考。

## 质检 / 风险（v1.4.3）

工作台右上角「质检」打开风险面板；风险在 `risk` 表，按版本维护：

```bash
node tools/seed-risks.mjs --check
node tools/seed-risks.mjs   # 幂等写入，同 char/field/reason 不重复
```

- v1.4.3 共 **1,311** 条：高 **857**、中 **454**；内容 552、字形 759；
- 内容：`NO_SOURCE`（无源/占位，高）、`TRAD_CLAIM`（称繁体/异体，高）、
  `GENERIC`（泛化释义，中）、`DUP_GLOSS`（重复简释，中）；
- 字形：`REGION_CLASS` / `REGION_GLYPH` / `TW_ONLY`（高）、
  `TRAD_VARIANT` / `REGION_PARTIAL` / `CN_ONLY`（中）；
- `reviewed` 或 `N/A` **不会自动关闭风险**；高风险可带风险发布，签字可逐条
  或版本级（`release_signoff` 表，绑定 HAP/app/APK 哈希）；
- 签字只记录已知风险，不修改内容/字形的审校状态；
- 目标版本 `v1.4.4`，后续可按版本重新开风险。

### 1.4.3 版本签字

- 签字人：`songwupei`；时间：2026-11-27；
- 范围：内容高风险 322、draft 6,072、中风险 454；字形高风险 535 按
  「字形 auto 可接受」政策纳入；
- 绑定：HAP `4a800454…` / app `1c7689d…` / APK `5da88634…`；
- 逐条风险仍为 `open`，留给 1.4.4；
- 完整文件：`releases/1.4.3/RELEASE-SIGNOFF.md`、`.json`。

## 导出 App JSON（P1）

```bash
node tools/export-lexicon.mjs --check   # 只统计
node tools/export-lexicon.mjs           # 写 tools/.cache/lexicon/export/
node tools/export-lexicon.mjs --write-raw  # 直接写 rawfile/lexicon/
```

- `all.json`：9,574 字按 `chars` 对齐；只输出 `reviewed/draft` 的意思和组词，
  `na/pending` 为空；`draft=true` 表示还不是正式全量；
- `poem-lines.json`：从 `quote` 表按字分组，`poemId=db-<id>`；课本句仍带 `tag=必学`；
- 当前导出：意思 reviewed 3,502、组词 reviewed 3,500、名句 1,285 字/2,062 句
  （含用户新增的鼙/鼗）；
- `--write-raw` 会覆盖 `poem-lines.json`（tracked），`all.json` 是生成物（ignored）；
- 写完跑 `node tools/verify-data.mjs`，再 `tools/build-and-sign.sh`（签名）或
  `--unsigned`；当前签名 HAP 已构建成功，设备未连接。

`lexicon-review.mjs` 是旧的 TSV 单栏审核工具，已不推荐使用。

> 注意：DB 是主数据后，不要再通过旧工具改 `beyond-level1.tsv`；旧 TSV 只作
> 建库导入/导出。P0 还没做 App JSON 导出，App 仍读旧的 `all.json`/`poem-lines.json`。

## 全字字义工作单（9,574，进行中）

目标：默认档 9,574 = 一级 3,500 + 工作单 6,074。只补「简释」，不补组词；
167 个 Unihan 无定义的字最终标「暂无简释」。

| 文件 | 说明 |
|---|---|
| `beyond-level1.tsv` | 6,074 行工作单；列 `char / pinyin / gloss / reviewed / source` |
| `tools/lexicon-plan.mjs` | 生成/合并工作单；保留已填 `gloss`/`reviewed`；`--check` 只校验 |
| `tools/.cache/lexicon/beyond-level1-reference.tsv` | Unihan kDefinition 英文参考，不进仓库/包 |

```bash
node tools/lexicon-plan.mjs --check   # 校验 9,574 口径、长度、本字
node tools/lexicon-plan.mjs           # 重建工作单（已填内容不丢）
```

- `source=unihan`：有 Unihan 英文义项可作语义锚；`source=ref`：参考 10-dicts/新华后
  自己改写的草稿；`source=none`：无定义/占位；
- `reviewed=0` 草稿，`1` 才进发布包；
- 简释仍是原创中文，Unihan 只用于核对义项，不直接把英文句子机翻进包；
- 2026-11-26 全量 6,074 条已填完（含 167 条「生僻字，暂时没有简释」），
  生成 `all.json` 9,574 条、`draft=true`；新字全部 `reviewed=0`，待人工审校；
- 生成 `all.json`：`node tools/build-lexicon-all.mjs --allow-unreviewed` 预览，
  正式构建去掉 `--allow-unreviewed`（只收 `reviewed=1`）；`all.json` 是生成物，
  不进仓库（`.gitignore`），发布前由构建脚本生成；
- `LexiconLoader` 优先读 `lexicon/all.json`，读不到回退 `lexicon/level1.json`。

## 审核界面（HTML）

```bash
node tools/lexicon-review.mjs
# 打开 http://127.0.0.1:8787
```

- 「确认无误」写 `reviewed=1`；「保存改正」只改 `gloss`；「存疑」只记备注、不确认；
- 参考词典下方会抽 1–3 条「参考建议」，可一键填入草稿；它只是头脑风暴材料，
  必须改写。直接保存参考原句/建议会被服务端拒绝（按标点归一化比对）；
- 每次保存直接原子写回 `beyond-level1.tsv`，并在
  `tools/.cache/lexicon/` 留 `.bak-时间戳` 备份；
- 备注在 `tools/.cache/lexicon/review-notes.json`，不进仓库/包；
- 端口被占用时：`PORT=8788 node tools/lexicon-review.mjs`。

### 本地参考词典（只核对，不发布）

审核页会尝试读取本机这两套参考词典，在详情页并排显示：

- `~/NutstoreFiles/8-MyData/ChineseToken/chinese-xinhua/data/word.json`（14,810 字，
  覆盖默认档 4,025 字；其中 111 个无源字可查）；
- `.../dict_mini_20260929/dict_mini_2019_20260929_simplified_pinyin_readable.json`
  （4,159 个繁体字，覆盖 743 字）。

可用 `LEXICON_REF_WORD` / `LEXICON_REF_MINI` 换路径；找不到就跳过。

### 10-dicts 多源库（只读，推荐）

`/home/songwp/NutstoreFiles/Knowledge/HANZI/10-dicts/02-db/dicts.db`
（SQLite，715,316 条、19,848 字；`source` 分栏，不合并原文）。

审核页按字实时查 `/api/ref?char=亨&pinyin=hēng`，显示：

- `moe-concised` 教育部·簡編本（短、现代，优先）
- `moe-revised` 教育部·重編本（全，带古例）
- `xinhua-zi` 新华字典·汉字
- `moe-mini` 教育部·小字典（注音混排）
- `cedict` CC-CEDICT（英文）

覆盖率：**5,990 / 6,074**（含 CEDICT）；纯中文源 **5,902**；167 个无源字中
**128** 个能查到。按字的常用拼音优先选义项（避免把「亨 hēng」解释成「煮 pēng」），
并抽 1–3 条短建议填草稿。可用 `LEXICON_DICTS_DB` 换路径。

**许可**：教育部六源 CC BY-ND、CC-CEDICT BY-SA、新华 MIT（正文来源另算）。
本机只读核对，原文不改、不复制、不进仓库/包；最终简释必须自己写。

**许可边界**：`chinese-xinhua` 仓库是 MIT，但数据是字典站整理/抓取，版权状态不适合随包；
`dict_mini` 也没有明确再分发许可。它们只放在本机 `tools/.cache` 或 Nutstore 里作核对，
**不复制原句、不改写原句、不进仓库、不进安装包**。参考释义只用来确认义项，最终简释仍自己写。

## 批量流程

每批 100 字，共 35 批；每批审查脚本标记的条目，再随机抽 20%；每 5 批提交一次。

```bash
# 参考词典只读放在仓库外，用环境变量或 --ref 指定
export LEXICON_REF=/path/to/reference.json

node tools/lexicon-batch.mjs status
node tools/lexicon-batch.mjs next --size 100
# 填 tools/.cache/lexicon/batch-NNN.tsv 的 gloss / words

node tools/lexicon-batch.mjs review tools/.cache/lexicon/batch-NNN.tsv
# 按 batch-NNN.review.md 核对「必审」和「抽检」

node tools/lexicon-batch.mjs approve tools/.cache/lexicon/batch-NNN.tsv
```

- `next` 会生成草稿、参考表和候选词；已出现在 `level1.tsv` 或任一
  `batch-*.tsv` 里的字不会重复抽取。
- `review` 的标记：`NO_REF`、`PINYIN_CONFLICT`、`PINYIN_TONE`、`MULTI`、
  `HAS_CHAR`、`LONG_MATCH`、`FEW_WORDS`、`EMPTY` 为必审；`SAMPLE` 为 20% 抽检。
- `approve` 校验后并入 `level1.tsv`，并把本批 `reviewed` 置 1；
  `merge` 只并入、不改 `reviewed`。
- jieba 词频词典（MIT）放在 `tools/.cache/py/jieba/dict.txt`。缺失时组词只能靠
  参考例句，`next` 会提示；安装示例：
  `python3 -m pip install --target tools/.cache/py --no-deps jieba`。

## 名句关联

`tools/poem-lines.mjs` 从一年级诵读本 `book.json` 里取名句，按字选 1–2 句，
生成 `rawfile/lexicon/poem-lines.json`（约 290KB，覆盖约 1,280 个一级字）。

```bash
node tools/poem-lines.mjs --book /path/to/books/grade-01/book.json
node tools/poem-lines.mjs --book ... --check   # 只报覆盖率/校验，不写文件
```

规则：

- 只取 `lines`、`title`、`author`、`dynasty`；不取校名、卷首语、注释、插图。
- 短句整句保留；超过 16 个汉字的句子拆成 3–9 字的小句。
- 优先课本单元、名句、五/七言；每字最多两句，优先取自不同诗篇；
  凑不够两句时，同一首可以再取一句。
- 毛泽东诗词等教材篇目正常收录；`元日` 保留通行文本校订。
- `了`、`子` 的简释讲轻声/后缀，诗句里多是另一读音，默认跳过；
  加 `--include-risk` 可强制收入。
- 名句以古典诗词/古文为主，也包含教材中的现代作品；个别字在名句中的读音可能
  不同于简释的常用读音，详情页的「名句」卡只作诵读示例。

## 发布构建

1. `node tools/build-lexicon.mjs --check --ref "$LEXICON_REF" --strict-overlap`
   做全量检查：字数、读音、词是否含本字、重复、释义长度、是否用了本字，
   以及与参考释义连续 8 字以上的重合；只检查，不写文件；
2. `node tools/build-lexicon.mjs`：只把 `reviewed=1` 的条目写成
   `entry/src/main/resources/rawfile/lexicon/level1.json`；
   未收满 3,500 条时 `draft=true`，`tools/build-release.sh` 会拒绝出包；
3. 详情页读这个 JSON；没有条目的字不显示「意思」卡。

## 语气基准（以样例为准）

- 说人话，不写「本义」「指事」「引申为」；
- 一句能读完，不堆义项；多义字最多带一个「也指……」；
- 不写文言例句，不引《说文》《诗经》；
- 虚词用「放在……后面/末尾，表示……」的句式。

## 全量字义种子（2026-12-03）

`all-70226.json.gz` 是 `rawfile/lexicon/all.json` 的 gzip 快照（70,226 条，
约 1.3MB）。`all.json` 本身 gitignore，换机/切分支容易丢；构建脚本会先跑：

```bash
node tools/prepare-lexicon.mjs
```

缺 `all.json` 就从种子展开；条数不是 70,226 会直接失败，避免再打出
「骉没有字义」的包。
