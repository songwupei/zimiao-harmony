# /// script
# requires-python = ">=3.12,<3.14"
# dependencies = [
#   "pillow>=10",
#   "numpy>=1.26",
# ]
# ///
"""从附录页图重建每个 OCR 格子的像素 bbox。

`gf0012_extract.py` 的原始 JSONL（带 bbox）在缓存丢失后不可用，但附录页的
格子是固定六列 + 按横向文字带切行，bbox 可以从页图确定性重算：

    row  = 该页第几条横向文字带（0 起，与 gf0012-ocr.tsv 的 row 对齐）
    col  = 固定六列之一
    bbox = (列左界 - 4, 带顶 - 4, 列右界 + 4, 带底 + 4)

输出 `tools/.cache/gf0012/raw/appendix-boxes.tsv`：
    page  row  col  bbox  bands  note

只处理 gf0012-ocr.tsv 里 page>=128 的行；page 127 是附录标题页，不是表格。
"""
from __future__ import annotations

import argparse
import csv
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT / "tools/.cache/gf0012"
PAGES = CACHE / "pages"
OCR = ROOT / "tools/data/radicals/gf0012-ocr.tsv"
OUT = CACHE / "raw/appendix-boxes.tsv"

BASE_WIDTH = 2481.0
COLUMNS = [(330, 545), (650, 870), (975, 1195), (1300, 1515), (1620, 1835), (1940, 2155)]
ROW_MIN_H = 18
ROW_MAX_H = 80


def row_bands(gray: np.ndarray) -> list[tuple[int, int]]:
    """与 gf0012_extract.py 完全一致的横向文字带检测。"""
    h, w = gray.shape
    x0, x1 = int(w * 0.13), int(w * 0.87)
    ink = (gray[:, x0:x1] < 150).sum(axis=1)
    runs: list[tuple[int, int]] = []
    start: int | None = None
    for y, n in enumerate(ink):
        if n > 5 and start is None:
            start = y
        elif n <= 5 and start is not None:
            if y - start >= ROW_MIN_H:
                runs.append((start, y - 1))
            start = None
    if start is not None:
        runs.append((start, h - 1))
    merged: list[list[int]] = []
    for a, b in runs:
        if merged and a - merged[-1][1] <= 8:
            merged[-1][1] = b
        else:
            merged.append([a, b])
    return [(a, b) for a, b in merged
            if ROW_MIN_H <= b - a + 1 <= ROW_MAX_H and a > h * 0.06 and b < h * 0.94]


def columns_for(width: int) -> list[tuple[int, int]]:
    s = width / BASE_WIDTH
    return [(int(a * s), int(b * s)) for a, b in COLUMNS]


def read_ocr_rows() -> dict[int, set[tuple[int, int]]]:
    by_page: dict[int, set[tuple[int, int]]] = {}
    with OCR.open(encoding="utf-8") as fh:
        for r in csv.DictReader(fh, delimiter="\t"):
            try:
                page = int(r["page"])
                row = int(r["row"])
                col = int(r["col"])
            except (TypeError, ValueError):
                continue
            if page < 128:
                continue
            by_page.setdefault(page, set()).add((row, col))
    return by_page


def parse_pages(spec: str) -> list[int]:
    out: list[int] = []
    for part in spec.split(","):
        if "-" in part:
            a, b = part.split("-", 1)
            out.extend(range(int(a), int(b) + 1))
        else:
            out.append(int(part))
    return sorted(set(out))


def write_grid(spec: str, outp: Path) -> int:
    """全部有墨格子：附录是固定六列 + 横向文字带，OCR 漏掉的格子也在内。"""
    outp.parent.mkdir(parents=True, exist_ok=True)
    written = 0
    with outp.open("w", encoding="utf-8") as fh:
        fh.write("page\trow\tcol\tbbox\tink\n")
        for page in parse_pages(spec):
            png = PAGES / f"p{page:03d}.png"
            if not png.exists():
                continue
            im = Image.open(png).convert("L")
            gray = np.array(im)
            bands = row_bands(gray)
            cols = columns_for(im.width)
            for row, (a, b) in enumerate(bands):
                for col, (x0, x1) in enumerate(cols):
                    box = (x0 - 4, a - 4, x1 + 4, b + 4)
                    ink = int((gray[a:b, x0:x1] < 150).sum())
                    if ink < 12:
                        continue
                    fh.write(f"{page}\t{row}\t{col}\t"
                             f"{box[0]},{box[1]},{box[2]},{box[3]}\t{ink}\n")
                    written += 1
    print(f"[appendix-grid] 写出 {written} 格 → {outp}")
    return 0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(OUT))
    ap.add_argument("--grid", action="store_true",
                    help="输出全部有墨的格子（含 OCR 漏掉的），供全附录扫描")
    ap.add_argument("--pages", default="128-236")
    args = ap.parse_args()

    if args.grid:
        return write_grid(args.pages, Path(args.out))

    by_page = read_ocr_rows()
    outp = Path(args.out)
    outp.parent.mkdir(parents=True, exist_ok=True)
    missing_pages = []
    bad = []
    written = 0
    with outp.open("w", encoding="utf-8") as fh:
        fh.write("page\trow\tcol\tbbox\tbands\tnote\n")
        for page in sorted(by_page):
            png = PAGES / f"p{page:03d}.png"
            if not png.exists():
                missing_pages.append(page)
                continue
            im = Image.open(png).convert("L")
            gray = np.array(im)
            bands = row_bands(gray)
            cols = columns_for(im.width)
            for row, col in sorted(by_page[page]):
                if row >= len(bands) or col >= len(cols):
                    bad.append((page, row, col, len(bands)))
                    continue
                a, b = bands[row]
                x0, x1 = cols[col]
                bbox = (x0 - 4, a - 4, x1 + 4, b + 4)
                note = ""
                if len(bands) != max(r for r, _ in by_page[page]) + 1:
                    note = "band-count-differs"
                fh.write(f"{page}\t{row}\t{col}\t"
                         f"{bbox[0]},{bbox[1]},{bbox[2]},{bbox[3]}\t"
                         f"{len(bands)}\t{note}\n")
                written += 1
    print(f"[appendix-boxes] 写出 {written} 格 → {outp}")
    if missing_pages:
        print(f"缺页图 {len(missing_pages)} 页：{missing_pages[:10]}")
    if bad:
        print(f"row/col 越界 {len(bad)} 格（前 10）：{bad[:10]}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
