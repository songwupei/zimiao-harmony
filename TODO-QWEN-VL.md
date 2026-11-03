# TODO：内网继续补 GF 0012 覆盖率（Qwen-VL 辅助）

> 目的：把《GB13000.1字符集汉字部首归部规范》（GF 0012-2009）的 20,902 字归部表
> 补到默认 9,574 字尽可能高的覆盖率。Qwen-VL 已并入 **2,108 条**
> （1,505 条提案 + 603 条复核图批准），当前发布数据默认覆盖
> **7,196/9,574（75.2%）**，剩余 **2,378 字**回退康熙部（含 43 个 GF 范围外）；
> 15 条复核条目部首非法待人工（`gf0012-vl-review-skipped.tsv`）。
> **1.1.1 继续暂缓：不出包、不上传、不提交**，等覆盖率复核和你的确认。

---

## 0. 2026-11-02 实测更新（先看这节，部分覆盖下面的旧假设）

### 0.1 源与端点

- PDF 内嵌扫描件只有 **150 dpi**（正文页 966×724，附录页 965×1445）；300dpi
  页图已是 2× 上采样。另一个 GitHub 镜像 PDF 内嵌图完全一样；MOE 官网和
  结构化 GF 0012 数据都没拿到。**150dpi 是当前 OCR 精度的硬上限。**
- 内网端点 `http://172.16.10.34:8000/v1`，模型 `qwen3-vl-32b`，单请求
  0.2–0.6s。2026-11-02 11:14 左右服务变为 connection refused（主机能 ping
  通），全扫暂停在 412 格；恢复后 1 并发从断点续跑。
- **上传图压缩**：默认 **256px 长边 JPEG q85**（约 2–4KB，base64 3–5KB），
  旧的 448px PNG 是 14–27KB；后者被认为是 vLLM 崩溃的诱因之一。可用
  `QWEN_IMAGE_LONG_EDGE` / `QWEN_JPEG_QUALITY` 覆盖。旧试点结果保留在
  `qwen-vl-cells-pilot.tsv`（448px PNG），新全扫重跑 `qwen-vl-cells.tsv`。

### 0.2 正文表 high 不能当校准金标

5 格随机校准暴露了流水线标签错误：

| 流水线 | 格子实际印刷字 | 说明 |
|---|---|---|
| 钙（金） | 鈣 | 简繁异体被归一成 钙 |
| 驭（马） | 駅 | 流水线/附录 OCR 都错 |
| 樸（禾） | 横 | 部/行边界错，格子在木部 |
| 臁（香） | 馥 | 标签与格子不匹配 |

用 32 条人工金标反查：24 个字在正文表里，**5 个的部与金标不一致**
（意/电/宋/危/载，含 3 个 high）。候选表按正文表的部生成，部错时真字
不在候选里，VL 会被带偏。**正文表 high 只能当初筛，不能当验收金标。**

### 0.3 附录定位已跑通（列优先 + LNDS）

- 附录 A 确认是**列优先**排序：页 128 按 (page,col,row) 读到的 175 个模型
  字里，最长非降子序列 **125 个（71%）**；按行优先只有 21%。
- 全附录网格 20,956 格。用 OCR/VL 字做锚点、LNDS 取单调骨架：
  - OCR 锚点取 score≥0.5：骨架 2,422，候选中位 **7**、p90 32；
  - 页 128（试点 VL 锚点密）：候选中位 **2**、最大 16；
  - 4,368/4,443 个默认回退字有预测格；每字取最优格只需 **1,574 个格**，
    候选中位 4、p90 22、1,396 格 ≤20。
- 人工金标抽查：元/六/仌 的候选表都包含真字（六 的格子候选 =
  `宀 卞 六 文`）；已定位的人工金标格候选命中 11/11。

### 0.4 新流程（替代旧的“正文候选选择”主路径）

1. **全附录 JSON 扫描**（1 并发）：每格读 `字（部首）`，只把部首和字当
   锚点/旁证，不直接发布。
2. **定位索引**：列优先 + LNDS 骨架 → 每格小候选（≤20 为主）。
3. **小候选跑批**：每个目标字取最优预测格（1,574 格），让 VL 在候选里选；
   大候选格等全扫加密骨架后重跑。
4. **合并门禁**：vl-high = 模型选中目标字/异体 + 该格部首归一化合法 +
   OCR/正文表至少一路旁证；归部变化（旧部 ≠ 印刷部）一律人工复核。
5. 只写 `gf0012-vl-proposal.tsv` / `gf0012-vl-review.tsv`，人工确认后再动
   `gf0012-manual.tsv`；1.1.1 仍不出包、不上传。

### 0.5 新增脚本与中间产物

| 路径 | 用途 |
|---|---|
| `tools/ocr/gf0012_appendix_boxes.py` | 附录格 bbox / 全网格（`--grid`） |
| `tools/ocr/gf0012_appendix_index.py` | 列优先序列 + LNDS + 小候选 + 目标预测 |
| `tools/ocr/gf0012_vl.py` | Qwen 调用、正文/附录校准、批量跑（支持 `--out` / 候选列） |
| `tools/ocr/gf0012_vl_merge.py` | 多路证据合并 → proposal / review |
| `tools/data/radicals/qwen-vl-calibration.md` | 正文 high 校准（已证明标签不可靠） |
| `tools/data/radicals/qwen-vl-appendix-calibration.md` | 附录人工金标校准 |
| `tools/.cache/gf0012/raw/appendix-grid.tsv` | 20,956 格 |
| `tools/.cache/gf0012/main-raw/qwen-vl-cells.tsv` | 全扫逐格 JSON 结果（可续跑） |
| `tools/.cache/gf0012/main-raw/qwen-vl-candidates.tsv` | 小候选跑批结果 |
| `tools/.cache/gf0012/main-raw/appendix-index.tsv` | 每格候选/区间 |
| `tools/.cache/gf0012/main-raw/appendix-target-cells.tsv` | 目标字 → 预测格 |
| `tools/.cache/gf0012/unihan-variants.json` | 异体归一（Unihan 16.0，工具缓存） |

### 0.6 端点恢复后的命令

```bash
cd /home/songwp/harmony/apps/zimiao/source
# 1) 全附录 JSON 扫（20,956 格，约 2–4 小时，1 并发，可断点续跑）
#    图默认 256px JPEG q85；连续失败 10 次自动停，失败的格下次重试。
uv run --python 3.12 tools/ocr/gf0012_vl.py run \
  --targets /tmp/gf-full-targets.tsv \
  --out tools/.cache/gf0012/main-raw/qwen-vl-cells.tsv \
  --concurrency 1 --max-failures 10
# 2) 全扫后重建索引（会生成 appendix-runner.tsv：每字最优格，按格去重）
uv run --python 3.12 tools/ocr/gf0012_appendix_index.py --pages 128-236
# 3) 小候选跑批（1,500 格左右，约 10–15 分钟，1 并发）
uv run --python 3.12 tools/ocr/gf0012_vl.py run \
  --targets tools/.cache/gf0012/main-raw/appendix-runner.tsv \
  --out tools/.cache/gf0012/main-raw/qwen-vl-candidates.tsv \
  --concurrency 1 --max-failures 10
# 4) 合并 proposal / review
uv run --python 3.12 tools/ocr/gf0012_vl_merge.py
```

### 0.7 已接入（2026-11-03）

- 全扫 20,956 格 / 0 错误；骨架 5,899；候选中位 **3** / p90 **9**；
  4,193/4,443 个默认回退字有预测格；每字最优格 2,829 个。
- 小候选 2,829 格；11 条人工金标 **11/11**；48 格人工目检 **48/48**
  （24 high + 24 medium-hard）。
- 1,505 条提案 + 603 条复核图批准，共 **2,108 条**并入 `gf0012.tsv`
  （vl-high 1,264 / vl-medium 844）；默认覆盖 5,088 → **7,196（75.2%）**；
  `extract-meta` / `extract-dict` / `verify-data` 全部通过
  （Node 20 需 `npx tsx tools/verify-data.mjs`）。
- 618 条冲突/归部变化复核图（`tools/.cache/gf0012/review-vl/`）已全部人工
  同意：603 条部首合法并入，15 条部首非法留在
  `gf0012-vl-review-skipped.tsv` 待人工。
- 2,070 条无模型命中已对“次优预测格”跑过 692 格：找回 65 条，但新增
  44 冲突 + 22 归部变化，提案净 1,505 → 1,504；保留第一轮 1,505 的已 verify
  版本，次优结果存档 `tools/.cache/gf0012/main-raw/qwen-vl-candidates-pass2.tsv`。
- 原始 OCR 重抽已完成（231 页，`raw/cells.jsonl` 已按附录 127–236 页 21,198 格
  写回缓存）。**全量 build 沙盒对比结论：不采用新 OCR 重建**——附录-only 输入
  发布覆盖 8,089/6,587，低于当前 8,101/6,593；丢失 119、新增 107，且 刿/歼
  被误改为山部。细节见 `gf0012-rebuild-analysis.md`。
  `apply-vl-proposals.mjs` 是本次实际合并路径；`build-gf0012-table.mjs` 的
  proposal 接入保留，等下一次受控全量重建再用。

---

## 0-旧. 先看结论：VL 应该用在哪

不要把所有格子丢给 VL 自由 OCR。最稳的是三件事：

1. **候选约束识别（主力）**：每个难格先由现有管线给出 20–200 个候选字，
   让 Qwen-VL 只做“从候选里选一个 / 都不像就 NONE”。候选表兜住幻觉。
2. **附录 A 的 `字（部首）` 读取**：每格输出 `{"char":"…","radical":"…"}`；
   部首是 201 主部首 + 99 附形的闭集，可以硬校验；字再与正文表同形互认交叉。
3. **只打难点**：正文 low 约 2,100 格 + 默认仍缺 4,486 字对应格 + 附录低分格，
   合计约 6,000–10,000 格。全量 41,000 格没必要，速度也扛不住。

VL 的输出必须经过现有置信度门禁和交叉校验；**没有通过校验的 VL 结果不写进发布数据**。

---

## 1. 当前状态（2026-11-02 检查点）

### 1.1 已完成的提取

- 正文表（PDF 6–126 页）：**20,375 个字格，201 部连续**；整页 OCR 漏的
  106/160/164/173 部已用版面部标题位置补洞。
- 字形 Chamfer 匹配：20,375 格，去重 7,912 字；`gf0012-main.tsv`
  high 3,841 / medium 1,960 / low 2,111。
- 正文格 ↔ 附录同形格互认：**10,984 对唯一配对**（同扫描 Chamfer，复杂字比字体渲染稳）；
  附录「只裁字」重认 21,077 格（18,665 格有字）。
- 附录 A 高层结果 + 正文表 high/medium 已并入 `gf0012.tsv`；
  `meta.json` / `dict.json` / 扩展包重生成，`verify-data` **全部断言通过**。

### 1.2 当前覆盖率（发布口径，已过置信度门禁）

| 范围 | GF 0012 覆盖 | 回退康熙 |
|---|---|---|
| 基本区 20,902 | **8,704（41.6%）** | 12,198 |
| 默认 9,574（有分笔） | **7,196（75.2%）** | 2,378（含 43 个 GF 范围外） |

### 1.3 数据文件

提交物（`tools/data/radicals/`）：

| 文件 | 说明 |
|---|---|
| `gf0012.tsv` | **最终归部表**，20,902 行；confidence = high / medium / main-high / main-medium / verified / vl-high / vl-medium / conflict / proxymismatch / strokemismatch / missing |
| `gf0012-vl-proposal.tsv` | Qwen-VL 增补提案 1,505 条（661 vl-high / 844 vl-medium）；`apply-vl-proposals.mjs` 与 build 的输入 |
| `gf0012-vl-review.tsv` | VL 复核队列 2,688 条（无模型命中 2,070 / 冲突 357 / 归部变化 261） |
| `gf0012-vl-review-priority.tsv` | 618 条优先复核（冲突 + 归部变化），供复核图用 |
| `gf0012-vl-approved.tsv` | 复核图人工同意的 603 条（按 vl-high 并入） |
| `gf0012-vl-review-skipped.tsv` | 15 条部首不在 GF0011 闭集、待人工 |
| `gf0012-vl-audit.md` | 48 格目检 + 11 条人工金标候选测试记录 |
| `gf0012-main.tsv` | 正文表每字一条（含 crossScore / appChar / appScore / fontChar / slow 交叉字段） |
| `gf0012-main-report.md` | low / 多部冲突复核清单 |
| `gf0012-ocr.tsv` | 附录 A 逐格 OCR 归一化中间表 |
| `gf0012-diff.md` | 与旧康熙部的差异 |
| `gf0012-form-review.tsv` | 归部变化、待确认显示附形 |
| `gf0012-default-review.tsv` | 默认 9,574 字待复核清单 |
| `gf0012-missing-default.tsv` | 默认字里仍未归部的清单 |
| `gf0012-manual.tsv` | 人工核定 32 条（优先级最高，标 verified） |
| `gf0012-form-overrides.tsv` | 显示附形人工覆盖（兔→⺈ 等） |
| `gf0012-provenance.json` | 来源、校验和、统计 |
| `cnchar-stroke-order.tsv` | cnchar-order（MIT）笔画名归一化 key，6,939 字 |
| `gf0011-groups.json` | GF 0011 201 主部首 + 附形 |

中间数据（**不进 git，内网继续前必须一起带走**）：

```
tools/.cache/gf0012/
  source/gf0012.pdf                 # 官方 PDF（SHA-256 见 README）
  mainpages/pNNN.png                # 正文表 300dpi 页图
  pages/pNNN.png                    # 附录 A 页图
  raw/pages/pNNN.jsonl              # 附录逐格 OCR
  raw/appendix-chars.tsv            # 附录「只裁字」重认
  main-raw/layout/pNNN.jsonl        # 正文表逐页字格
  main-raw/layout-heads/pNNN.jsonl  # 正文表笔画标题
  main-raw/layout-cells.jsonl       # 正文表全部字格（20,375）
  main-raw/relabel-cells.jsonl      # 重标部号/笔画组后的字格
  main-raw/main-match2.tsv          # 字形 Chamfer 逐格结果
  main-raw/main-cross.tsv           # 正文格↔附录同形格互认
  main-raw/main-slow.tsv            # 6–42 页逐格慢 OCR（交叉校验用）
  main-raw/main-chamfer-templates.npz  # 20,933 字的 64×64 渲染模板缓存
  stroke-order.tsv                  # hanzi-writer 中轴推的笔画 key（兜底）
tools/.cache/cnchar-order/cnchar.order.min.js   # cnchar-order 3.2.6（MIT）
```

另需本机字体（Chamfer 渲染用；缓存已含模板时可只带 npz）：
`~/.fonts/office/wps-office/FZSSK.TTF`、`FZSongS_20100603.TTF`。

### 1.4 复现命令

```bash
# 重新生成每字一条 + 最终表 + app 数据 + 校验
node tools/build-gf0012-main.mjs
node tools/build-gf0012-table.mjs --allow-missing-default
node tools/extract-meta.mjs
node tools/extract-dict.mjs
node tools/verify-data.mjs
```

完整重抽取（页图/OCR 已缓存则跳过）：

```bash
uv run --python 3.12 tools/ocr/gf0012_main_layout.py --pages 6-126
uv run --python 3.12 tools/ocr/gf0012_main_extract.py --pages 6-126   # 整页 OCR 部号
uv run --python 3.12 tools/ocr/gf0012_main_relabel.py
uv run --python 3.12 tools/ocr/gf0012_main_match2.py --cells tools/.cache/gf0012/main-raw/relabel-cells.jsonl
uv run --python 3.12 tools/ocr/gf0012_main_cross.py
node tools/build-gf0012-main.mjs
```

---

## 2. Qwen-VL 接入：需要你提供的接口信息

请先补齐下面几项（写在文末“环境记录”里）：

- [ ] 内网地址/端口，例如 `http://10.x.x.x:8000`；
- [ ] 接口类型：OpenAI 兼容 `/v1/chat/completions`（vLLM / SGLang）、Ollama，还是其它；
- [ ] 模型名与规模：Qwen2.5-VL-7B / 72B / Qwen3-VL？是否量化；
- [ ] 图片传法：base64 data URL 还是可访问 URL；单请求最大图片边长；
- [ ] 并发数、单请求超时、是否支持 `temperature=0` / `max_tokens`；
- [ ] 是否允许我在本机 shell 直接 `curl` 做连通性和样张测试。

**连通性样张**（第一件事）：拿一张已知字裁剪（兔、協、桌、鳪、鼑）发过去，
看返回是否只输出一个汉字；确认模型确实能看图，不是纯文本模型。

---

## 3. 校准集与验收线（先校准，再放开）

### 3.1 校准样本

| 来源 | 数量 | 用途 |
|---|---|---|
| `gf0012-manual.tsv` | 32 | 人工核定，金标 |
| `tools/verify-data.mjs` 里的 GOLD | 19 | 兔/免/争/化/元/都 等 |
| 管线 high 置信、且 Appendix/同形互认一致的格 | 200 | 随机分层：简单/复杂/冷僻各若干 |
| 附录 A 已确认 high 的 `字（部首）` 格 | 100 | 测 char+radical 联合读取 |

### 3.2 三种提示词都要测

1. **自由识别**：只给裁剪图，要求“只输出一个汉字，看不清输出 NONE”。
2. **候选选择**：给该格所属部和候选字表，要求“只输出候选中的一个，或 NONE”。
3. **候选 + 同形互认 + 部首交叉**：候选表由现有管线生成，VL 只做选择；
   附录格额外要求输出括号部首。

### 3.3 验收线（达不到就不接入发布数据）

- 候选选择 top-1 准确率 **≥ 95%**（校准集）；
- 自由识别 **≥ 85%**，且非 NONE 输出必须能在基本区字表里查到；
- 附录 `radical` 归一化后 **≥ 98%** 落在 201 主部首 + 附形闭集；
- 附录 char 与正文表同形互认的字一致率 **≥ 90%**；
- 单卡吞吐 ≥ 2 格/秒（可并发），否则优先缩小到默认缺失的 4,486 字。

校准结果写 `qwen-vl-calibration.md`：模型名、提示词版本、分层准确率、延迟、失败样例。

---

## 4. 提示词模板（可直接改）

### 4.1 正文表格子：候选选择

```text
你在校对《GF 0012-2009》正文归部表的扫描件字格。图中是一个汉字（单字）。
它属于第 {num} 部「{main}」。
候选字（已按字形相似度排序）：{candidates，空格分隔}
只输出图中字对应的候选字（一个汉字）；如果图中字不在候选里，输出 NONE。
不要解释，不要标点。
```

### 4.2 正文表格子：自由识别（候选全不中时兜底）

```text
这是扫描件中的一个汉字单字格（可能是冷僻字或异体字）。
只输出这个汉字；看不清输出 NONE。不要解释。
```

### 4.3 附录 A：字 + 括号部首

```text
这是《GB13000.1字符集汉字部首归部表》附录 A 的一格，格式是“字（部首）”。
请只输出 JSON：{"char":"…","radical":"…"}
char 是括号前的字，radical 是括号里的部首；不要输出其它内容。
```

### 4.4 请求参数建议

- `temperature: 0`，`max_tokens: 24`（JSON 提示给 48）；
- 图片：原图裁剪，四周留 10px 白边，长边放大到 224–448px（看清即可，别过大）；
- 并发 4–8，失败重试 2 次，超时 30s；
- 每格记录：`page/col/y/num/main`、`vlChar`、`vlRadical`、`raw`、`latency`、`model`。

---

## 5. 难点格清单怎么生成

```bash
# 1) 默认 9,574 字里仍回退康熙的（优先跑这批）
uv run --python 3.12 python - <<'PY'
import json
meta = json.load(open('entry/src/main/resources/rawfile/strokes/meta.json'))
default = set(meta['chars'])
rows = [l.split('\t') for l in
        open('tools/data/radicals/gf0012.tsv', encoding='utf-8').read().splitlines()[1:]]
# 列：char main form page confidence oldRadical oldMain changed
missing = [r[0] for r in rows if len(r) > 4 and r[4] == 'missing' and r[0] in default]
open('tools/.cache/gf0012/vl-targets-default.txt', 'w').write('\n'.join(missing) + '\n')
print('default missing', len(missing))
PY

# 2) 正文表 low 置信字
awk -F'\t' 'NR>1 && $7=="low" {print $1}' tools/data/radicals/gf0012-main.tsv \
  > tools/.cache/gf0012/vl-targets-low.txt

# 3) 目标格怎么关联：
#    - 正文 low 字：gf0012-main.tsv 里 confidence=low 的行带 page/num/bbox，直接是目标格；
#    - 默认缺失字：gf0012-missing-default.tsv 有字；它的附录格用 raw/pages 的 char 匹配，
#      或 main-cross.tsv 里 appChar 等于该字的行（appPage/appRow/appCol 即附录格）。
```

实际发给 VL 的是**格子**：
- 正文格：`gf0012-main.tsv` 里 low 行的 `page + bbox`；
- 附录格：`raw/pages/pNNN.jsonl` 里 `char` 在目标清单的 bbox；
- 同形互认已配好的：`main-cross.tsv` 的 `appPage/appRow/appCol`。

实际发给 VL 的是**格子**：优先 `main-raw/relabel-cells.jsonl` 里 `num/main` 属于目标字部的格，
以及 `raw/pages/pNNN.jsonl` 里 `char` 在目标清单的附录格。

---

## 6. VL 结果如何并入（不要把 VL 当唯一来源）

新建 `tools/.cache/gf0012/main-raw/qwen-vl-cells.tsv`，每格一行：

```
page  col  y  num  main  vlChar  vlRadical  candidateHit  raw  model  latency
```

并入 `build-gf0012-main.mjs` 时按下面的优先级：

1. **VL 候选命中 + 部首/旧部/同形互认至少一项一致** → `vl-high`；
2. **VL 候选命中、但只有 VL 自己支持** → `vl-medium`；
3. **VL 自由识别、候选未命中** → 不进发布数据，只写复核清单；
4. **VL 输出 NONE / 非法字 / 部首不在闭集** → 回退现有 font/cross 结果。

`gf0012.tsv` 的 confidence 增加 `vl-high` / `vl-medium`；`extract-meta.mjs` /
`extract-dict.mjs` 的 `loadGf0012` 门禁里 **不要**把这两个值排除；`verify-data`
加对应断言。仍保留：
- `main` 必须在 201 主部首里；
- `form` 必须能归一到 `main`；
- 兔/免/争/化/元/充/克/六/冬/军/去/意/居/电/彬/赣/闻/颖/都 金标不变；
- 扩展 A/B 区继续用 Unihan，不混入 GF 0012。

---

## 7. 不依赖 VL 的并行补覆盖工作（建议同时做）

### 7.1 候选集收紧（`gf0012_section_align.py`）

当前第 176 部（金）936 格、候选 1,473，对齐 303；候选里混入了康熙旧部里
**已改归别部**的字。下一步：

- 候选 = `appMain == M`（**附录全部置信度**的印刷部首，不只 high/verified/medium）
  ∪ `oldMain == M` 且附录没有改判的字
  ∪ 同形互认的 `appChar`
  ∪ 字形 margin ≥ 0.4 的 top-1；
- DP 的 gap 现在是 −0.8，候选比字格多时会把事件提前/推后；按部先跑
  `1（一）30（艹）64（木）77（水）176（金）` 五个大部，人工抽 20 格看准确率，
  再调 gap（建议先试 −0.1 / −0.3）；
- 笔画组区间（layout 的 `stroke`/`strokeMax`）已是硬约束 −2.0，保留；
- 跑全部 201 部后，输出 `section-align.tsv`，与 `main-cross.tsv`、`main-match2.tsv`
  三路投票；任何两路一致才算 medium，三路一致才算 high。

### 7.2 附录笔画序定位

cnchar-order 的 6,939 字笔画 key 已落 `cnchar-stroke-order.tsv`。
剩余字用 hanzi-writer 中轴兜底（`stroke-order.tsv`，9,531 字）。
如果要做附录 A 的全局定位，先确认附录的**阅读顺序**（行优先/列优先）——
用已确认字（一、二、丁、十、七、金、水）的 rank 拟合，再看是否单调。
不确定就先不做，避免把附录整体错位。

### 7.3 人工复核

`gf0012-main-report.md` + `gf0012-default-review.tsv` 的 low/多部冲突，
可用现有 `tools/ocr/gf0012_review_sheet.py` 拼图复核：

```bash
uv run --python 3.12 tools/ocr/gf0012_review_sheet.py \
  --review tools/data/radicals/gf0012-default-review.tsv \
  --out tools/.cache/gf0012/review --per-sheet 40
```

确认后写 `gf0012-manual.tsv`（char main form note，优先级最高）。
VL 校准通过后，人工只复核 VL 与现有管线不一致的格。

---

## 8. 发布门禁（保持不变）

- [ ] `node tools/build-gf0012-table.mjs --allow-missing-default` 无异常；
- [ ] `extract-meta` / `extract-dict` 成功，`verify-data` **全部断言通过**；
- [ ] 兔/免/争/化/元/充/克/六/冬/军/去/意/居/电/彬/赣/闻/颖/都 金标逐条核对；
- [ ] 默认 9,574 字覆盖率、low 清单、VL 新增条目数写进 `gf0012-provenance.json`；
- [ ] **1.1.1 出包/上传仍需你明确确认**；本轮只更新数据，不出包、不上传；
- [ ] `tools/.cache/gf0012/` 中间数据继续保留（PDF、页图、逐页 OCR、模板缓存），
      `tools/data/radicals/` 的最终表和报告进仓库。

---

## 9. 环境记录（内网填）

```text
VL endpoint:
API 类型:
模型名/规模:
图片传法:
并发/超时:
GPU:
本机 Python/uv 版本:
是否已复制 tools/.cache/gf0012/:
是否已复制 tools/.cache/cnchar-order/:
字体（FZSSK/FZSong）:
备注:
```

---

## 10. 给内网同事的一句话版本

> 先用 `gf0012-main-report.md` 的 low 清单和 `gf0012-missing-default.tsv` 生成 VL 目标格；
> 用候选约束提示让 Qwen-VL 只做选择题；先在学校准集上验收（候选 top-1 ≥95%），
> 通过后再跑 6,000–10,000 个难点格；VL 结果必须过“候选命中 + 部首/旧部/同形互认”
> 至少一项才标 `vl-high`，否则回退现有结果。数据仍走 `build-gf0012-*` → `verify-data`，
> 1.1.1 暂缓，等覆盖率复核和发布确认。
