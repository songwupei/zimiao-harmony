# /// script
# requires-python = ">=3.12,<3.14"
# dependencies = []
# ///
"""附录 A 笔画序定位索引：把每格候选压到 ≤20 字。

附录 A 是全局“笔画数 + 笔顺类型”排序的检字表，阅读顺序为**列优先**
（col 0 从上到下，再 col 1；页序递增）。试点页 128 验证：按物理格读取的
175 个模型输出里，最长非降子序列有 125 个（71%）；按行优先只有 21%。

做法：
  1. 把附录格按 (page, col, row) 排成全局序列；
  2. 取有字/有笔画 key 的格做锚点，跑最长非降子序列（LNDS），滤掉 OCR/模型
     读错的锚点，得到单调骨架；
  3. 每个格子的 key 区间 = 相邻两个骨架锚点的 key；候选字 = 默认字里 key
     落在区间内的字（再并上该格的 VL/OCR 字兜底）；
  4. 对默认回退字，找出 key 落在哪些格子的区间里 → 预测格 + 小候选表。

输入：
  tools/.cache/gf0012/raw/appendix-grid.tsv       全部有墨格
  tools/.cache/gf0012/main-raw/qwen-vl-cells.tsv  模型逐格输出（可断点续跑）
  tools/data/radicals/gf0012-ocr.tsv              rapidocr 旧结果（兜底锚点）
  tools/data/radicals/gf0012.tsv                  最终表（目标字/回退状态）
  tools/data/radicals/cnchar-stroke-order.tsv     笔画 key（优先）
  tools/.cache/gf0012/stroke-order.tsv            hanzi-writer 兜底 key
  entry/.../strokes/dict.json                     默认字 hasStrokes/笔画数

输出：
  tools/.cache/gf0012/main-raw/appendix-index.tsv
  tools/.cache/gf0012/main-raw/appendix-targets.tsv
"""
from __future__ import annotations

import argparse
import bisect
import csv
import json
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT / "tools/.cache/gf0012"
GRID = CACHE / "raw/appendix-grid.tsv"
VL = CACHE / "main-raw/qwen-vl-cells.tsv"
OCR = ROOT / "tools/data/radicals/gf0012-ocr.tsv"
FINAL = ROOT / "tools/data/radicals/gf0012.tsv"
CNCHAR = ROOT / "tools/data/radicals/cnchar-stroke-order.tsv"
HW = CACHE / "stroke-order.tsv"
DICT = ROOT / "entry/src/main/resources/rawfile/strokes/dict.json"
OUT_INDEX = CACHE / "main-raw/appendix-index.tsv"
OUT_TARGETS = CACHE / "main-raw/appendix-targets.tsv"
OUT_BEST = CACHE / "main-raw/appendix-best-cells.tsv"
OUT_RUNNER = CACHE / "main-raw/appendix-runner.tsv"

APPENDIX_START, APPENDIX_END = 128, 236
FALLBACK = {"missing", "conflict", "proxymismatch", "strokemismatch"}
WIDE = 50


def read_tsv(path: Path) -> list[dict[str, str]]:
    if not path.exists():
        return []
    lines = path.read_text(encoding="utf-8").splitlines()
    if not lines:
        return []
    head = lines[0].split("\t")
    return [dict(zip(head, line.split("\t"))) for line in lines[1:] if line]


def parse_pages(spec: str) -> set[int]:
    out: set[int] = set()
    for part in spec.split(","):
        if "-" in part:
            a, b = part.split("-", 1)
            out.update(range(int(a), int(b) + 1))
        else:
            out.add(int(part))
    return out


def load_keys() -> dict[str, list[tuple[int, str]]]:
    """char -> 去重后的候选 key 列表（cnchar 在前）。"""
    keys: dict[str, list[tuple[int, str]]] = defaultdict(list)
    for path in (CNCHAR, HW):
        if not path.exists():
            continue
        for line in path.read_text(encoding="utf-8").splitlines()[1:]:
            p = line.split("\t")
            if len(p) < 3:
                continue
            try:
                k = (int(p[1]), p[2])
            except ValueError:
                continue
            if k not in keys[p[0]]:
                keys[p[0]].append(k)
    return keys


def load_default() -> dict[str, int]:
    d = json.load(open(DICT, encoding="utf-8"))
    return {c: s for c, s, h in zip(d["chars"], d["strokeCounts"], d["hasStrokes"]) if h == 1}


def primary_key(keys: dict[str, list[tuple[int, str]]], ch: str):
    v = keys.get(ch) or []
    return v[0] if v else None


def lnds_indices(seq: list) -> set[int]:
    """最长非降子序列的下标集合；None 跳过。"""
    n = len(seq)
    tails: list = []
    tails_i: list[int] = []
    prev = [-1] * n
    for i, k in enumerate(seq):
        if k is None:
            continue
        j = bisect.bisect_right(tails, k)
        if j > 0:
            prev[i] = tails_i[j - 1]
        if j == len(tails):
            tails.append(k)
            tails_i.append(i)
        else:
            tails[j] = k
            tails_i[j] = i
    out: set[int] = set()
    cur = tails_i[-1] if tails_i else -1
    while cur >= 0:
        out.add(cur)
        cur = prev[cur]
    return out


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--pages", default=f"{APPENDIX_START}-{APPENDIX_END}")
    ap.add_argument("--out", default=str(OUT_INDEX))
    ap.add_argument("--targets-out", default=str(OUT_TARGETS))
    ap.add_argument("--wide", type=int, default=WIDE,
                    help="候选超过这个数就标 wide（仍写出）")
    ap.add_argument("--ocr-anchor-score", type=float, default=0.95,
                    help="没有 VL 输出时，OCR 字达到这个分才当锚点")
    args = ap.parse_args()

    pages = parse_pages(args.pages)
    keys = load_keys()
    default = load_default()

    # 物理格，按页、列、行排序（列优先）
    cells = [r for r in read_tsv(GRID)
             if APPENDIX_START <= int(r["page"]) <= APPENDIX_END
             and int(r["page"]) in pages]
    cells.sort(key=lambda r: (int(r["page"]), int(r["col"]), int(r["row"])))

    vl_by: dict[tuple[str, str, str], dict] = {}
    for r in read_tsv(VL):
        if r.get("vlChar"):
            vl_by[(r["page"], r["row"], r["col"])] = r
    ocr_by = {(r["page"], r["row"], r["col"]): r for r in read_tsv(OCR)}

    seq: list[dict] = []
    anchor_keys: list = []
    for r in cells:
        key = (r["page"], r["row"], r["col"])
        v = vl_by.get(key, {})
        o = ocr_by.get(key, {})
        vl_ch = v.get("vlChar", "")
        ocr_ch = o.get("char", "")
        try:
            ocr_score = float(o.get("score") or 0)
        except ValueError:
            ocr_score = 0.0
        # 锚点字：VL 优先；VL 没读出来才用高分 OCR
        anchor_ch = vl_ch or (ocr_ch if ocr_score >= args.ocr_anchor_score else "")
        seq.append({
            "page": r["page"], "row": r["row"], "col": r["col"],
            "bbox": r["bbox"], "ink": r.get("ink", ""),
            "vlChar": vl_ch, "vlRadical": v.get("vlRadical", ""),
            "ocrChar": ocr_ch, "ocrMain": o.get("main", ""),
            "ocrScore": round(ocr_score, 4),
            "anchorChar": anchor_ch,
            "key": primary_key(keys, anchor_ch) if anchor_ch else None,
        })
        anchor_keys.append(seq[-1]["key"])

    backbone = lnds_indices(anchor_keys)
    bb = sorted(backbone)
    print(f"[index] 格子 {len(seq)}，有 key 锚点 {sum(1 for k in anchor_keys if k)}，"
          f"骨架 {len(bb)}")

    # 默认字按 key 排序，便于区间取候选
    all_chars: list[tuple[tuple[int, str], str]] = []
    for ch in default:
        for k in keys.get(ch, []):
            all_chars.append((k, ch))
    all_chars.sort()
    all_keys = [k for k, _ in all_chars]
    # char -> 其所有 key 的最小/最大位置（同一字多 key 时都算）
    char_pos: dict[str, list[int]] = defaultdict(list)
    for i, (_, ch) in enumerate(all_chars):
        char_pos[ch].append(i)

    def interval(i: int):
        if i in backbone:
            return seq[i]["key"], seq[i]["key"], i, i
        p = max((j for j in bb if j < i), default=None)
        q = min((j for j in bb if j > i), default=None)
        if p is None or q is None:
            return None, None, p, q
        return seq[p]["key"], seq[q]["key"], p, q

    def candidates(lo, hi, cell: dict) -> list[str]:
        if lo is None or hi is None:
            return []
        a = bisect.bisect_left(all_keys, lo)
        b = bisect.bisect_right(all_keys, hi)
        picked = [ch for _, ch in all_chars[a:b]]
        # 兜底：本格模型/OCR 读出的字（可能 key 与区间不一致，但值得让模型确认）
        for ch in (cell["vlChar"], cell["ocrChar"]):
            if ch in default:
                picked.append(ch)
        # 去重保序：按 key 排序
        uniq = list(dict.fromkeys(picked))
        uniq.sort(key=lambda ch: (primary_key(keys, ch) or (99, ""), ord(ch)))
        return uniq

    outp = Path(args.out)
    outp.parent.mkdir(parents=True, exist_ok=True)
    rows_out = []
    with outp.open("w", encoding="utf-8") as fh:
        fh.write("page\trow\tcol\tbbox\tvlChar\tvlRadical\tocrChar\tocrMain\tocrScore\t"
                 "anchorChar\tloKey\thiKey\tcandidates\tcandidateCount\twide\t"
                 "anchorBefore\tanchorAfter\n")
        for i, c in enumerate(seq):
            lo, hi, p, q = interval(i)
            cand = candidates(lo, hi, c)
            wide = 1 if len(cand) > args.wide else 0
            rows_out.append((i, c, lo, hi, cand, wide))
            fh.write("\t".join([
                c["page"], c["row"], c["col"], c["bbox"],
                c["vlChar"], c["vlRadical"], c["ocrChar"], c["ocrMain"],
                str(c["ocrScore"]), c["anchorChar"],
                f"{lo[0]}:{lo[1]}" if lo else "", f"{hi[0]}:{hi[1]}" if hi else "",
                " ".join(cand), str(len(cand)), str(wide),
                str(p) if p is not None else "", str(q) if q is not None else "",
            ]) + "\n")

    sizes = [len(c) for _, _, _, _, c, _ in rows_out]
    ok = [s for s in sizes if s]
    if ok:
        ok.sort()
        print(f"[index] 候选数 中位 {ok[len(ok)//2]}，p90 {ok[int(len(ok)*0.9)]}，"
              f"最大 {ok[-1]}；≤{args.wide} 的格 {sum(1 for s in ok if s <= args.wide)}/{len(ok)}")

    # 目标字：默认回退字
    final = {r["char"]: r for r in read_tsv(FINAL)}
    targets = []
    for ch in default:
        r = final.get(ch)
        if not r:
            continue
        conf = r.get("confidence", "")
        if conf in FALLBACK or (conf == "medium" and r.get("changed") == "1"):
            targets.append(ch)
    print(f"[index] 默认回退目标 {len(targets)} 字")

    # 对每个目标字，找区间包含其 key 的格子（先按候选字建倒排，避免 O(N×M)）
    tpath = Path(args.targets_out)
    tpath.parent.mkdir(parents=True, exist_ok=True)
    tcell_path = tpath.with_name("appendix-target-cells.tsv")
    char_cells: dict[str, list] = defaultdict(list)
    for i, c, lo, hi, cand, _ in rows_out:
        for ch in cand:
            char_cells[ch].append((i, c, lo, hi, cand))
    hit = 0
    best_rows: list[dict] = []
    with tpath.open("w", encoding="utf-8") as fh, \
            tcell_path.open("w", encoding="utf-8") as tf:
        fh.write("char\tkeys\tcellCount\tcandidates\n")
        tf.write("char\tkeys\tpage\trow\tcol\tbbox\tcandidates\tcandidateCount\tcellRank\n")
        for ch in targets:
            tkeys = keys.get(ch, [])
            if not tkeys:
                continue
            locs = []
            for i, c, lo, hi, cand in char_cells.get(ch, []):
                if lo is None or hi is None:
                    continue
                if any(lo <= k <= hi for k in tkeys):
                    locs.append((i, c, cand))
            if not locs:
                continue
            hit += 1
            fh.write(f"{ch}\t{' '.join(f'{k[0]}:{k[1]}' for k in tkeys)}\t"
                     f"{len(locs)}\t" +
                     " | ".join(f"p{c['page']}:{c['col']}/{c['row']}=" +
                                "/".join(cand) for _, c, cand in locs[:5]) + "\n")
            for rank, (_, c, cand) in enumerate(locs[:50]):
                tf.write("\t".join([
                    ch, " ".join(f"{k[0]}:{k[1]}" for k in tkeys),
                    c["page"], c["row"], c["col"], c["bbox"],
                    " ".join(cand), str(len(cand)), str(rank),
                ]) + "\n")
            # 每字取候选最少的格，供小候选跑批
            _, bc, bcand = min(locs, key=lambda x: len(x[2]))
            best_rows.append({"char": ch, "page": bc["page"], "row": bc["row"],
                              "col": bc["col"], "bbox": bc["bbox"],
                              "candidates": bcand})
    with OUT_BEST.open("w", encoding="utf-8") as fh:
        fh.write("char\tpage\trow\tcol\tbbox\tcandidates\tcandidateCount\n")
        for r in best_rows:
            fh.write("\t".join([r["char"], r["page"], r["row"], r["col"],
                                r["bbox"], " ".join(r["candidates"]),
                                str(len(r["candidates"]))]) + "\n")
    # 按格去重，写成 gf0012_vl.py run 可直接吃的目标表
    seen: set[tuple[str, str, str]] = set()
    with OUT_RUNNER.open("w", encoding="utf-8") as fh:
        fh.write("page\tbbox\tmain\tstroke\tkind\tchar\trow\tcol\tnum\t"
                 "candidates\tprompt\n")
        for r in best_rows:
            key = (r["page"], r["row"], r["col"])
            if key in seen:
                continue
            seen.add(key)
            fh.write(f"{r['page']}\t{r['bbox']}\t\t0\tappendix\t\t"
                     f"{r['row']}\t{r['col']}\t\t"
                     f"{' '.join(r['candidates'])}\tcand\n")
    print(f"[index] 目标字有预测格 {hit}/{len(targets)}；"
          f"最优格 {len(best_rows)} 字 → {len(seen)} 个格")
    print(f"[index] 写出 {outp} / {tpath} / {tcell_path} / {OUT_BEST} / {OUT_RUNNER}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
