# App 接入说明（下一轮，不改代码）

- 日期：2026-11-15
- 状态：只写规格，**本轮未改 App**
- 主数据源：`05-data/db/hanzi.db`（简体/繁体/异体/两岸分层）
- 派生导出：`05-data/variants-official.json`、`05-data/trad-gloss.json`、
  `05-data/trad-gloss-fallback.tsv`、`05-data/serial-closure.tsv`
- 说明：`05-data/db/README.md`

## 0. 先分清 CN / TW 两层

`hanzi.db` 的 `relation.system` 分 `cn` / `tw` / `unihan`，
`traditional` 表的 `cn_roles` 与 `tw_roles` 分列。App 侧不要先合并再判断，
而要按场景取层：

| 场景 | 取哪层 | 说明 |
|---|---|---|
| 大陆用户「繁體」角标 | `simplified.cn_trad`（`system=cn`） | 如 为→爲 |
| 台湾用户「正體」显示 | `simplified.tw_standard`（`system=tw`） | 如 为→為 |
| 异体筛选 | `simplified.cn_variants` 或 `relation.type=variant` | 如 册→冊 |
| 搜索互通 | `cn_trad ∪ cn_variants ∪ cn_aliases ∪ tw_standard` | 兩岸字形都能命中 |
| 两岸差异提示 | `simplified.conflict_type` | `glyph_diff`/`classification_diff` |
| 繁体释义 | `gloss` 表 | 台湾辞典释义，CC BY-ND |

`conflict_type` 不是错误，是**事实差异**：

- `glyph_diff`：为 爲/為、产 産/產、众 衆/眾、线 綫/線
- `classification_diff`：册（大陆异体 冊 / 台湾正体 冊）、决、内
- `trad_variant_diff`：荐（大陆繁体 薦 / 台湾异体 薦）、厍（厙）
- `tw_shared=1`：简体本身也是台湾标准字（万、后、只），不要当成额外繁体

## 1. 不要直接替换 `variants.json`

现有 `source/entry/src/main/resources/rawfile/strokes/variants.json` 是
Unihan 16.0.0 的 2,604 对，App 的 `VariantLoader.ets`、搜索互通、字型筛选、
「繁」角标都依赖它。

`variants-official.json` 是附件 1 的**三栏重建**，不是同一个东西：

- `trad`：附件 1 繁体列，字形以 PDF 为准（爲、産、衆、僞、綫）
- `variants`：附件 1 异体列（冊、決、況、眾…）
- `aliases`：常见字形（為、產、眾、內）或未验证候选

直接换会丢掉 `為/產/眾/內` 这些用户熟悉的字形，也会把 `冊/決/況` 误当繁体。

## 2. 建议的数据模型

在 App 内建一个索引（概念上）：

```ts
type VariantEntry = {
  standard: string;
  trad: string[];       // 只用于「繁」角标/简繁关系
  variants: string[];   // 异体筛选
  aliases: string[];    // 显示/搜索，不用于角标
};
```

加载 `variants-official.json` 后：

```
byStandard: Map<string, VariantEntry>
searchMap:  Map<string, string>   // 任何 trad/variants/aliases → standard
```

## 3. 各场景用法

| 场景 | 用哪栏 | 说明 |
|---|---|---|
| 详情页「繁體」标注 | `trad` | 只有附件 1 繁体列才打「繁」角标 |
| 详情页「異體」列表 | `variants` | 可标注 `status=auto/review` |
| 搜索互通 | `trad ∪ variants ∪ aliases` | 用户输入 為/産/眾/內 都要能命中 |
| 列表字形筛选 | `trad`（+ 可选 `variants`） | 建议先只做 `trad`，避免异体太多 |
| 繁体字释义 | `trad-gloss.json` | 按字查；没有就回退 |
| 释义回退 | `trad-gloss-fallback.tsv` | 显示规范字释义 + 拼音 + 「暂无繁体释义」 |

## 4. 兼容现有 pairs 的过渡方案

如果暂时不想改 `VariantLoader.ets`，可以生成一份**合并 pairs**：

```
pairs = 官方 trad 对 ∪ (现有 Unihan 对中字形不同的常见写法)
```

规则：

1. 以官方 `trad` 为「繁」关系。
2. 官方 `aliases` 只进搜索表，不进「繁」角标。
3. 现有 `variants.json` 的 2,604 对保留作 fallback；官方数据加载失败时仍可用。

建议新增文件而不是覆盖：

```
rawfile/strokes/variants-official.json
rawfile/strokes/variants-official-pairs.json
rawfile/strokes/trad-gloss.json
```

`VariantLoader` 先读官方文件，读不到再读旧 `variants.json`。

## 5. 推荐迁移步骤

1. 把三个新文件放进 `rawfile/strokes/`，不改旧文件。
2. `VariantLoader` 增加官方文件解析，建 `byStandard` / `searchMap`。
3. 「繁」角标改为查 `trad`，不再查旧 pairs。
4. 搜索补 `aliases`，确保 為/產/眾/內 能命中。
5. 详情页加「異體」区，读 `variants`，`review` 状态可弱化显示。
6. 详情页繁体释义读 `trad-gloss.json`；缺字走 `trad-gloss-fallback.tsv`。
7. 保留旧 `variants.json` 一个版本作回滚。

## 6. 必测用例

| 输入 | 期望 |
|---|---|
| 为 / 爲 / 為 | 都命中「为」；爲 打「繁」，為 不打 |
| 产 / 産 / 產 | 都命中「产」；産 打「繁」，產 不打 |
| 众 / 衆 / 眾 | 都命中「众」；衆 打「繁」，眾 进「異體」 |
| 册 / 冊 | 冊 进「異體」，不打「繁」 |
| 决 / 決 | 決 进「異體」 |
| 内 / 內 | 內 是 alias，不打「繁」 |
| 只 / 祇 / 隻 / 衹 | 祇/隻/衹 都在「只」的繁体/同形/异体关系里 |
| 万 / 萬 | 萬 打「繁」 |
| 钟 / 鐘 / 鍾 / 锺 | 鐘/鍾 打「繁」；锺→鍾 重复条目要能处理 |
| 无释义繁体字 | 显示规范字释义 + 拼音 + 「暂无繁体释义」 |

## 7. 许可

- `trad-gloss.json` 是 CC BY-ND 3.0 TW：App 内需署名
  「教育部《重編國語辭典修訂本》」，不得改写释义文本。
- 官方附件 1 重建数据是事实性转录，不是官方电子版；引用时注明来源。
- Unihan 部分按 Unicode License。
- 详细见 `05-data/README.md`、`06-licenses/DICTIONARY-NOTICE.txt`。

## 8. 字形文件（可选）

- `05-data/external/fonts/edukai-5.1_20251208.ttf`：教育部標準楷書 5.1，
  CC BY-ND 3.0 TW。可随包分发/商用，须署名「中華民國教育部」，
  **不得改作字形文件**（不能子集化、不能改字形）。
- 覆盖：34,994 个繁体/异体字中 13,093 个（37.4%）；Big5E/HKSCS/GBZ
  生僻字和 Ext B 大量缺字，缺字时回退系统字体。
- Noto CJK 未随包；如需要更全字形，另取 Serif/Sans TC OTF（SIL OFL 1.1）。
- App 侧建议：字体放 `rawfile/fonts/`，按 `traditional.charsets` 判断
  当前字是否在字体覆盖内；不在时回退，不要给用户显示方框。
