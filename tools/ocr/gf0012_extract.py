# /// script
# requires-python = ">=3.12,<3.14"
# dependencies = [
#   "rapidocr-onnxruntime>=1.4,<2",
#   "pillow>=10",
#   "numpy>=1.26",
# ]
# ///
"""GF 0012-2009 附录 A 逐格 OCR。

附录 A 是「字（主部首）」的笔画序检索表，PDF 第 127–236 页，每页 6 列 × 约 32 行。
这个脚本只做**原始抽取**：渲染页图、切格、OCR、写 JSONL。闭集校正、去重、
覆盖校验和最终 TSV 在 tools/build-gf0012-table.mjs 里做。

用法：
    uv run --python 3.12 tools/ocr/gf0012_extract.py
    uv run --python 3.12 tools/ocr/gf0012_extract.py --pages 127-130
    uv run --python 3.12 tools/ocr/gf0012_extract.py --force

输入：tools/.cache/gf0012/source/gf0012.pdf
输出：
    tools/.cache/gf0012/pages/pNNN.png       页图（300 dpi）
    tools/.cache/gf0012/raw/pages/pNNN.jsonl 逐格原始 OCR
    tools/.cache/gf0012/raw/cells.jsonl      合并后的全部格子
    tools/.cache/gf0012/raw/pages.json       页级摘要（页头笔画数、格子数）

这些都在 tools/.cache/ 下，不进仓库；最终可复用的表在
tools/data/radicals/gf0012.tsv（由下一步生成）。
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from rapidocr_onnxruntime import RapidOCR

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT / "tools/.cache/gf0012"
DEFAULT_PDF = CACHE / "source/gf0012.pdf"
PAGES_DIR = CACHE / "pages"
RAW_DIR = CACHE / "raw/pages"

# 附录 A 在 PDF 里的页范围（1 起，含两端）。GF 0012 正文到第 126 页，
# 第 127 页是「附录A」标题页，第 236 页是最后一页。
APPENDIX_START = 127
APPENDIX_END = 236

# 页面几何按 300 dpi 的 A4 量出来的。列是「字的左边界 → 格的右边界」，
# 每格约 160 px：左边是字，右边是「（部首）」。
BASE_WIDTH = 2481.0
COLUMNS = [(330, 545), (650, 870), (975, 1195), (1300, 1515), (1620, 1835), (1940, 2155)]
CHAR_WIDTH = 66  # 字本身占的宽度，右侧留给括号和部首
ROW_MIN_H = 18
ROW_MAX_H = 80
INK_MIN = 12

PAREN_OPEN = "（(〈【〔"
PAREN_CLOSE = "）)〉】〕"
ENTRY_RE = re.compile(rf"^(.)[{re.escape(PAREN_OPEN)}](.)[{re.escape(PAREN_CLOSE)}]$")
PAIR_RE = re.compile(rf"(.)[{re.escape(PAREN_OPEN)}](.)[{re.escape(PAREN_CLOSE)}]")
STROKE_RE = re.compile(r"^[一二三四五六七八九十百]+画$")


def parse_pages(spec: str) -> list[int]:
    if spec == "appendix":
        return list(range(APPENDIX_START, APPENDIX_END + 1))
    out: list[int] = []
    for part in spec.split(","):
        if "-" in part:
            a, b = part.split("-", 1)
            out.extend(range(int(a), int(b) + 1))
        else:
            out.append(int(part))
    return sorted(set(out))


def render_page(pdf: Path, page: int, force: bool) -> Path:
    PAGES_DIR.mkdir(parents=True, exist_ok=True)
    out = PAGES_DIR / f"p{page:03d}.png"
    if out.exists() and not force:
        return out
    subprocess.run(
        ["pdftoppm", "-f", str(page), "-l", str(page), "-r", "300", "-png",
         "-singlefile", str(pdf), str(out.with_suffix(""))],
        check=True,
    )
    return out


def row_bands(gray: np.ndarray) -> list[tuple[int, int]]:
    """表格正文的横向文字带（y0, y1）。标题/页脚在正文区外，已经排除。"""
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
    # 合并同一行被笔画断开的窄缝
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


def cell_ink(gray: np.ndarray, box: tuple[int, int, int, int]) -> int:
    x0, y0, x1, y1 = box
    return int((gray[y0:y1, x0:x1] < 150).sum())


def fast_page(im: Image.Image, gray: np.ndarray, bands: list[tuple[int, int]],
              cols: list[tuple[int, int]], page: int, engine: RapidOCR) -> list[dict]:
    """整页检测+识别一次，再按固定 6 列网格把文字框归到格子里。

    比逐格识别快一个数量级；检测框偶尔会把「字」和「（部首）」拆成两个框，
    所以同一格的文字先拼起来再解析。
    """
    result, _ = engine(np.array(im))
    cell_text: dict[tuple[int, int], str] = {}
    cell_score: dict[tuple[int, int], float] = {}
    for box, text, score in (result or []):
        xs = [p[0] for p in box]
        ys = [p[1] for p in box]
        x0, x1 = min(xs), max(xs)
        cy = (min(ys) + max(ys)) / 2
        # 按左边界找列：附录 A 的六列左边界固定
        ci = min(range(len(cols)), key=lambda i: abs(x0 - cols[i][0]))
        ri = None
        for i, (a, b) in enumerate(bands):
            if a - 10 <= cy <= b + 10:
                ri = i
                break
        if ri is None:
            continue
        key = (ri, ci)
        cell_text[key] = cell_text.get(key, "") + text
        cell_score[key] = max(cell_score.get(key, 0.0), float(score))

    cells: list[dict] = []
    for ri, (a, b) in enumerate(bands):
        for ci, (x0, x1) in enumerate(cols):
            box = (x0 - 4, a - 4, x1 + 4, b + 4)
            text = re.sub(r"\s+", "", cell_text.get((ri, ci), ""))
            if not text:
                if cell_ink(gray, box) >= INK_MIN:
                    cells.append({
                        "page": page, "row": ri, "col": ci,
                        "bbox": [int(v) for v in box],
                        "text": "", "score": 0.0, "kind": "unparsed",
                    })
                continue
            slot = {
                "page": page, "row": ri, "col": ci,
                "bbox": [int(v) for v in box],
                "text": text, "score": round(float(cell_score.get((ri, ci), 0.0)), 4),
            }
            m = ENTRY_RE.match(text)
            if m:
                slot["kind"] = "entry"
                slot["char"] = m.group(1)
                slot["radical"] = m.group(2)
            elif STROKE_RE.match(text):
                slot["kind"] = "heading"
            else:
                pm = PAIR_RE.search(text)
                if pm:
                    slot["kind"] = "entry"
                    slot["char"] = pm.group(1)
                    slot["radical"] = pm.group(2)
                    slot["recovered"] = True
                else:
                    slot["kind"] = "unparsed"
            cells.append(slot)

    # 第二遍：整页检测偶尔只框到「（部首）」或只框到字。
    # 对没配成对的格子单独认左字/右部，代价只有几十个小图。
    need = [i for i, c in enumerate(cells)
            if c["kind"] in ("unparsed", "partial")
            and "GF0012" not in c.get("text", "")
            and "附录" not in c.get("text", "")]
    if need:
        s = im.width / BASE_WIDTH
        char_crops: list[np.ndarray] = []
        rad_crops: list[np.ndarray] = []
        for i in need:
            x0, y0, x1, y1 = cells[i]["bbox"]
            char_box = (x0, y0, min(x1, x0 + int(CHAR_WIDTH * s)), y1)
            rad_box = (min(x1, x0 + int((CHAR_WIDTH + 8) * s)), y0, x1, y1)
            char_crops.append(np.array(im.crop(char_box).convert("RGB")))
            rad_crops.append(np.array(im.crop(rad_box).convert("RGB")))
        cres, _ = engine.text_rec(char_crops)
        rres, _ = engine.text_rec(rad_crops)

        def first_han(text: str) -> str:
            text = re.sub(rf"[\s{re.escape(PAREN_OPEN)}{re.escape(PAREN_CLOSE)}]", "", text or "")
            for ch in text:
                cp = ord(ch)
                if (0x3400 <= cp <= 0x4DBF) or (0x4E00 <= cp <= 0x9FFF) or (0xF900 <= cp <= 0xFAFF):
                    return ch
            return ""

        for i, (ct, _), (rt, _) in zip(need, cres or [], rres or []):
            c = cells[i]
            c["charText"] = ct
            c["radicalText"] = rt
            ch = first_han(ct)
            rad = first_han(rt)
            if ch:
                c["char"] = ch
            if rad:
                c["radical"] = rad
            if ch and rad:
                c["kind"] = "entry"
                c["recovered"] = True
            elif ch or rad:
                c["kind"] = "partial"
                c["recovered"] = True
    return cells


def main() -> int:
    ap = argparse.ArgumentParser(description="GF 0012 附录 A 逐格 OCR")
    ap.add_argument("--pdf", type=Path, default=DEFAULT_PDF)
    ap.add_argument("--pages", default="appendix",
                    help="页范围，如 127-130,135；默认 appendix=127-236")
    ap.add_argument("--force", action="store_true", help="已有页图和 JSONL 也重跑")
    ap.add_argument("--threads", type=int, default=8, help="onnxruntime 线程数（并行跑时分小）")
    ap.add_argument("--batch", type=int, default=32, help="识别 batch 大小")
    ap.add_argument("--fast", action="store_true",
                    help="整页检测一次再按网格归位（快，约 10 秒/页；逐格模式更准但慢 10 倍）")
    args = ap.parse_args()

    if not args.pdf.exists():
        print(f"找不到 PDF：{args.pdf}\n先运行 node tools/fetch-radical-sources.mjs", file=sys.stderr)
        return 1

    PAGES_DIR.mkdir(parents=True, exist_ok=True)
    RAW_DIR.mkdir(parents=True, exist_ok=True)
    # 逐格识别是大量小图，batch 开大一点、线程拉满，比默认快不少。
    engine = RapidOCR(Global={"intra_op_num_threads": args.threads},
                      Rec={"rec_batch_num": args.batch})
    pages = parse_pages(args.pages)
    page_summary: list[dict] = []
    all_cells: list[dict] = []

    for page in pages:
        png = render_page(args.pdf, page, args.force)
        out_jsonl = RAW_DIR / f"p{page:03d}.jsonl"
        if out_jsonl.exists() and not args.force:
            cells = [json.loads(line) for line in out_jsonl.read_text().splitlines() if line]
            page_summary.append({
                "page": page,
                "cached": True,
                "cells": len(cells),
                "headings": [c["text"] for c in cells if c.get("kind") == "heading"],
            })
            all_cells.extend(cells)
            print(f"[gf0012] p{page}：缓存 {len(cells)} 格")
            continue

        im = Image.open(png).convert("RGB")
        gray = np.array(im.convert("L"))
        bands = row_bands(gray)
        cols = columns_for(im.width)

        if args.fast:
            cells = fast_page(im, gray, bands, cols, page, engine)
            headings = [c["text"] for c in cells if c.get("kind") == "heading"]
            summary = {
                "page": page,
                "cached": False,
                "width": im.width,
                "height": im.height,
                "rows": len(bands),
                "header": "",
                "strokeHeaders": sorted(set(re.findall(r"[一二三四五六七八九十百]+画", " ".join(headings)))),
                "cells": len(cells),
                "entries": sum(1 for c in cells if c["kind"] == "entry"),
                "headings": headings,
                "unparsed": sum(1 for c in cells if c["kind"] in ("unparsed", "partial")),
            }
            page_summary.append(summary)
            all_cells.extend(cells)
            out_jsonl.write_text("\n".join(json.dumps(c, ensure_ascii=False) for c in cells) + "\n")
            print(f"[gf0012] p{page}（fast）：{len(bands)} 行 × 6 列，"
                  f"entry {summary['entries']} / 标题 {len(headings)} / "
                  f"未解析 {summary['unparsed']}")
            continue

        # 每页先收集所有非空格，一次 batch 识别；比逐格调用快很多。
        crops: list[Image.Image] = []
        slots: list[dict] = []
        for ri, (y0, y1) in enumerate(bands):
            for ci, (x0, x1) in enumerate(cols):
                pad = 4
                box = (max(0, x0 - pad), max(0, y0 - pad), min(im.width, x1 + pad), min(im.height, y1 + pad))
                if cell_ink(gray, box) < INK_MIN:
                    continue
                crops.append(np.array(im.crop(box).convert("RGB")))
                slots.append({
                    "page": page,
                    "row": ri,
                    "col": ci,
                    "bbox": [int(v) for v in box],
                })

        results, _ = engine.text_rec(crops) if crops else ([], 0.0)
        cells: list[dict] = []
        for slot, (text, score) in zip(slots, results or []):
            text = re.sub(r"\s+", "", text or "")
            slot["text"] = text
            slot["score"] = round(float(score), 4)
            m = ENTRY_RE.match(text)
            if m:
                slot["kind"] = "entry"
                slot["char"] = m.group(1)
                slot["radical"] = m.group(2)
            elif STROKE_RE.match(text):
                slot["kind"] = "heading"
            else:
                slot["kind"] = "unparsed"
            cells.append(slot)

        # 第二遍：整格识别没拿到「字（部首）」的，单独认左边字和右边部首。
        # 常见情况是字被漏掉（只识别出「（老）」）或括号被拆开。
        need = [i for i, c in enumerate(cells) if c["kind"] == "unparsed"]
        if need:
            s = im.width / BASE_WIDTH
            char_crops: list[np.ndarray] = []
            rad_crops: list[np.ndarray] = []
            for i in need:
                x0, y0, x1, y1 = cells[i]["bbox"]
                char_box = (x0, y0, min(x1, x0 + int(CHAR_WIDTH * s)), y1)
                rad_box = (min(x1, x0 + int((CHAR_WIDTH + 8) * s)), y0, x1, y1)
                char_crops.append(np.array(im.crop(char_box).convert("RGB")))
                rad_crops.append(np.array(im.crop(rad_box).convert("RGB")))
            cres, _ = engine.text_rec(char_crops)
            rres, _ = engine.text_rec(rad_crops)

            def first_han(text: str) -> str:
                text = re.sub(rf"[\s{re.escape(PAREN_OPEN)}{re.escape(PAREN_CLOSE)}]", "", text or "")
                for ch in text:
                    cp = ord(ch)
                    if (0x3400 <= cp <= 0x4DBF) or (0x4E00 <= cp <= 0x9FFF) or (0xF900 <= cp <= 0xFAFF):
                        return ch
                return ""

            for i, (ct, _), (rt, _) in zip(need, cres or [], rres or []):
                c = cells[i]
                c["charText"] = ct
                c["radicalText"] = rt
                ch = first_han(ct)
                rad = first_han(rt)
                if ch:
                    c["char"] = ch
                if rad:
                    c["radical"] = rad
                if ch and rad:
                    c["kind"] = "entry"
                    c["recovered"] = True
                elif ch or rad:
                    c["kind"] = "partial"
                    c["recovered"] = True
                else:
                    c["kind"] = "unparsed"

        # 页首笔画数（附录 A 每页顶部有一行「四画」「五画」等）
        header = im.crop((0, 0, im.width, int(im.height * 0.10)))
        hres, _ = engine.text_rec(np.array(header))
        header_text = " ".join(t for t, _ in (hres or []))
        stroke_headers = sorted(set(re.findall(r"[一二三四五六七八九十百]+画", header_text)))
        summary = {
            "page": page,
            "cached": False,
            "width": im.width,
            "height": im.height,
            "rows": len(bands),
            "header": header_text,
            "strokeHeaders": stroke_headers,
            "cells": len(cells),
            "entries": sum(1 for c in cells if c["kind"] == "entry"),
            "headings": [c["text"] for c in cells if c["kind"] == "heading"],
            "unparsed": sum(1 for c in cells if c["kind"] == "unparsed"),
        }
        page_summary.append(summary)
        all_cells.extend(cells)
        out_jsonl.write_text("\n".join(json.dumps(c, ensure_ascii=False) for c in cells) + "\n")
        print(f"[gf0012] p{page}：{len(bands)} 行 × 6 列，"
              f"entry {summary['entries']} / 标题 {len(summary['headings'])} / "
              f"未解析 {summary['unparsed']}")

    if args.pages == "appendix":
        (CACHE / "raw/cells.jsonl").write_text(
            "\n".join(json.dumps(c, ensure_ascii=False) for c in all_cells) + "\n")
        (CACHE / "raw/pages.json").write_text(
            json.dumps(page_summary, ensure_ascii=False, indent=2) + "\n")
        print(f"[gf0012] 合并 {len(all_cells)} 格 → {CACHE / 'raw/cells.jsonl'}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
