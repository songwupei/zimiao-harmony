# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow>=10"]
# ///
"""把 gf0012-default-review.tsv 里的格子拼成复核图。

每格显示附录 A 的原始「字（部首）」裁剪图 + 「字 旧→新 置信度 页码」，
红色边框 = 归部变化，橙色 = OCR 非 high。生成后可直接用图片查看器翻。

用法：
    uv run tools/ocr/gf0012_review_sheet.py
    uv run tools/ocr/gf0012_review_sheet.py --review ... --out ... --per-sheet 120
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT / "tools/.cache/gf0012"
DEFAULT_REVIEW = ROOT / "tools/data/radicals/gf0012-default-review.tsv"
DEFAULT_OUT = CACHE / "review"
DEFAULT_BOXES = CACHE / "raw/appendix-grid.tsv"
FONT_CANDIDATES = [
    "/usr/share/fonts/noto-cjk/NotoSansCJK-Regular.ttc",
    "/home/songwp/.fonts/office/wps-office/FZSongS_20100603.TTF",
]


def load_boxes(path: Path | None = None) -> dict[tuple[int, int, int], tuple[int, int, int, int]]:
    """从 raw/pages JSONL 或 appendix-grid.tsv 读格子 bbox。"""
    boxes = {}
    if path is not None and path.exists():
        for line in path.read_text(encoding="utf-8").splitlines()[1:]:
            p = line.split("\t")
            if len(p) < 4:
                continue
            try:
                page, row, col = int(p[0]), int(p[1]), int(p[2])
                boxes[(page, row, col)] = tuple(int(v) for v in p[3].split(","))
            except ValueError:
                continue
        return boxes
    for f in sorted((CACHE / "raw/pages").glob("p*.jsonl")):
        for line in f.read_text().splitlines():
            if not line:
                continue
            c = json.loads(line)
            boxes[(c["page"], c["row"], c["col"])] = tuple(c["bbox"])
    return boxes


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--review", type=Path, default=DEFAULT_REVIEW)
    ap.add_argument("--out", type=Path, default=DEFAULT_OUT)
    ap.add_argument("--boxes", type=Path, default=DEFAULT_BOXES,
                    help="appendix-grid.tsv；不给则读 raw/pages/*.jsonl")
    ap.add_argument("--per-sheet", type=int, default=120)
    ap.add_argument("--cols", type=int, default=6)
    ap.add_argument("--cw", type=int, default=300)
    ap.add_argument("--ch", type=int, default=96)
    args = ap.parse_args()

    rows = []
    for line in args.review.read_text().splitlines():
        if not line or line.startswith("char\t"):
            continue
        cols = line.split("\t")
        if len(cols) < 8:
            continue
        rows.append(cols)
    boxes = load_boxes(args.boxes)
    args.out.mkdir(parents=True, exist_ok=True)
    font_path = next((p for p in FONT_CANDIDATES if Path(p).exists()), None)
    font = ImageFont.truetype(font_path, 15) if font_path else ImageFont.load_default()
    image_cache: dict[int, Image.Image] = {}

    for start in range(0, len(rows), args.per_sheet):
        chunk = rows[start:start + args.per_sheet]
        lines = (len(chunk) + args.cols - 1) // args.cols
        sheet = Image.new("RGB", (args.cols * args.cw, lines * args.ch), "white")
        draw = ImageDraw.Draw(sheet)
        for i, r in enumerate(chunk):
            ch, old_rad, old_main, new_main, new_form, conf, page, row, col = r[:9]
            try:
                page_i, row_i, col_i = int(page), int(row), int(col)
            except ValueError:
                continue
            bbox = boxes.get((page_i, row_i, col_i))
            x = (i % args.cols) * args.cw
            y = (i // args.cols) * args.ch
            if bbox is None:
                draw.text((x + 4, y + 4), f"{ch} (no cell)", fill="gray", font=font)
                continue
            png = CACHE / "pages" / f"p{page_i:03d}.png"
            if not png.exists():
                draw.text((x + 4, y + 4), f"{ch} (no page)", fill="gray", font=font)
                continue
            im = image_cache.get(page_i)
            if im is None:
                im = Image.open(png).convert("RGB")
                image_cache[page_i] = im
            crop = im.crop(bbox)
            # 保持宽高比塞进 (cw-8, ch-26)
            max_w, max_h = args.cw - 8, args.ch - 28
            scale = min(max_w / crop.width, max_h / crop.height)
            crop = crop.resize((max(1, int(crop.width * scale)),
                                max(1, int(crop.height * scale))), Image.Resampling.LANCZOS)
            sheet.paste(crop, (x + 4, y + 24))
            color = "red" if new_main and old_main != new_main else (
                "orange" if conf != "high" else "lightgray")
            draw.rectangle((x, y, x + args.cw - 1, y + args.ch - 1), outline=color)
            label = f"{ch} {old_main or '?'}→{new_main or '?'} {conf} p{page_i}"
            draw.text((x + 4, y + 4), label, fill="black", font=font)
        out = args.out / f"review-{start // args.per_sheet + 1:02d}.png"
        sheet.save(out)
        print(out)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
