# /// script
# requires-python = ">=3.12,<3.14"
# dependencies = []
# ///
"""从 hanzi-writer 的笔顺中轴（medians）推每个基本区字的笔画序 key。

GF 0012 的正文表和附录 A 都是**笔画序**排列：先按总笔画数，再按每一笔的
类型（横 1、竖 2、撇 3、点/捺 4、折/钩 5）的字典序。这里把每个字的
medians 逐笔分类，输出 `(笔画数, 类型串)`，供：
  - 正文表同一部内的字序对齐（候选字按 key 排序，和字格顺序做序列对齐）；
  - 附录 A 的笔画序定位。

输出：tools/.cache/gf0012/stroke-order.tsv（char, count, types, medians）
"""
from __future__ import annotations

import argparse
import glob
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
STROKES = ROOT / "entry/src/main/resources/rawfile/strokes"
OUT = ROOT / "tools/.cache/gf0012/stroke-order.tsv"


def angle(a, b, c) -> float:
    """∠abc，度。"""
    v1 = (a[0] - b[0], a[1] - b[1])
    v2 = (c[0] - b[0], c[1] - b[1])
    n1 = math.hypot(*v1)
    n2 = math.hypot(*v2)
    if n1 == 0 or n2 == 0:
        return 0.0
    cos = max(-1.0, min(1.0, (v1[0] * v2[0] + v1[1] * v2[1]) / (n1 * n2)))
    return math.degrees(math.acos(cos))


def classify(pts: list[list[float]]) -> int:
    if len(pts) < 2:
        return 4
    segs = [math.hypot(pts[i + 1][0] - pts[i][0], pts[i + 1][1] - pts[i][1])
            for i in range(len(pts) - 1)]
    total = sum(segs) or 1.0
    # 收笔的小钩（竖钩/弯钩的钩尖）不算折，按主笔方向归类；
    # 七/丂 的竖弯钩是主笔转身，算折。
    main = list(pts)
    if len(pts) >= 3 and segs[-1] < 0.28 * total:
        if 180.0 - angle(pts[-3], pts[-2], pts[-1]) > 45.0:
            main = pts[:-1]
    max_turn = 0.0
    for i in range(1, len(main) - 1):
        max_turn = max(max_turn, 180.0 - angle(main[i - 1], main[i], main[i + 1]))
    if max_turn >= 50.0:
        return 5
    x0, y0 = main[0]
    x1, y1 = main[-1]
    dx, dy = x1 - x0, y1 - y0
    main_len = 0.0
    for i in range(len(main) - 1):
        main_len += math.hypot(main[i + 1][0] - main[i][0], main[i + 1][1] - main[i][1])
    xs = [p[0] for p in pts]
    ys = [p[1] for p in pts]
    diag = math.hypot(max(xs) - min(xs), max(ys) - min(ys)) or 1.0
    if main_len < 0.18 * diag:
        return 4
    if abs(dx) > 1.4 * abs(dy):
        return 1
    if abs(dy) > 1.4 * abs(dx):
        return 2
    if dx < 0 and dy >= 0:
        return 3
    if dx > 0 and dy < 0:
        return 1  # 提
    return 4


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(OUT))
    args = ap.parse_args()
    rows = []
    files = sorted(glob.glob(str(STROKES / "b*.json")))
    for f in files:
        d = json.load(open(f))
        chars = d.get("chars", [])
        data = d.get("data", [])
        for ch, entry in zip(chars, data):
            if not (0x4E00 <= ord(ch) <= 0x9FA5):
                continue
            medians = entry.get("medians") or []
            types = [classify(m) for m in medians]
            rows.append({"char": ch, "count": len(types),
                         "types": "".join(str(t) for t in types),
                         "medians": len(medians)})
    rows.sort(key=lambda r: (r["count"], r["types"], r["char"]))
    outp = Path(args.out)
    outp.parent.mkdir(parents=True, exist_ok=True)
    with outp.open("w") as fh:
        fh.write("char\tcount\ttypes\tmedians\n")
        for r in rows:
            fh.write(f"{r['char']}\t{r['count']}\t{r['types']}\t{r['medians']}\n")
    print(f"[stroke-order] {len(rows)} 字 → {outp}")
    # 抽查
    for ch in "一丨丿丶乙二丁十七人入八大天木水金":
        r = next((x for x in rows if x["char"] == ch), None)
        print(ch, r["count"] if r else "-", r["types"] if r else "-")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
