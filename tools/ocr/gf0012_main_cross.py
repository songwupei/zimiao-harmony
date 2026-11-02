# /// script
# requires-python = ">=3.12,<3.14"
# dependencies = [
#   "pillow>=10",
#   "numpy>=1.26",
#   "scipy>=1.11",
# ]
# ///
"""正文表字格 ↔ 附录 A 同字格的字形互认。

正文表和附录 A 是同一本书、同一套字体印的；同一个字在两处的字形几乎
一模一样（同扫描 Chamfer 距离 ~0.3–0.8），比拿 FZ 字体渲染去认字可靠得多。
对每个正文表字格，在附录 A 全部「字（部首）」格子里找最近的同形格：

  - 附录 A 该格的**字**（charOnly 重认）就是正文表这一格的字；
  - 正文表这一格所在的**部**就是它的主部首；
  - 附录 A 该格印刷的（部首）作交叉校验；
  - 同一附录格被多个正文格抢时，取 Chamfer 最小的一格，其余回退字形匹配。

输出：tools/.cache/gf0012/main-raw/main-cross.tsv
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt, label

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT / "tools/.cache/gf0012"
RAW = CACHE / "main-raw"
APP_CHARS = CACHE / "raw/appendix-chars.tsv"
APP_OCR = ROOT / "tools/data/radicals/gf0012-ocr.tsv"
APP_PAGES = CACHE / "pages"
MAIN_PAGES = CACHE / "mainpages"
REL = RAW / "relabel-cells.jsonl"
FONT = RAW / "main-match2.tsv"
OUT = RAW / "main-cross.tsv"

SIZE = 64
INK = 230


def mask(img: Image.Image, th: int = INK) -> np.ndarray | None:
    a = np.array(img.convert("L"))
    m = a < th
    # 去掉扫描噪点：小连通块会把字的墨迹 bbox 拉大，Chamfer 直接失真
    lab, n = label(m)
    if n > 0:
        sizes = np.bincount(lab.ravel())
        keep = np.zeros_like(m)
        for i in range(1, n + 1):
            if sizes[i] >= 12:
                keep |= (lab == i)
        m = keep
    ys, xs = np.where(m)
    if len(xs) == 0:
        return None
    x0, x1, y0, y1 = xs.min(), xs.max() + 1, ys.min(), ys.max() + 1
    c = Image.fromarray((m[y0:y1, x0:x1] * 255).astype(np.uint8))
    w, h = c.size
    s = min((SIZE - 8) / w, (SIZE - 8) / h)
    c = c.resize((max(1, int(w * s)), max(1, int(h * s))), Image.Resampling.NEAREST)
    out = Image.new("L", (SIZE, SIZE), 0)
    out.paste(c, ((SIZE - c.width) // 2, (SIZE - c.height) // 2))
    return np.array(out) > 127


def read_tsv(path: Path) -> list[dict]:
    if not path.exists():
        return []
    lines = path.read_text().splitlines()
    head = lines[0].split("\t")
    return [dict(zip(head, line.split("\t"))) for line in lines[1:] if line]


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--app-chars", default=str(APP_CHARS))
    args = ap.parse_args()

    # 附录字格 + 印刷部首（来自附录 OCR 的 main/rawRadical）
    app_main = {}
    for r in read_tsv(APP_OCR):
        if r.get("page") and r.get("row") and r.get("col"):
            app_main[(r["page"], r["row"], r["col"])] = r
    chars = read_tsv(Path(args.app_chars))
    entries = []
    for c in chars:
        try:
            x0, y0, x1, y1 = map(int, c["bbox"].split(","))
        except Exception:
            continue
        if x1 - x0 < 20:
            continue
        ocr = app_main.get((c["page"], c["row"], c["col"]), {})
        entries.append({
            "page": int(c["page"]), "row": c["row"], "col": c["col"],
            "bbox": (x0, y0, x1, y1), "charOnly": c["charOnly"],
            "ocrScore": float(c["score"] or 0),
            "appMain": ocr.get("main", ""), "rawRadical": ocr.get("rawRadical", ""),
        })
    print(f"[cross] 附录字格 {len(entries)}")

    # 附录字形矩阵
    img_cache: dict[int, Image.Image] = {}
    masks: list[np.ndarray] = []
    kept: list[dict] = []
    for e in entries:
        im = img_cache.get(e["page"])
        if im is None:
            png = APP_PAGES / f"p{e['page']:03d}.png"
            if not png.exists():
                continue
            im = Image.open(png).convert("L")
            img_cache[e["page"]] = im
        x0, y0, x1, y1 = e["bbox"]
        # 附录印刷更浅：阈值 245；上下留 8px，避免把字的上横切掉；
        # 右边留到 68px，括号在 ~75px 之后。
        m = mask(im.crop((x0 + 2, max(0, y0 - 20),
                          min(x1, x0 + 68), min(im.height, y1 + 20))), th=245)
        if m is None:
            continue
        e["_m"] = m
        masks.append(m.ravel())
        kept.append(e)
    M = np.stack(masks).astype(np.float32)
    D = np.stack([distance_transform_edt(~k["_m"]).ravel() for k in kept]).astype(np.float32)
    # 16×16 粗筛：先在低分辨率上取前 120 个候选，再做 64×64 Chamfer，
    # 全量 2 万格才跑得动。
    CS = 16
    coarse_m = []
    coarse_d = []
    for k in kept:
        c = Image.fromarray((k["_m"] * 255).astype(np.uint8)).resize(
            (CS, CS), Image.Resampling.NEAREST)
        cm = np.array(c) > 127
        coarse_m.append(cm.ravel())
        coarse_d.append(distance_transform_edt(~cm).ravel())
    MC = np.stack(coarse_m).astype(np.float32)
    DC = np.stack(coarse_d).astype(np.float32)
    print(f"[cross] 附录矩阵 {M.shape}，粗筛 {MC.shape}")

    font_rows = {}
    for r in read_tsv(FONT):
        font_rows[(r["page"], r["col"], r["y"])] = r
    cells = [json.loads(x) for x in REL.read_text().splitlines() if x]
    if args.limit:
        cells = cells[:args.limit]
    # 正文格全部 64×64 掩码先建好，再用 BLAS 分批算全对全 Chamfer。
    # 逐格循环在两万格 × 两万附录格时太慢；矩阵乘法一次算一批。
    main_cache: dict[int, Image.Image] = {}
    main_masks: list[np.ndarray] = []
    main_dists: list[np.ndarray] = []
    meta: list[dict] = []
    for c in cells:
        im = main_cache.get(c["page"])
        if im is None:
            im = Image.open(MAIN_PAGES / f"p{c['page']:03d}.png").convert("L")
            main_cache[c["page"]] = im
        cm = mask(im.crop((c["x0"], c["y"], c["x1"], c["y1"])))
        if cm is None:
            continue
        main_masks.append(cm.ravel())
        main_dists.append(distance_transform_edt(~cm).ravel())
        meta.append(c)
    MA = np.stack(main_masks).astype(np.float32)
    DA = np.stack(main_dists).astype(np.float32)
    main_counts = MA.sum(axis=1)
    app_counts = M.sum(axis=1)
    print(f"[cross] 正文矩阵 {MA.shape}")

    out = []
    batch = 256
    for start in range(0, len(meta), batch):
        end = min(start + batch, len(meta))
        cf = MA[start:end]
        dc = DA[start:end]
        cnt = main_counts[start:end]
        sc1 = (D @ cf.T) / np.maximum(1, cnt)          # (app, B)
        sc2 = (dc @ M.T) / np.maximum(1, app_counts)   # (B, app)
        scores = sc1.T + sc2
        best = np.argmin(scores, axis=1)
        for j in range(end - start):
            c = meta[start + j]
            bi = int(best[j])
            e = kept[bi]
            fr = font_rows.get((str(c["page"]), str(c["col"]), str(c["y"])), {})
            out.append({
                "page": c["page"], "col": c["col"], "y": c["y"],
                "num": c["num"], "main": c["main"],
                "appChar": e["charOnly"], "appScore": e["ocrScore"],
                "crossScore": round(float(scores[j, bi]), 4),
                "appPage": e["page"], "appRow": e["row"], "appCol": e["col"],
                "appMain": e["appMain"], "appRadical": e["rawRadical"],
                "fontChar": fr.get("char", ""), "fontScore": fr.get("score", ""),
                "fontMargin": fr.get("margin", ""),
            })
        if start % 2000 < batch:
            print(f"[cross] {end}/{len(meta)}")

    # 一对一：同一个附录格被多个正文格抢时，Chamfer 最小者保留
    best: dict[tuple, dict] = {}
    for r in out:
        key = (r["appPage"], r["appRow"], r["appCol"])
        if key not in best or r["crossScore"] < best[key]["crossScore"]:
            best[key] = r
    for r in out:
        key = (r["appPage"], r["appRow"], r["appCol"])
        r["unique"] = 1 if best.get(key) is r else 0

    with OUT.open("w") as fh:
        head = ["page", "col", "y", "num", "main", "appChar", "appScore", "crossScore",
                "appPage", "appRow", "appCol", "appMain", "appRadical",
                "fontChar", "fontScore", "fontMargin", "unique"]
        fh.write("\t".join(head) + "\n")
        for r in out:
            fh.write("\t".join(str(r[k]) for k in head) + "\n")
    print(f"[cross] 写出 {len(out)} 格 → {OUT}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
