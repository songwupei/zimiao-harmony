# /// script
# requires-python = ">=3.12,<3.14"
# dependencies = [
#   "rapidocr-onnxruntime>=1.4,<2",
#   "pillow>=10",
#   "numpy>=1.26",
# ]
# ///
"""GF 0012 正文归部表：按版面切格（不依赖整页 OCR 的单字检测）。

快速整页 OCR 会漏掉大量单字格（一页 170 字只检出 120 格），而漏掉的
正是要补的回退字。正文表版式规整，按列做横向投影切出每一个字格：

  1. 六列，每列内按 y 投影成条带；笔画小标题（`二画`）、部标题（`N X部`）
     也是条带，靠宽度/高度和 OCR 区分；
  2. 部标题上下有整列宽的横线，两条横线之间就是部标题区；页首的部标题
     没有上横线，靠「部」字识别；
  3. 笔画小标题在字格之间，标题**后面**的字属于该笔画组（正文表把标题
     印在组的末尾——实测 `一画` 后面是 2 画字，`二画` 后面是 3 画字，
     所以标题是给它**上面**那一组用的）；
  4. 其余条带全是单字格，交给下一步的字形匹配（gf0012_main_match2.py）。

输出每格：page/col/y/bbox、所属部号与主部首、笔画组（或 stroke_min）。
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

COLUMNS = [(330, 545), (650, 870), (975, 1195), (1300, 1515), (1620, 1835), (1940, 2155)]
# 页脚页码印在最外侧（奇数页右下、偶数页左下），比正文列多出 ~40px。
# 投影仍用整列（横线/部标题要完整宽度），但字格 bbox 收进正文区，
# 避免页码和字被当成同一个格。
TRIM = {0: (375, 545), 5: (1940, 2090)}
BODY_TOP = 340
BODY_BOTTOM = 3350
INK_TH = 220          # 扫描字是浅灰，小标题更浅
MERGE_GAP = 35
MAX_BAND_H = 150      # 部标题两行会合并成 ~120px
MIN_INK = 12
RULE_MIN_W = 170
RULE_MAX_H = 8
HEAD_MIN_W = 50       # 小标题「一画」整条宽 ~90；「十部」这种窄部名 ~60
SECTION_MIN_W = 50    # 部名行至少两个字（X部），单字「部」不算

CN_NUM = "一二三四五六七八九十"
ENGINE: RapidOCR | None = None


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


def detect_bands(gray: np.ndarray, x0: int, x1: int, ci: int = -1) -> list[dict]:
    ink = (gray[BODY_TOP:BODY_BOTTOM, x0:x1] < INK_TH).sum(axis=1)
    runs: list[list[int]] = []
    start: int | None = None
    for i, n in enumerate(ink):
        if n >= 2 and start is None:
            start = i
        elif n < 2 and start is not None:
            runs.append([start + BODY_TOP, i - 1 + BODY_TOP])
            start = None
    if start is not None:
        runs.append([start + BODY_TOP, BODY_BOTTOM - 1])

    merged: list[list[int]] = []
    for s, e in runs:
        if merged and s - merged[-1][1] <= MERGE_GAP:
            merged[-1][1] = e
        else:
            merged.append([s, e])

    out: list[dict] = []
    for s, e in merged:
        sub = gray[s:e + 1, x0:x1]
        m = sub < INK_TH
        n = int(m.sum())
        if n < MIN_INK or e - s + 1 > MAX_BAND_H:
            continue
        ys, xs = np.where(m)
        bx0, bx1 = x0 + int(xs.min()), x0 + int(xs.max()) + 1
        raw_w = bx1 - bx0
        tx0, tx1 = TRIM.get(ci, (x0, x1))
        bx0, bx1 = max(bx0, tx0), min(bx1, tx1)
        if bx1 - bx0 < 6:
            continue
        out.append({
            "y0": int(s), "y1": int(e + 1), "x0": bx0, "x1": bx1,
            "w": bx1 - bx0, "rawW": raw_w, "h": e - s + 1, "ink": n,
            "kind": "char", "text": "",
        })
    return out


def ocr_band(gray: np.ndarray, b: dict, x0: int, x1: int, pad: int = 50) -> tuple[str, float]:
    """标题可能超出列宽（如 `丨（亅）部`），左右留 50px。"""
    crop = gray[max(0, b["y0"] - 4):min(gray.shape[0], b["y1"] + 4),
                max(0, x0 - pad):min(gray.shape[1], x1 + pad)]
    res, _ = ENGINE.text_rec([np.array(Image.fromarray(crop).convert("RGB"))])  # type: ignore[union-attr]
    if not res:
        return "", 0.0
    return re.sub(r"\s+", "", res[0][0] or ""), float(res[0][1])


def normalize_ocr(text: str) -> str:
    """扫描件的 OCR 常把「一」认成破折号，把「丨」认成竖线。"""
    return (text.replace("—", "一").replace("–", "一")
                .replace("−", "一").replace("‐", "一")
                .replace("|", "丨").replace("I", "丨"))


def classify(b: dict) -> None:
    text = normalize_ocr(b["text"])
    b["text"] = text
    if not text:
        return
    if "部" in text and len(text) >= 2 and b["w"] >= SECTION_MIN_W:
        b["kind"] = "section"
        return
    m = re.search(rf"([{CN_NUM}]+)(?:至([{CN_NUM}]+))?画", text)
    if m and b["w"] >= HEAD_MIN_W:
        b["kind"] = "stroke"
        b["stroke"] = cn2int(m.group(1))
        b["strokeMax"] = cn2int(m.group(2)) if m.group(2) else b["stroke"]


def is_page_number(gray: np.ndarray, b: dict, x0: int, x1: int) -> bool:
    """页脚页码：正文表最下面一行之下、很窄、OCR 是纯数字。"""
    if b["y0"] < 3060 or b["w"] > 32:
        return False
    text, _ = ocr_band(gray, b, x0, x1, pad=10)
    return bool(re.fullmatch(r"\d{1,3}", text))


def main() -> int:
    global ENGINE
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
    if len(mains) != 201:
        print(f"GF0011 主部首应为 201，实际 {len(mains)}", file=sys.stderr)
        return 1

    ENGINE = RapidOCR(Global={"intra_op_num_threads": args.threads},
                      Rec={"rec_batch_num": args.batch})
    RAW_DIR.mkdir(parents=True, exist_ok=True)
    out_dir = RAW_DIR / "layout"
    out_dir.mkdir(parents=True, exist_ok=True)

    pages = parse_pages(args.pages)
    current = 0
    last_stroke = (0, 0)
    pending: list[dict] = []
    summaries: list[dict] = []
    all_cells: list[dict] = []
    all_heads: list[dict] = []

    def flush_pending(reason: str) -> None:
        # 部末最后一组没有收尾笔画标题，笔画数未知（表里最后一组会混排
        # 2–5 画字，不能拿上一标题的上界当笔画数）。
        for p in pending:
            p["stroke"] = None
            p["strokeMax"] = None
            p["strokeMin"] = None
            p["strokeUnknown"] = True
            # 末组虽无收尾标题，但笔画数不会低于最后一个标题的下界
            # （`八画以上` 后的末组是 8 画起）。
            p["strokeHintMin"] = last_stroke[0] or 1
            p["flush"] = reason
        pending.clear()

    for page in pages:
        png = render(page, args.force)
        gray = np.array(Image.open(png).convert("L"))
        page_heads: list[dict] = []

        for ci, (x0, x1) in enumerate(COLUMNS):
            bands = detect_bands(gray, x0, x1, ci)
            for b in bands:
                # 横线用未裁剪的宽度判断（首末列裁掉页码后仍要认出整列横线）
                if b.get("rawW", b["w"]) >= RULE_MIN_W and b["h"] <= RULE_MAX_H:
                    b["kind"] = "rule"
            # 条带 OCR：宽条带（标题/宽字）或特别高的条带
            for b in bands:
                if b["kind"] == "char" and (b["w"] >= HEAD_MIN_W or b["h"] >= 80):
                    b["text"], score = ocr_band(gray, b, x0, x1)
                    b["ocrScore"] = round(score, 3)
                    classify(b)

            # 部标题区
            rules = [b for b in bands if b["kind"] == "rule"]
            bounds = [BODY_TOP] + [r["y0"] for r in rules] + [BODY_BOTTOM]
            section_zones: list[tuple[int, int]] = []
            for i in range(len(bounds) - 1):
                z0, z1 = bounds[i], bounds[i + 1]
                zbands = [b for b in bands if b["kind"] != "rule"
                          and z0 - 5 <= b["y0"] and b["y1"] <= z1 + 5]
                if not zbands:
                    continue
                has_bu = any("部" in b.get("text", "") and len(b.get("text", "")) >= 2
                             for b in zbands)
                # 部标题的「部」有时 OCR 不出来（「19 冖部」只读出「一」），
                # 但标题名行比字格宽很多；用宽度兜底。笔画小标题含「画」排除。
                wide = any(b["w"] >= 85 and b["h"] >= 20 and "画" not in b.get("text", "")
                           for b in zbands)
                if has_bu or wide:
                    section_zones.append((z0, z1))
            # 无横线兜底：条带本身认出「部」
            for b in bands:
                if b["kind"] == "section" and not any(
                        z0 - 5 <= b["y0"] and b["y1"] <= z1 + 5
                        for z0, z1 in section_zones):
                    section_zones.append((b["y0"], b["y1"]))

            # 按 y 合并事件：部标题区 / 条带
            events: list[tuple[int, int, dict | None]] = []
            for z0, z1 in section_zones:
                events.append((z0, 0, None))
            for b in bands:
                events.append((b["y0"], 1, b))
            events.sort(key=lambda e: (e[0], e[1]))

            for y, _, b in events:
                if b is None:
                    flush_pending("section")
                    current = min(current + 1, 201)
                    last_stroke = (0, 0)
                    head = {"page": page, "col": ci, "y": y,
                            "num": current, "main": mains[current - 1] if current else ""}
                    page_heads.append(head)
                    all_heads.append(head)
                    continue
                if b["kind"] in ("rule", "sectionHeading"):
                    continue
                if b["kind"] == "section":
                    # 已作为 zone 处理（无横线兜底时 zone 已覆盖）
                    continue
                if any(z0 - 5 <= b["y0"] and b["y1"] <= z1 + 5 for z0, z1 in section_zones):
                    continue
                if b["kind"] == "stroke":
                    for p in pending:
                        p["stroke"] = b["stroke"]
                        p["strokeMax"] = b["strokeMax"]
                    pending.clear()
                    last_stroke = (b["stroke"], b["strokeMax"])
                    head = {"page": page, "col": ci, "y": b["y0"],
                            "stroke": b["stroke"], "strokeMax": b["strokeMax"]}
                    page_heads.append(head)
                    all_heads.append(head)
                    continue
                if is_page_number(gray, b, x0, x1):
                    continue
                cell = {
                    "page": page, "col": ci,
                    "y": b["y0"], "y1": b["y1"],
                    "x0": b["x0"], "x1": b["x1"],
                    "w": b["w"], "h": b["h"], "ink": b["ink"],
                    "num": current,
                    "main": mains[current - 1] if current else "",
                    "text": b.get("text", ""),
                    "ocrScore": b.get("ocrScore", 0),
                }
                pending.append(cell)
                all_cells.append(cell)

        # 每页快照（pending 的笔画可能下一页才定，最终以 layout-cells.jsonl 为准）
        (out_dir / f"p{page:03d}.jsonl").write_text(
            "\n".join(json.dumps(c, ensure_ascii=False) for c in all_cells
                      if c["page"] == page) + "\n")
        # 单独保存本页检测到的标题。部号以整页 OCR 的 heads/ 为准（见
        # gf0012_main_relabel.py）；这里主要保留笔画小标题的位置。
        heads_dir = RAW_DIR / "layout-heads"
        heads_dir.mkdir(parents=True, exist_ok=True)
        (heads_dir / f"p{page:03d}.jsonl").write_text(
            "\n".join(json.dumps(h, ensure_ascii=False) for h in page_heads) + "\n")
        summaries.append({
            "page": page, "current": current,
            "cells": sum(1 for c in all_cells if c["page"] == page),
            "heads": page_heads, "pending": len(pending),
        })
        print(f"[layout] p{page}: cells {summaries[-1]['cells']}, current {current}, "
              f"pending {len(pending)}, heads "
              f"{[(h.get('num'), h.get('stroke')) for h in page_heads]}")

    flush_pending("end")
    (RAW_DIR / "layout-cells.jsonl").write_text(
        "\n".join(json.dumps(c, ensure_ascii=False) for c in all_cells) + "\n")
    (RAW_DIR / "layout-heads.jsonl").write_text(
        "\n".join(json.dumps(h, ensure_ascii=False) for h in all_heads) + "\n")
    (RAW_DIR / "layout-summary.json").write_text(
        json.dumps(summaries, ensure_ascii=False, indent=2) + "\n")
    print(f"[layout] 总格数 {len(all_cells)} → {RAW_DIR / 'layout-cells.jsonl'}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
