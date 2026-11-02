# /// script
# requires-python = ">=3.12,<3.14"
# dependencies = [
#   "rapidocr-onnxruntime>=1.4,<2",
#   "pillow>=10",
#   "numpy>=1.26",
# ]
# ///
"""附录 A 每个「字（部首）」格子只裁左边的字，单独 OCR。

原 gf0012_extract.py 的 fast 模式把整格 `字（部首）` 一起识别，括号和小
部首会干扰字的识别（「与」读成「刄」、「久」读成「夨」）。这里只裁
x0..x0+72 的字区，重新识别一遍；部首/括号不进来。

输入：tools/.cache/gf0012/raw/pages/pNNN.jsonl（带 bbox 的格子）
      tools/.cache/gf0012/pages/pNNN.png
输出：tools/.cache/gf0012/raw/appendix-chars.tsv
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from rapidocr_onnxruntime import RapidOCR

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT / "tools/.cache/gf0012"
RAW = CACHE / "raw/pages"
PAGES = CACHE / "pages"
OUT = CACHE / "raw/appendix-chars.tsv"
HAN_RE = re.compile(r"[一-鿿]")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--threads", type=int, default=8)
    ap.add_argument("--batch", type=int, default=64)
    args = ap.parse_args()

    engine = RapidOCR(Global={"intra_op_num_threads": args.threads},
                      Rec={"rec_batch_num": args.batch})
    rows: list[dict] = []
    img_cache: dict[int, Image.Image] = {}
    pages = sorted(RAW.glob("p*.jsonl"))
    for f in pages:
        page = int(f.stem[1:])
        cells = [json.loads(x) for x in f.read_text().splitlines() if x]
        cells = [c for c in cells if c.get("bbox") and c.get("kind") in ("entry", "partial", "unparsed")]
        crops = []
        meta = []
        for c in cells:
            x0, y0, x1, y1 = c["bbox"]
            if x1 - x0 < 20:
                continue
            im = img_cache.get(page)
            if im is None:
                png = PAGES / f"p{page:03d}.png"
                if not png.exists():
                    break
                im = Image.open(png).convert("RGB")
                img_cache[page] = im
            crops.append(np.array(im.crop((max(0, x0 + 2), max(0, y0 + 2),
                                           min(im.width, x0 + 72), min(im.height, y1 - 2)))))
            meta.append(c)
        if not crops:
            continue
        res, _ = engine.text_rec(crops)
        for c, (text, score) in zip(meta, res or []):
            t = re.sub(r"\s+", "", text or "")
            chars = HAN_RE.findall(t)
            rows.append({
                "page": page, "row": c.get("row", ""), "col": c.get("col", ""),
                "bbox": ",".join(str(v) for v in c["bbox"]),
                "charOnly": chars[0] if len(chars) == 1 else "",
                "chars": "".join(chars),
                "text": t, "score": round(float(score), 4),
            })
        if len(rows) % 2000 < len(cells):
            print(f"[appchars] {len(rows)} / ~18400")

    with OUT.open("w") as fh:
        fh.write("page\trow\tcol\tbbox\tcharOnly\tchars\ttext\tscore\n")
        for r in rows:
            fh.write("\t".join(str(r[k]) for k in
                               ("page", "row", "col", "bbox", "charOnly", "chars", "text", "score")) + "\n")
    print(f"[appchars] 写出 {len(rows)} 格 → {OUT}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
