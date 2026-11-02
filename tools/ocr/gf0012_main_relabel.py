# /// script
# requires-python = ">=3.12,<3.14"
# dependencies = []
# ///
"""用整页 OCR 的部号给正文表字格重新标部号/笔画组。

正文表按版面切出的字格（gf0012_main_layout.py）覆盖率最高；部号用整页
OCR 的**逐格结果**（main-raw/pNNN.jsonl，每个格子带 num）里的段落变化来
定位——整页 OCR 对小部标题的识别比版面规则稳。整页 OCR 偶尔会漏掉一个
小部（如 p83 的 106），用版面部标题的位置补洞：

  1. 整页 OCR 每页 num 变化点（第一个新 num 的格子位置）作为新部起点；
  2. 相邻两个部号差 >1 时，在它们之间的阅读位置找版面部标题，按顺序补
     缺失的部号（只补位置，不采用版面的部号——版面编号会整体漂移）；
  3. 页面开头没有变化点的格子沿用上一页的部号；
  4. 笔画：版面笔画标题按「标题给它上面那一组」处理；
  5. 版面把部标题误当字格的宽条带跳过；版面漏切的字格用整页 OCR 格子补洞。

输出：tools/.cache/gf0012/main-raw/relabel-cells.jsonl
"""
from __future__ import annotations

import argparse
import json
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT / "tools/.cache/gf0012"
RAW = CACHE / "main-raw"
GROUPS = ROOT / "tools/data/radicals/gf0011-groups.json"


def read_jsonl(path: Path) -> list[dict]:
    if not path.exists():
        return []
    return [json.loads(x) for x in path.read_text().splitlines() if x]


def pos(c: dict) -> tuple[int, int, int]:
    return (int(c["page"]), int(c["col"]), int(c["y"]))


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--cells", default=str(RAW / "layout-cells.jsonl"))
    ap.add_argument("--out", default=str(RAW / "relabel-cells.jsonl"))
    args = ap.parse_args()

    groups = json.loads(GROUPS.read_text())
    mains = [m["radical"] for m in groups["main"]]
    cells = read_jsonl(Path(args.cells))
    if not cells:
        print(f"没有字格：{args.cells}", file=sys.stderr)
        return 1
    pages = sorted({c["page"] for c in cells})

    # 版面漏切的字格：用整页 OCR 的格子补（bbox 用 OCR 的检测框）
    by_page: dict[int, list[dict]] = {}
    for c in cells:
        by_page.setdefault(c["page"], []).append(c)
    added = 0
    for page in pages:
        fast = read_jsonl(RAW / f"p{page:03d}.jsonl")
        lay = by_page[page]
        for fc in fast:
            if fc.get("merged") or not fc.get("bbox"):
                continue
            x0, y0, x1, y1 = fc["bbox"]
            if x1 - x0 > 85 or y1 - y0 > 100:
                continue
            cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
            if any(abs((c["x0"] + c["x1"]) / 2 - cx) < 20
                   and abs((c["y"] + c["y1"]) / 2 - cy) < 20 for c in lay):
                continue
            lay.append({
                "page": page, "col": fc["col"], "y": int(y0), "y1": int(y1),
                "x0": int(x0), "x1": int(x1), "w": int(x1 - x0), "h": int(y1 - y0),
                "ink": 0, "text": fc.get("char", ""), "ocrScore": fc.get("score", 0),
                "synthetic": True,
            })
            added += 1
    cells = [c for page in pages for c in by_page[page]]
    print(f"[relabel] 字格 {len(cells)}，补 fast 空格 {added}，{len(pages)} 页")

    # —— 部号锚点 ——
    fast_changes: list[dict] = []
    prev_last = 0
    for page in pages:
        fast = [c for c in read_jsonl(RAW / f"p{page:03d}.jsonl") if c.get("num")]
        fast.sort(key=lambda c: (c["col"], c["y"]))
        last_num = prev_last
        for c in fast:
            n = int(c["num"])
            if n != last_num:
                fast_changes.append({"page": page, "col": c["col"],
                                     "y": int(c["y"]), "num": n})
                last_num = n
        if fast:
            prev_last = int(fast[-1]["num"])

    layout_heads: list[dict] = []
    for page in pages:
        for h in read_jsonl(RAW / "layout-heads" / f"p{page:03d}.jsonl"):
            if "num" in h:
                layout_heads.append({"page": page, "col": h["col"],
                                     "y": int(h["y"]), "num": int(h["num"])})
    layout_heads.sort(key=pos)

    def section_y(page: int, col: int, cell_y: int) -> int:
        # 整页 OCR 新部的第一个字上方 350px 内的版面部标题，作为部的起点；
        # 更远的标题是别的部的（版面编号会漂），不能用来挪事件。
        cands = [h for h in layout_heads
                 if h["page"] == page and h["col"] == col
                 and cell_y - 350 <= h["y"] <= cell_y + 30]
        if cands:
            return int(max(cands, key=lambda h: h["y"])["y"])
        return max(350, cell_y - 180)

    sec_events: list[tuple[int, int, int, int]] = []  # page,col,y,num
    for ch in fast_changes:
        sec_events.append((ch["page"], ch["col"],
                           section_y(ch["page"], ch["col"], ch["y"]), ch["num"]))
    # 漏部补洞：相邻部号差 >1 时，找两锚点之间的版面部标题位置补缺号
    fast_sorted = sorted(fast_changes, key=pos)
    for a, b in zip(fast_sorted, fast_sorted[1:]):
        gap = b["num"] - a["num"]
        if gap <= 1:
            continue
        lo, hi = pos(a), pos(b)
        cands = [h for h in layout_heads
                 if lo < pos(h) < hi
                 and not (h["page"] == a["page"] and abs(h["y"] - a["y"]) <= 80)
                 and not (h["page"] == b["page"] and abs(h["y"] - b["y"]) <= 80)]
        cands.sort(key=pos)
        for i in range(min(gap - 1, len(cands))):
            h = cands[i]
            sec_events.append((h["page"], h["col"], h["y"], a["num"] + 1 + i))
    sec_events.sort()

    # 每一部的起点位置（用于跳过版面误当字格的部标题宽条带）
    sec_positions: dict[int, list[tuple[int, int]]] = {}
    for page, col, y, num in sec_events:
        sec_positions.setdefault(page, []).append((col, y))

    all_events: list[tuple[int, int, int, str, dict]] = []
    for page, col, y, num in sec_events:
        all_events.append((page, col, y, "section", {"num": num}))
    for page in pages:
        for h in read_jsonl(RAW / "layout-heads" / f"p{page:03d}.jsonl"):
            if "stroke" not in h:
                continue
            all_events.append((page, h["col"], h["y"], "stroke",
                               {"stroke": h["stroke"],
                                "strokeMax": h.get("strokeMax", h["stroke"])}))
        for c in [x for x in cells if x["page"] == page]:
            # 版面把部标题当字格的宽条带：部起点上方 260px 内跳过
            if c["w"] >= 85 and any(
                    c["col"] == col and 0 <= cy - c["y"] <= 260
                    for col, cy in sec_positions.get(page, [])):
                continue
            all_events.append((page, c["col"], int(c["y"]), "cell", c))

    all_events.sort(key=lambda e: (e[0], e[1], e[2],
                                   {"section": 0, "stroke": 1, "cell": 2}[e[3]]))
    current = 0
    last_stroke = (0, 0)
    pending: list[dict] = []
    out: list[dict] = []
    seen_sections: set[int] = set()

    def flush(reason: str) -> None:
        for p in pending:
            p["stroke"] = None
            p["strokeMax"] = None
            p["strokeMin"] = None
            p["strokeUnknown"] = True
            p["strokeHintMin"] = last_stroke[0] or 1
            p["flush"] = reason
        pending.clear()

    for page, col, y, kind, data in all_events:
        if kind == "section":
            num = min(int(data["num"]), 201)
            if num in seen_sections:
                continue
            flush("section")
            current = num
            seen_sections.add(num)
            last_stroke = (0, 0)
            continue
        if kind == "stroke":
            for p in pending:
                p["stroke"] = data["stroke"]
                p["strokeMax"] = data["strokeMax"]
                p["strokeUnknown"] = False
            pending.clear()
            last_stroke = (data["stroke"], data["strokeMax"])
            continue
        if current <= 0:
            continue
        c = data
        c["num"] = current
        c["main"] = mains[current - 1]
        pending.append(c)
        out.append(c)
    flush("end")

    out.sort(key=lambda c: (c["page"], c["col"], c["y"]))
    outp = Path(args.out)
    with outp.open("w") as fh:
        for c in out:
            fh.write(json.dumps(c, ensure_ascii=False) + "\n")
    nums = Counter(c["num"] for c in out)
    missing = [i for i in range(1, 202) if i not in nums]
    print(f"[relabel] {len(out)} 格，部 {len(nums)} 个，缺部号 {missing[:20]}…")
    print(f"[relabel] 部号范围 {min(nums) if nums else '-'}..{max(nums) if nums else '-'} → {outp}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
