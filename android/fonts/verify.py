#!/usr/bin/env python3
"""断言 Android 三档字体覆盖字苗全部可见字。

退出码 0 = 三档都 100%；1 = 有缺字或字体缺失。
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

from fontTools.ttLib import TTFont

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent  # source/
STROKES = ROOT / "entry/src/main/resources/rawfile/strokes"


def read_chars(name: str) -> list[str]:
    data = json.loads((STROKES / name).read_text(encoding="utf-8"))
    return data["chars"]


def cmap(name: str) -> set[int]:
    path = HERE / name
    if not path.exists():
        raise SystemExit(f"缺字体：{path}")
    font = TTFont(str(path), lazy=True)
    return set(font.getBestCmap())


def main() -> int:
    base = read_chars("dict.json")
    ext_a = read_chars("dict-ext-a.json")
    ext_b = read_chars("dict-ext-b.json")
    strokes = json.loads((STROKES / "dict.json").read_text(encoding="utf-8"))["hasStrokes"]
    tier0 = [c for c, has in zip(base, strokes) if has == 1]

    base_cmap = cmap("LXGW-base.ttf")
    ext_a_cmap = cmap("LXGW-extA.ttf")
    ext_b_cmap = cmap("Plangothic-ExtB.ttf")

    tiers = [
        ("默认 9,574", tier0, [base_cmap]),
        ("扩展 A 27,506", base + ext_a, [base_cmap, ext_a_cmap]),
        ("扩展 B 70,226", base + ext_a + ext_b, [base_cmap, ext_a_cmap, ext_b_cmap]),
    ]
    failed = 0
    for label, chars, cmaps in tiers:
        missing = [c for c in chars if not any(ord(c) in m for m in cmaps)]
        print(f"{label}: {len(chars)} 字，缺 {len(missing)}")
        if missing:
            failed = 1
            print("  例：" + "".join(missing[:20]))
    if failed:
        print("字体覆盖失败", file=sys.stderr)
    return failed


if __name__ == "__main__":
    sys.exit(main())
