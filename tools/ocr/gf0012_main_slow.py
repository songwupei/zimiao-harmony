# /// script
# requires-python = ">=3.12,<3.14"
# dependencies = [
#   "rapidocr-onnxruntime>=1.4,<2",
#   "pillow>=10",
#   "numpy>=1.26",
# ]
# ///
"""正文归部表单字格的逐格慢 OCR。

fast 整页识别的框位置是对的，字会串；这里用 fast 的 bbox 把每个格子
单独裁出来再识别一次。单字小图比整页上下文干净得多。

输入：tools/.cache/gf0012/main-raw/pNNN.jsonl（含 bbox）
输出：tools/.cache/gf0012/main-raw/main-slow.tsv

用法：
    uv run --python 3.12 tools/ocr/gf0012_main_slow.py --pages 6-126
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
RAW = CACHE / "main-raw"
PAGES = CACHE / "mainpages"
HAN_RE = re.compile(r"[一-鿿]")


def parse_pages(spec: str) -> set[int]:
    out = set()
    for part in spec.split(","):
        if "-" in part:
            a, b = part.split("-", 1)
            out.update(range(int(a), int(b) + 1))
        else:
            out.add(int(part))
    return out


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--pages", default="6-126")
    ap.add_argument("--threads", type=int, default=8)
    ap.add_argument("--batch", type=int, default=16)
    args = ap.parse_args()
    wanted = parse_pages(args.pages)

    engine = RapidOCR(Global={"intra_op_num_threads": args.threads},
                      Rec={"rec_batch_num": args.batch})
    img_cache: dict[int, Image.Image] = {}
    out: list[dict] = []
    pages_done = 0
    for f in sorted(RAW.glob("p*.jsonl")):
        if not re.match(r"p\d{3}\.jsonl$", f.name):
            continue
        page = int(f.stem[1:])
        if page not in wanted:
            continue
        cells = [json.loads(x) for x in f.read_text().splitlines() if x]
        cells = [c for c in cells if c.get("bbox")]
        if not cells:
            continue
        im = img_cache.get(page)
        if im is None:
            png = PAGES / f"p{page:03d}.png"
            if not png.exists():
                continue
            im = Image.open(png).convert("RGB")
            img_cache[page] = im
        crops = []
        for c in cells:
            x0, y0, x1, y1 = c["bbox"]
            crops.append(np.array(im.crop((max(0, x0 - 4), max(0, y0 - 4),
                                           min(im.width, x1 + 4), min(im.height, y1 + 4))).convert("RGB")))
        res, _ = engine.text_rec(crops) if crops else ([], 0)
        for c, (text, score) in zip(cells, res or []):
            t = re.sub(r"\s+", "", text or "")
            chars = HAN_RE.findall(t)
            out.append({
                "char": chars[0] if len(chars) == 1 else "",
                "chars": "".join(chars),
                "slowText": t,
                "slowScore": round(float(score), 4),
                "main": c.get("main", ""),
                "num": c.get("num", ""),
                "page": page,
                "col": c.get("col", ""),
                "y": c.get("y", ""),
                "fastChar": c.get("char", ""),
                "fastScore": c.get("score", ""),
                "bbox": ",".join(str(v) for v in c["bbox"]),
            })
        pages_done += 1
        if pages_done % 5 == 0:
            print(f"[slow] {pages_done} 页 / {len(out)} 格")

    outpath = RAW / "main-slow.tsv"
    with outpath.open("w") as fh:
        fh.write("char\tchars\tslowText\tslowScore\tmain\tnum\tpage\tcol\ty\tfastChar\tfastScore\tbbox\n")
        for r in out:
            fh.write("\t".join(str(r[k]) for k in
                               ("char", "chars", "slowText", "slowScore", "main", "num",
                                "page", "col", "y", "fastChar", "fastScore", "bbox")) + "\n")
    print(f"[slow] 写出 {len(out)} 格 → {outpath}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
