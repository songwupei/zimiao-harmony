# /// script
# requires-python = ">=3.12,<3.14"
# dependencies = [
#   "pillow>=10",
#   "numpy>=1.26",
# ]
# ///
"""正文归部表单字格的字形复核（向量化）。

快速整页 OCR 会把形近字串掉（图/国/囿 都读成「国」）。正文表的价值在
**段落决定部首**，所以这里不靠 OCR 的字，而是：

  1. 用已解析出的 `num/main` 知道这个格子属于哪一部；
  2. 候选字 = 附录 A 里归这一部的字 + 旧数据里旧部首归这一部的字 + 部首自身；
  3. 把格子里的字形和候选字（FZ 书宋渲染）做归一化灰度相关，取最像的。

用法：
    uv run --python 3.12 tools/ocr/gf0012_main_match.py --pages 6-44
    uv run --python 3.12 tools/ocr/gf0012_main_match.py --pages 6-126
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT / "tools/.cache/gf0012"
RAW = CACHE / "main-raw"
PAGES = CACHE / "mainpages"
GROUPS = ROOT / "tools/data/radicals/gf0011-groups.json"
APPENDIX = ROOT / "tools/data/radicals/gf0012-ocr.tsv"
DICT = ROOT / "entry/src/main/resources/rawfile/strokes/dict.json"
TEMPLATE_CACHE = CACHE / "main-templates-48.npz"

FONT1 = "/home/songwp/.fonts/office/wps-office/FZSSK.TTF"
FONT2 = "/home/songwp/.fonts/office/wps-office/FZSongS_20100603.TTF"
COLUMNS = [(330, 545), (650, 870), (975, 1195), (1300, 1515), (1620, 1835), (1940, 2155)]
SIZE = 48
CELL_H = 62


def norm(img: Image.Image, size: int = SIZE) -> np.ndarray:
    a = 255 - np.array(img.convert("L"), dtype=np.float32)
    m = a > 40
    ys, xs = np.where(m)
    if len(xs) == 0:
        return np.zeros((size, size), dtype=np.float32)
    x0, x1, y0, y1 = xs.min(), xs.max() + 1, ys.min(), ys.max() + 1
    c = Image.fromarray(np.clip(a[y0:y1, x0:x1], 0, 255).astype(np.uint8))
    w, h = c.size
    s = min((size - 4) / w, (size - 4) / h)
    nw, nh = max(1, int(w * s)), max(1, int(h * s))
    c = c.resize((nw, nh), Image.Resampling.LANCZOS)
    out = Image.new("L", (size, size), 0)
    out.paste(c, ((size - nw) // 2, (size - nh) // 2))
    v = np.array(out, dtype=np.float32)
    v -= v.mean()
    n = np.linalg.norm(v)
    return v / n if n else v


def render(ch: str, font: ImageFont.FreeTypeFont, size: int = SIZE) -> Image.Image:
    img = Image.new("L", (size, size), 255)
    d = ImageDraw.Draw(img)
    b = d.textbbox((0, 0), ch, font=font)
    d.text(((size - (b[2] - b[0])) / 2 - b[0],
            (size - (b[3] - b[1])) / 2 - b[1]), ch, font=font, fill=0)
    return img


def parse_pages(spec: str) -> set[int]:
    out = set()
    for part in spec.split(","):
        if "-" in part:
            a, b = part.split("-", 1)
            out.update(range(int(a), int(b) + 1))
        else:
            out.add(int(part))
    return out


def load_templates(union: list[str]) -> dict[str, np.ndarray]:
    if TEMPLATE_CACHE.exists():
        z = np.load(TEMPLATE_CACHE, allow_pickle=False)
        chars = [str(x) for x in z["chars"]]
        vecs = z["vectors"]
        print(f"[match] 模板缓存命中：{len(chars)}")
        return {c: vecs[i] for i, c in enumerate(chars)}
    fonts = [ImageFont.truetype(f, 44) for f in (FONT1, FONT2) if Path(f).exists()]
    if not fonts:
        raise SystemExit("找不到 FZ 字体")
    out: dict[str, np.ndarray] = {}
    for i, ch in enumerate(union):
        for f in fonts:
            v = norm(render(ch, f))
            if np.abs(v).sum() > 0:
                out[ch] = v.astype(np.float32)
                break
        if (i + 1) % 2000 == 0:
            print(f"[match] 渲染 {i + 1}/{len(union)}")
    chars = list(out)
    np.savez_compressed(TEMPLATE_CACHE, chars=np.array(chars, dtype="<U2"),
                        vectors=np.stack([out[c] for c in chars]))
    print(f"[match] 模板渲染 {len(chars)} → {TEMPLATE_CACHE}")
    return out


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--pages", default="6-126")
    args = ap.parse_args()
    wanted = parse_pages(args.pages)

    groups = json.loads(GROUPS.read_text())
    main_names = [m["radical"] for m in groups["main"]]
    form_to_main = groups.get("formToMain", {})

    candidates = {m: {m} for m in main_names}

    def add(ch: str, main: str):
        if ch and main in candidates and 0x4e00 <= ord(ch) <= 0x9fa5:
            candidates[main].add(ch)

    if APPENDIX.exists():
        for line in APPENDIX.read_text().splitlines()[1:]:
            p = line.split("\t")
            if len(p) >= 2:
                add(p[0], p[1])
    d = json.loads(DICT.read_text())
    for ch, rad in zip(d["chars"], d["radicals"]):
        add(ch, form_to_main.get(rad, rad))

    union = sorted({c for s in candidates.values() for c in s})
    print(f"[match] 候选字 {len(union)}，部 {len(candidates)}")
    templates = load_templates(union)

    # 收集格子并按部号分组；同一 (page,col,~y) 只留一个
    by_main: dict[str, list[dict]] = {}
    seen = set()
    for f in sorted(RAW.glob("p*.jsonl")):
        if not re.match(r"p\d{3}\.jsonl$", f.name):
            continue
        page = int(f.stem[1:])
        if page not in wanted:
            continue
        for line in f.read_text().splitlines():
            if not line:
                continue
            c = json.loads(line)
            main = c.get("main", "")
            if main not in candidates:
                continue
            key = (c["page"], c["col"], round(c["y"] / 20))
            if key in seen:
                continue
            seen.add(key)
            by_main.setdefault(main, []).append(c)
    total = sum(len(v) for v in by_main.values())
    print(f"[match] 待复核 {total} 格，{len(by_main)} 部")

    out: list[dict] = []
    img_cache: dict[int, Image.Image] = {}
    for main, cells in by_main.items():
        chars = [c for c in candidates[main] if c in templates]
        if not chars:
            continue
        T = np.stack([templates[c] for c in chars]).reshape(len(chars), -1)
        char_idx = {c: i for i, c in enumerate(chars)}
        V = []
        valid = []
        for c in cells:
            png = PAGES / f"p{c['page']:03d}.png"
            if not png.exists():
                continue
            im = img_cache.get(c["page"])
            if im is None:
                im = Image.open(png).convert("RGB")
                img_cache[c["page"]] = im
            bbox = c.get("bbox")
            if bbox:
                bx0, by0, bx1, by1 = bbox
                crop = im.crop((max(0, bx0 - 4), max(0, by0 - 4),
                                min(im.width, bx1 + 4), min(im.height, by1 + 4)))
            else:
                x0, x1 = COLUMNS[c["col"]]
                crop = im.crop((x0, max(0, c["y"] - 5), x1,
                                min(im.height, c["y"] + CELL_H)))
            v = norm(crop)
            if not v.any():
                continue
            V.append(v)
            valid.append(c)
        if not V:
            continue
        V = np.stack(V).reshape(len(valid), -1)
        scores = T @ V.T  # C × N
        best = scores.argmax(axis=0)
        for j, c in enumerate(valid):
            ch = chars[int(best[j])]
            bs = float(scores[best[j], j])
            fast = c.get("char", "")
            fs = -1.0
            if fast in templates and fast in char_idx:
                fs = float(scores[char_idx[fast], j])
            out.append({
                "char": ch, "main": main, "num": c["num"],
                "page": c["page"], "col": c["col"], "y": c["y"],
                "templateScore": round(bs, 4),
                "fastChar": fast,
                "fastScore": round(fs, 4) if fs >= 0 else "",
                "score": c.get("score", ""),
                "merged": c.get("merged", 0),
            })
        print(f"[match] {main}: {len(valid)} 格 / 候选 {len(chars)}")

    outpath = RAW / "main-match.tsv"
    with outpath.open("w") as fh:
        fh.write("char\tmain\tnum\tpage\tcol\ty\ttemplateScore\tfastChar\tfastScore\tscore\tmerged\n")
        for r in out:
            fh.write("\t".join(str(r[k]) for k in
                               ("char", "main", "num", "page", "col", "y",
                                "templateScore", "fastChar", "fastScore", "score", "merged")) + "\n")
    print(f"[match] 写出 {len(out)} 行 → {outpath}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
