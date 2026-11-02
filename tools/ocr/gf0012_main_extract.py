# /// script
# requires-python = ">=3.12,<3.14"
# dependencies = [
#   "rapidocr-onnxruntime>=1.4,<2",
#   "pillow>=10",
#   "numpy>=1.26",
# ]
# ///
"""GF 0012 正文归部表（PDF 6–126 页）抽取。

正文表按 201 个主部首顺序排，每部以 `N X部` 起段，部下按笔画序列单字。
和附录 A 不同：正文表每个格子只有一个字，部首由**所在段落**决定，
不需要识别每格括号里的小部首——这正是补全 4,305 个回退字的可靠来源。

读法：六列，从左到右；每列自上而下。`N X部` 的编号决定当前主部首；
`二画`/`五画` 等笔画小标题跳过；单字格归到当前部。

用法：
    uv run --python 3.12 tools/ocr/gf0012_main_extract.py --pages 6-10
    uv run --python 3.12 tools/ocr/gf0012_main_extract.py --pages 6-126

输出：
    tools/.cache/gf0012/mainpages/pNNN.png      页图（300 dpi）
    tools/.cache/gf0012/main-raw/pNNN.jsonl    逐页解析结果
    tools/.cache/gf0012/main-raw/cells.jsonl   合并结果
    tools/.cache/gf0012/main-raw/summary.json  统计
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from rapidocr_onnxruntime import RapidOCR

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT / "tools/.cache/gf0012"
PDF = CACHE / "source/gf0012.pdf"
PAGES_DIR = CACHE / "mainpages"
RAW_DIR = CACHE / "main-raw"
GROUPS = ROOT / "tools/data/radicals/gf0011-groups.json"

BASE_WIDTH = 2481.0
# 正文表六列的左/右边界（300 dpi，A4）
COLUMNS = [(330, 545), (650, 870), (975, 1195), (1300, 1515), (1620, 1835), (1940, 2155)]
STROKE_RE = re.compile(r"^[一二三四五六七八九十百]+画$")
NUM_RE = re.compile(r"^\d{1,3}$")
HAN_RE = re.compile(r"[一-鿿]")
HEADER_Y = 0.075
FOOTER_Y = 0.935


def parse_pages(spec: str) -> list[int]:
    out: list[int] = []
    for part in spec.split(","):
        if "-" in part:
            a, b = part.split("-", 1)
            out.extend(range(int(a), int(b) + 1))
        else:
            out.append(int(part))
    return sorted(set(out))


def render(page: int, force: bool) -> Path:
    PAGES_DIR.mkdir(parents=True, exist_ok=True)
    out = PAGES_DIR / f"p{page:03d}.png"
    if out.exists() and not force:
        return out
    subprocess.run(
        ["pdftoppm", "-f", str(page), "-l", str(page), "-r", "300", "-png",
         "-singlefile", str(PDF), str(out.with_suffix(""))],
        check=True,
    )
    return out


def column_of(x0: float, x1: float) -> int:
    cx = (x0 + x1) / 2
    return min(range(len(COLUMNS)),
               key=lambda i: abs(cx - (COLUMNS[i][0] + COLUMNS[i][1]) / 2))


def clean(text: str) -> str:
    return re.sub(r"\s+", "", text or "")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--pages", default="6-126")
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--threads", type=int, default=8)
    ap.add_argument("--batch", type=int, default=16)
    ap.add_argument("--start-current", type=int, default=0,
                    help="从某一页中间开始时，上一页结束的部号（如 72-126 传 90）")
    args = ap.parse_args()

    if not PDF.exists():
        print(f"找不到 PDF：{PDF}", file=sys.stderr)
        return 1
    groups = json.loads(GROUPS.read_text())
    main_names = [m["radical"] for m in groups["main"]]
    if len(main_names) != 201:
        print(f"GF0011 主部首应为 201，实际 {len(main_names)}", file=sys.stderr)
        return 1
    main_index = {name: i + 1 for i, name in enumerate(main_names)}
    form_index = {}
    for form, main in groups.get("formToMain", {}).items():
        if main in main_index:
            form_index.setdefault(form, main_index[main])

    engine = RapidOCR(Global={"intra_op_num_threads": args.threads},
                      Rec={"rec_batch_num": args.batch})
    RAW_DIR.mkdir(parents=True, exist_ok=True)
    pages = parse_pages(args.pages)
    current = args.start_current
    all_cells: list[dict] = []
    summaries: list[dict] = []

    for page in pages:
        png = render(page, args.force)
        im = Image.open(png).convert("RGB")
        w, h = im.size
        result, _ = engine(np.array(im))
        boxes: list[dict] = []
        for box, text, score in (result or []):
            xs = [p[0] for p in box]
            ys = [p[1] for p in box]
            x0, y0, x1, y1 = min(xs), min(ys), max(xs), max(ys)
            if y0 < h * HEADER_Y or y0 > h * FOOTER_Y:
                continue
            t = clean(text)
            if not t:
                continue
            boxes.append({
                "text": t, "score": round(float(score), 4),
                "x0": x0, "y0": y0, "x1": x1, "y1": y1,
                "col": column_of(x0, x1),
            })
        # 页眉（GF0012—2009 那一行 + 运行页眉）整体排除。
        # 页面上下留白不一致，不能写死 7.5%；跟着 GF0012 那行往下切。
        gf_ys = [b["y0"] for b in boxes if "0012" in b["text"] or "GF" in b["text"]]
        cut = (min(gf_ys) + 60) if gf_ys else h * HEADER_Y
        boxes = [b for b in boxes if cut < b["y0"] < h * FOOTER_Y]
        boxes.sort(key=lambda b: (b["col"], b["y0"], b["x0"]))

        # 段落标题分组：找「部」字，取同一行/同一列里的主部首名。
        # 主部首名比 OCR 数字可靠：9 被 OCR 成 6 时，「卜部」仍能纠正回 9。
        groups: list[dict] = []
        for b in boxes:
            if "部" not in b["text"] or b.get("heading_group") is not None:
                continue
            row = [o for o in boxes
                   if o["col"] == b["col"] and abs(o["y0"] - b["y0"]) <= 45]
            exact = []
            forms = []
            for o in row:
                for ch in o["text"]:
                    if ch in main_index:
                        exact.append((main_index[ch], ch, o))
                    elif ch in form_index:
                        forms.append((form_index[ch], ch, o))
            num_ocr = 0
            num_box = None
            for o in boxes:
                if o["col"] != b["col"]:
                    continue
                dy = b["y0"] - o["y0"]
                if 20 <= dy <= 180 and NUM_RE.match(o["text"]):
                    n = int(o["text"])
                    if 1 <= n <= 201:
                        num_ocr = n
                        num_box = o
                        break
            parts = [b] + [x[2] for x in exact] + [x[2] for x in forms]
            if num_box is not None:
                parts.append(num_box)
            for o in row:
                if o not in parts and "部" in o["text"]:
                    parts.append(o)
            gid = len(groups)
            for o in parts:
                o["heading_group"] = gid
            if not exact and not forms and num_ocr == 0 and len(b["text"]) <= 1:
                # 只是表里的一个「部」字，不是标题
                for o in parts:
                    o.pop("heading_group", None)
                continue
            groups.append({
                "exact": sorted({x[0] for x in exact}),
                "forms": sorted({x[0] for x in forms}),
                "hasMain": bool(exact or forms),
                "textLen": len(b["text"]),
                "numOcr": num_ocr,
                "col": b["col"],
                "y0": min(o["y0"] for o in parts),
                "y1": max(o["y1"] for o in parts),
                "parts": parts,
                "applied": False,
            })

        cells: list[dict] = []
        headings: list[dict] = []

        def apply_group(g):
            nonlocal current
            if g["applied"]:
                return
            g["applied"] = True
            # 正文表是按 201 部顺序排的：下一个标题通常就是 current+1。
            # 数字/主部首名只用来纠正 OCR 误读；两者都对不上时按顺序推。
            expected = current + 1
            nums = sorted(set(g["exact"] + g["forms"]))
            if g["numOcr"] == expected or expected in nums:
                num = expected
            elif any(n > current for n in nums):
                num = min(n for n in nums if n > current)
            elif g["numOcr"] > current:
                num = g["numOcr"]
            elif g["hasMain"] or g["textLen"] > 1:
                num = expected
            else:
                return
            if num > current + 1:
                print(f"[main] p{page}: 跳部 {current + 1}..{num - 1}（标题 {main_names[num - 1]}）")
            current = num
            headings.append({"page": page, "col": g["col"], "y": int(g["y0"]),
                             "num": current, "main": main_names[current - 1],
                             "text": "".join(o["text"] for o in g["parts"]),
                             "numOcr": g["numOcr"],
                             "parts": [[int(o["x0"]), int(o["y0"]), int(o["x1"]), int(o["y1"])]
                                       for o in g["parts"]]})

        for col in range(len(COLUMNS)):
            # 前面列的标题在这里生效（跨列/跨页继续）
            for g in groups:
                if g["col"] < col:
                    apply_group(g)
            col_boxes = sorted([b for b in boxes if b["col"] == col],
                               key=lambda b: (b["y0"], b["x0"]))
            local_groups = sorted([g for g in groups if g["col"] == col],
                                  key=lambda g: (g["y0"], 0))
            for b in col_boxes:
                for g in local_groups:
                    if not g["applied"] and b["y0"] > g["y1"]:
                        apply_group(g)
                if b.get("heading_group") is not None:
                    continue
                t = b["text"]
                if "部" in t or STROKE_RE.match(t) or "画" in t:
                    continue
                chars = HAN_RE.findall(t)
                if not chars:
                    continue
                for ch in chars:
                    cells.append({
                        "char": ch,
                        "num": current,
                        "main": main_names[current - 1] if current else "",
                        "page": page,
                        "col": b["col"],
                        "y": int(b["y0"]),
                        "bbox": [int(b["x0"]), int(b["y0"]), int(b["x1"]), int(b["y1"])],
                        "score": b["score"],
                        "merged": 1 if len(chars) > 1 else 0,
                        "raw": t,
                    })
        # 页末把最后一列的标题也应用，作为下一页的起始状态
        for g in groups:
            apply_group(g)

        (RAW_DIR / f"p{page:03d}.jsonl").write_text(
            "\n".join(json.dumps(c, ensure_ascii=False) for c in cells) + "\n")
        # 部标题/笔画小标题的位置另外存一份：正文表的单字格由版面切出，
        # 但「这一格属于哪一部」用整页 OCR 读出来的标题号最稳。
        stroke_heads = []
        for b in boxes:
            t = b["text"]
            if b.get("heading_group") is not None:
                continue
            if "画" in t and len(t) <= 8:
                stroke_heads.append({
                    "page": page, "col": b["col"], "y": int(b["y0"]),
                    "y1": int(b["y1"]), "text": t,
                    "bbox": [int(b["x0"]), int(b["y0"]), int(b["x1"]), int(b["y1"])],
                })
        (RAW_DIR / "heads").mkdir(parents=True, exist_ok=True)
        (RAW_DIR / "heads" / f"p{page:03d}.jsonl").write_text(
            "\n".join(json.dumps(h, ensure_ascii=False) for h in (headings + stroke_heads)) + "\n")
        all_cells.extend(cells)
        summaries.append({
            "page": page, "boxes": len(boxes), "cells": len(cells),
            "headings": headings,
            "current": current,
        })
        print(f"[main] p{page}: boxes {len(boxes)}, cells {len(cells)}, "
              f"headings {[(h['num'], h['main']) for h in headings]}, current {current}")

    if args.pages == "6-126":
        (RAW_DIR / "cells.jsonl").write_text(
            "\n".join(json.dumps(c, ensure_ascii=False) for c in all_cells) + "\n")
        (RAW_DIR / "summary.json").write_text(
            json.dumps(summaries, ensure_ascii=False, indent=2) + "\n")
        print(f"[main] 合并 {len(all_cells)} 格 → {RAW_DIR / 'cells.jsonl'}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
