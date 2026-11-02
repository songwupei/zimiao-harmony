# /// script
# requires-python = ">=3.12,<3.14"
# dependencies = [
#   "rapidocr-onnxruntime>=1.4,<2",
#   "pillow>=10",
#   "numpy>=1.26",
# ]
# ///
"""正文归部表的部标题/笔画标题快速抽取（整页检测 + 只识别标题框）。

整页 OCR 的识别很慢（一页 130 个框），但正文表只需要读：
  - 部标题：`N X部`（数字 + 部首名 + 部）
  - 笔画小标题：`N画` / `N至M画` / `N画以上`

先做整页检测拿到文字框，只把「宽框（标题/宽字）」和「宽框附近 160px 内的
窄框（部号数字）」送去识别，约 30–40 框/页，速度提高 3 倍以上。
输出：tools/.cache/gf0012/main-raw/heads/pNNN.jsonl
"""
from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
import time
from pathlib import Path

import numpy as np
from PIL import Image
from rapidocr_onnxruntime import RapidOCR

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT / "tools/.cache/gf0012"
PDF = CACHE / "source/gf0012.pdf"
PAGES_DIR = CACHE / "mainpages"
HEADS_DIR = CACHE / "main-raw/heads"
GROUPS = ROOT / "tools/data/radicals/gf0011-groups.json"

BASE_WIDTH = 2481.0
COLUMNS = [(330, 545), (650, 870), (975, 1195), (1300, 1515), (1620, 1835), (1940, 2155)]
CN = "一二三四五六七八九十"
NUM_RE = re.compile(r"^\d{1,3}$")
STROKE_RE = re.compile(rf"([{CN}]+)(?:至([{CN}]+))?画")


def parse_pages(spec: str) -> list[int]:
    out: list[int] = []
    for part in spec.split(","):
        if "-" in part:
            a, b = part.split("-", 1)
            out.extend(range(int(a), int(b) + 1))
        else:
            out.append(int(part))
    return sorted(set(out))


def cn2int(s: str) -> int:
    if not s:
        return 0
    if s == "十":
        return 10
    if "十" in s:
        x, y = s.split("十", 1)
        return (cn2int(x) if x else 1) * 10 + (cn2int(y) if y else 0)
    return "一二三四五六七八九".index(s) + 1 if s in "一二三四五六七八九" else 0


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


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--pages", default="6-126")
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--threads", type=int, default=8)
    ap.add_argument("--batch", type=int, default=32)
    args = ap.parse_args()

    if not PDF.exists():
        print(f"找不到 PDF：{PDF}", file=sys.stderr)
        return 1
    groups = json.loads(GROUPS.read_text())
    mains = [m["radical"] for m in groups["main"]]
    main_index = {name: i + 1 for i, name in enumerate(mains)}
    form_index = {}
    for form, main in groups.get("formToMain", {}).items():
        if main in main_index:
            form_index.setdefault(form, main_index[main])

    engine = RapidOCR(Global={"intra_op_num_threads": args.threads},
                      Rec={"rec_batch_num": args.batch})
    HEADS_DIR.mkdir(parents=True, exist_ok=True)
    pages = parse_pages(args.pages)
    current = 0
    t_all = time.time()

    for page in pages:
        png = render(page, args.force)
        im = Image.open(png).convert("RGB")
        # 检测在 0.8 倍图上做（快 2 倍，标题框数量基本不变），
        # 识别仍用原图裁剪，保证数字/小部首的清晰度。
        scale = 0.8
        small = im.resize((int(im.width * scale), int(im.height * scale)))
        det, _ = engine.text_det(np.array(small))
        if det is None or len(det) == 0:
            (HEADS_DIR / f"p{page:03d}.jsonl").write_text("")
            continue
        boxes = []
        for b in det:
            x0, y0 = float(b[:, 0].min()) / scale, float(b[:, 1].min()) / scale
            x1, y1 = float(b[:, 0].max()) / scale, float(b[:, 1].max()) / scale
            # 页眉的运行标题（`一部 丨部 丿部`）不是正文里的部标题，切掉
            if y0 < 350 or y0 > 3300:
                continue
            boxes.append({"x0": x0, "y0": y0, "x1": x1, "y1": y1,
                          "w": x1 - x0, "h": y1 - y0,
                          "col": column_of(x0, x1)})
        wide = [b for b in boxes if b["w"] >= 55]
        sel = []
        for b in boxes:
            if b["w"] >= 55:
                sel.append(b)
                continue
            # 窄框（部号数字）只在宽框附近 160px 内才识别
            for c in wide:
                if abs(b["x0"] - c["x0"]) < 280 and (
                        0 <= c["y0"] - b["y1"] <= 160 or 0 <= b["y0"] - c["y1"] <= 160):
                    sel.append(b)
                    break
        if not sel:
            (HEADS_DIR / f"p{page:03d}.jsonl").write_text("")
            continue
        crops = [np.array(im.crop((max(0, int(b["x0"]) - 10), max(0, int(b["y0"]) - 8),
                                   min(im.width, int(b["x1"]) + 10),
                                   min(im.height, int(b["y1"]) + 8)))) for b in sel]
        res, _ = engine.text_rec(crops)
        for b, (text, score) in zip(sel, res or []):
            b["text"] = re.sub(r"\s+", "", text or "")
            b["score"] = round(float(score), 4)

        # 部标题：含「部」且至少两个字符；同一标题可能被拆成「部」「X部」两框。
        # 只读出「部」一个字的框，如果附近有部号数字，也当作部标题（编号会补上）。
        def near_number(b):
            return any(o is not b and o["col"] == b["col"] and NUM_RE.match(o["text"])
                       and (0 <= b["y0"] - o["y1"] <= 180 or 0 <= o["y0"] - b["y1"] <= 180)
                       for o in sel)
        sec_boxes = [b for b in sel if "部" in b["text"]
                     and (len(b["text"]) >= 2 or near_number(b))]
        # 合并同一列 y 相近的部标题框
        sec_boxes.sort(key=lambda b: (b["col"], b["y0"]))
        merged = []
        for b in sec_boxes:
            if merged and merged[-1]["col"] == b["col"] and abs(b["y0"] - merged[-1]["y0"]) <= 100:
                m = merged[-1]
                m["parts"].append([int(b["x0"]), int(b["y0"]), int(b["x1"]), int(b["y1"])])
                m["text"] += b["text"]
                m["y0"] = min(m["y0"], b["y0"])
                m["y1"] = max(m["y1"], b["y1"])
            else:
                merged.append({**b, "parts": [[int(b["x0"]), int(b["y0"]),
                                               int(b["x1"]), int(b["y1"])]]})

        heads = []
        for m in merged:
            # 部号：标题框内的数字，或同列上下 180px 内的数字框
            num_ocr = 0
            digits = re.findall(r"\d{1,3}", m["text"])
            if digits:
                num_ocr = int(digits[0])
            if not (1 <= num_ocr <= 201):
                for b in sel:
                    if b["col"] != m["col"] or not NUM_RE.match(b["text"]):
                        continue
                    dy = m["y0"] - b["y1"]
                    if 0 <= dy <= 180 or 0 <= b["y0"] - m["y1"] <= 180:
                        num_ocr = int(b["text"])
                        m["parts"].append([int(b["x0"]), int(b["y0"]), int(b["x1"]), int(b["y1"])])
                        break
            # 部名：标题文字里的主部首字
            name_num = 0
            for ch in m["text"]:
                if ch in main_index:
                    name_num = main_index[ch]
                    break
                if ch in form_index:
                    name_num = form_index[ch]
                    break
            expected = current + 1
            if 1 <= num_ocr <= 201 and current < num_ocr <= current + 6:
                num = num_ocr
            elif name_num and current < name_num <= current + 6:
                num = name_num
            elif name_num and name_num == expected:
                num = expected
            else:
                num = expected
            if num > current + 1:
                print(f"[heads] p{page}: 跳部 {current + 1}..{num - 1}")
            current = min(num, 201)
            heads.append({"page": page, "col": m["col"], "y": int(m["y0"]),
                          "num": current, "main": mains[current - 1],
                          "text": m["text"], "numOcr": num_ocr, "parts": m["parts"]})

        # 笔画标题：文字里带「画」
        for b in sel:
            if "画" not in b["text"] or "部" in b["text"]:
                continue
            heads.append({"page": page, "col": b["col"], "y": int(b["y0"]),
                          "y1": int(b["y1"]), "text": b["text"],
                          "bbox": [int(b["x0"]), int(b["y0"]), int(b["x1"]), int(b["y1"])]})

        heads.sort(key=lambda h: (h["col"], h["y"]))
        (HEADS_DIR / f"p{page:03d}.jsonl").write_text(
            "\n".join(json.dumps(h, ensure_ascii=False) for h in heads) + "\n")
        print(f"[heads] p{page}: {len(heads)} 标题, current {current}, "
              f"{len(heads)} 框, {time.time() - t_all:.0f}s")

    print(f"[heads] 完成 {len(pages)} 页, 最后部号 {current}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
