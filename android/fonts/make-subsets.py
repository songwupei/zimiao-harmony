#!/usr/bin/env python3
"""按字苗字表生成 Android 端的三个字体子集。

用法：
    python3 android/fonts/make-subsets.py \
        --lxgw /path/to/LXGWWenKai-Regular.ttf \
        --plangothic /path/to/PlangothicP1-Regular.ttf

生成：LXGW-base.ttf（基础区 20,945）、LXGW-extA.ttf（扩展 A 6,561）、
      Plangothic-ExtB.ttf（扩展 B 42,720）。
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path

from fontTools.subset import Options, Subsetter
from fontTools.ttLib import TTFont

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent  # source/
STROKES = ROOT / "entry/src/main/resources/rawfile/strokes"


def read_chars(name: str) -> list[str]:
    data = json.loads((STROKES / name).read_text(encoding="utf-8"))
    return data["chars"]


def subset(src: Path, chars: list[str], out: Path) -> None:
    font = TTFont(str(src))
    options = Options()
    options.layout_features = ["*"]
    options.name_IDs = ["*"]
    options.name_legacy = True
    options.name_languages = ["*"]
    options.symbol_cmap = True
    options.legacy_cmap = True
    options.notdef_glyph = True
    options.notdef_outline = True
    options.recommended_glyphs = True
    options.glyph_names = True
    # FFTM 是 FontForge 时间戳表，子集工具不认识；丢掉不影响渲染。
    options.drop_tables.add("FFTM")

    subsetter = Subsetter(options=options)
    subsetter.populate(text="".join(chars))
    subsetter.subset(font)
    font.save(str(out))
    print(f"{out.name}: {len(chars)} chars, {len(font.getGlyphOrder())} glyphs, {out.stat().st_size} bytes")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--lxgw", required=True, type=Path)
    ap.add_argument("--plangothic", required=True, type=Path)
    ap.add_argument("--out", type=Path, default=HERE)
    args = ap.parse_args()

    base = read_chars("dict.json")
    ext_a = read_chars("dict-ext-a.json")
    ext_b = read_chars("dict-ext-b.json")

    args.out.mkdir(parents=True, exist_ok=True)
    subset(args.lxgw, base, args.out / "LXGW-base.ttf")
    subset(args.lxgw, ext_a, args.out / "LXGW-extA.ttf")
    subset(args.plangothic, ext_b, args.out / "Plangothic-ExtB.ttf")


if __name__ == "__main__":
    main()
