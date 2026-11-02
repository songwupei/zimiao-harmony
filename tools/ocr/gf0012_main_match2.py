# /// script
# requires-python = ">=3.12,<3.14"
# dependencies = [
#   "pillow>=10",
#   "numpy>=1.26",
#   "scipy>=1.11",
# ]
# ///
"""正文归部表字格的字形匹配（Chamfer 距离）。

版面切格见 gf0012_main_layout.py。这里对每个字格：

  1. 按所在笔画组的笔画数取候选字（dict.json 的 strokeCounts）；
  2. 候选字用 FZSSK 渲染成 64×64 二值图，预计算距离场；
  3. 字格同样二值化，计算对称 Chamfer 距离：
        mean(D_template[cell_ink]) + mean(D_cell[template_ink])
  4. 同部/附录已确认的候选给一点加分（先验），但不压过字形证据；
  5. 取 top-k，输出分数与 margin。

输出：tools/.cache/gf0012/main-raw/main-match2.tsv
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
DICT = ROOT / "entry/src/main/resources/rawfile/strokes/dict.json"
GROUPS = ROOT / "tools/data/radicals/gf0011-groups.json"
TABLE = ROOT / "tools/data/radicals/gf0012.tsv"

FONTS = [
    "/home/songwp/.fonts/office/wps-office/FZSSK.TTF",
    "/home/songwp/.fonts/office/wps-office/FZSongS_20100603.TTF",
]
SIZE = 64
INK_TH = 230
TEMPLATE_CACHE = CACHE / "main-chamfer-templates.npz"


def glyph_mask(img: Image.Image, th: int = INK_TH, size: int = SIZE) -> np.ndarray | None:
    arr = np.array(img.convert("L"))
    m = arr < th
    ys, xs = np.where(m)
    if len(xs) == 0:
        return None
    x0, x1, y0, y1 = xs.min(), xs.max() + 1, ys.min(), ys.max() + 1
    c = Image.fromarray((m[y0:y1, x0:x1] * 255).astype(np.uint8))
    w, h = c.size
    s = min((size - 8) / w, (size - 8) / h)
    c = c.resize((max(1, int(w * s)), max(1, int(h * s))), Image.Resampling.NEAREST)
    out = Image.new("L", (size, size), 0)
    out.paste(c, ((size - c.width) // 2, (size - c.height) // 2))
    return np.array(out) > 127


def render_mask(ch: str, font: ImageFont.FreeTypeFont, size: int = SIZE) -> np.ndarray | None:
    img = Image.new("L", (size, size), 255)
    d = ImageDraw.Draw(img)
    b = d.textbbox((0, 0), ch, font=font)
    if b[2] <= b[0] or b[3] <= b[1]:
        return None
    d.text(((size - (b[2] - b[0])) / 2 - b[0],
            (size - (b[3] - b[1])) / 2 - b[1]), ch, font=font, fill=0)
    return glyph_mask(img, th=200)


def build_templates(chars_by_stroke: dict[int, list[str]]) -> dict[int, tuple[list[str], np.ndarray, np.ndarray]]:
    from scipy.ndimage import distance_transform_edt

    if TEMPLATE_CACHE.exists():
        z = np.load(TEMPLATE_CACHE, allow_pickle=False)
        if str(z["version"]) == "1":
            n = sum(len(z[f"chars_{s}"]) for s in chars_by_stroke if f"chars_{s}" in z)
            print(f"[match2] 模板缓存：{n} 字")
            return {
                s: (list(map(str, z[f"chars_{s}"])), z[f"masks_{s}"], z[f"dists_{s}"])
                for s in chars_by_stroke
                if f"chars_{s}" in z
            }
    fonts = [ImageFont.truetype(f, 56) for f in FONTS if Path(f).exists()]
    if not fonts:
        raise SystemExit("找不到 FZ 字体")
    out: dict[int, tuple[list[str], np.ndarray, np.ndarray]] = {}
    arrays: dict[str, np.ndarray] = {"version": np.array("1")}
    total = sum(len(v) for v in chars_by_stroke.values())
    done = 0
    for stroke, chars in sorted(chars_by_stroke.items()):
        kept: list[str] = []
        masks: list[np.ndarray] = []
        dists: list[np.ndarray] = []
        for ch in chars:
            best = None
            for f in fonts:
                m = render_mask(ch, f)
                if m is not None:
                    best = m
                    break
            if best is None:
                continue
            kept.append(ch)
            masks.append(best.ravel())
            dists.append(distance_transform_edt(~best).ravel())
            done += 1
        out[stroke] = (kept, np.array(masks, dtype=np.uint8),
                       np.array(dists, dtype=np.uint8))
        arrays[f"chars_{stroke}"] = np.array(kept, dtype="<U2")
        arrays[f"masks_{stroke}"] = out[stroke][1]
        arrays[f"dists_{stroke}"] = out[stroke][2]
        if done % 2000 < len(chars):
            print(f"[match2] 渲染 {done}/{total}")
    np.savez_compressed(TEMPLATE_CACHE, **arrays)
    print(f"[match2] 模板缓存 → {TEMPLATE_CACHE}")
    return out


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--cells", default=str(RAW / "layout-cells.jsonl"))
    ap.add_argument("--out", default=str(RAW / "main-match2.tsv"))
    ap.add_argument("--limit", type=int, default=0)
    args = ap.parse_args()

    cells_path = Path(args.cells)
    if not cells_path.exists():
        print(f"找不到 {cells_path}，先跑 gf0012_main_layout.py", file=sys.stderr)
        return 1

    d = json.loads(DICT.read_text())
    chars: list[str] = d["chars"]
    strokes: list[int] = d["strokeCounts"]
    radicals: list[str] = d["radicals"]
    chars_by_stroke: dict[int, list[str]] = {}
    for ch, s in zip(chars, strokes):
        if 1 <= s <= 30:
            chars_by_stroke.setdefault(s, []).append(ch)

    groups = json.loads(GROUPS.read_text())
    form_to_main: dict[str, str] = groups.get("formToMain", {})
    old_main = {}
    for ch, rad in zip(chars, radicals):
        main = form_to_main.get(rad, rad)
        if rad == "阝":
            main = "阝"  # 左右耳旁在加分时特殊处理
        old_main[ch] = main

    # 附录已确认的部（high/verified/medium）作为较强先验
    app_main: dict[str, str] = {}
    if TABLE.exists():
        for line in TABLE.read_text().splitlines()[1:]:
            p = line.split("\t")
            if len(p) >= 5 and p[4] in ("high", "verified", "medium") and p[1]:
                app_main[p[0]] = p[1]

    templates = build_templates(chars_by_stroke)
    # 每格都 astype(float32) 会把 1,000×4,096 的矩阵重复转换几万次；
    # 每个笔画组只转一次，匹配速度提高一个数量级（内存约 700MB）。
    float_templates: dict[int, tuple[list[str], np.ndarray, np.ndarray]] = {
        s: (cs, mats.astype(np.float32), dists.astype(np.float32))
        for s, (cs, mats, dists) in templates.items()
    }
    from scipy.ndimage import distance_transform_edt

    # 部内候选：旧部首或附录确认归这一部的字。部末最后一组没有笔画标题，
    # 用它来限候选；改归部的冷僻字可能不在其中，最后用字形分数兜底。
    section_chars: dict[str, set[str]] = {}
    for ch in chars:
        m = old_main.get(ch, "")
        if m:
            section_chars.setdefault(m, set()).add(ch)
        if m == "阝":
            for mm in ("邑", "阜"):
                section_chars.setdefault(mm, set()).add(ch)
        am = app_main.get(ch, "")
        if am:
            section_chars.setdefault(am, set()).add(ch)
    section_cache: dict[str, tuple[list[str], np.ndarray, np.ndarray]] = {}

    def templates_for_section(main: str):
        if main in section_cache:
            return section_cache[main]
        wanted = section_chars.get(main, set())
        all_c: list[str] = []
        all_m: list[np.ndarray] = []
        all_d: list[np.ndarray] = []
        for s, (cs, mats, dists) in templates.items():
            idx = [i for i, ch in enumerate(cs) if ch in wanted]
            if not idx:
                continue
            all_c.extend(cs[i] for i in idx)
            all_m.append(mats[idx])
            all_d.append(dists[idx])
        if not all_c:
            return None
        res = (all_c, np.concatenate(all_m), np.concatenate(all_d))
        section_cache[main] = res
        return res

    out_rows: list[dict] = []
    img_cache: dict[int, Image.Image] = {}
    cells = [json.loads(x) for x in cells_path.read_text().splitlines() if x]
    if args.limit:
        cells = cells[:args.limit]
    print(f"[match2] 待匹配 {len(cells)} 格")

    for n, c in enumerate(cells, 1):
        page = c["page"]
        im = img_cache.get(page)
        if im is None:
            im = Image.open(PAGES / f"p{page:03d}.png").convert("L")
            img_cache[page] = im
        cm = glyph_mask(im.crop((c["x0"], c["y"], c["x1"], c["y1"])))
        if cm is None or not cm.any():
            continue
        cf = cm.ravel().astype(np.float32)
        dc = distance_transform_edt(~cm).ravel().astype(np.float32)

        stroke = c.get("stroke")
        smax = c.get("strokeMax")
        if stroke:
            stroke_sets = list(range(int(stroke), int(smax or stroke) + 1))
            items_list = [(s, float_templates.get(s)) for s in stroke_sets]
        elif c.get("strokeUnknown"):
            # 末组没有收尾标题：按最后标题的下界往上放 6 画。改归部的
            # 冷僻字（桌→卜、鳪→卜）旧部首对不上，只能靠字形分；
            # 旧部首只作加分先验，不能当硬过滤。
            hint = int(c.get("strokeHintMin") or 1)
            stroke_sets = list(range(hint, hint + 7))
            items_list = [(s, float_templates.get(s)) for s in stroke_sets]
        else:
            items_list = [(s, float_templates.get(s)) for s in float_templates]
        items_list = [(s, it) for s, it in items_list if it]
        if not items_list:
            continue

        cand: list[tuple[float, str, int]] = []
        for s, items in items_list:
            cs, m, dd = items
            sc1 = (dd @ cf) / max(1, cf.sum())
            sc2 = (dc @ m.T) / np.maximum(1, m.sum(axis=1))
            score = sc1 + sc2
            # 候选 = 本部旧部首/附录已确认的字（按笔画组筛）+ 全字形前 20。
            # 字形分对复杂字不够分辨（会把整部字都认成同一个常用字），
            # 本部候选先验权重要足够大，改归部的冷僻字靠全局前 20 兜底。
            sec = section_chars.get(c["main"], set())
            order = np.argsort(score)
            global_top = {int(i) for i in order[:20]}
            sec_idx = [i for i, ch in enumerate(cs) if ch in sec]
            pick = list(dict.fromkeys(sec_idx + sorted(global_top)))
            for i in pick:
                ch = cs[int(i)]
                v = float(score[i])
                prior = 0.0
                om = old_main.get(ch, "")
                if c["main"]:
                    if om == c["main"]:
                        prior += 0.7
                    elif om == "阝" and c["main"] in ("邑", "阜"):
                        prior += 0.7
                    elif om and om != "阝" and c["main"] and om != c["main"]:
                        prior -= 0.15
                    if app_main.get(ch) == c["main"]:
                        prior += 0.3
                cand.append((v - prior, ch, s))
        cand.sort(key=lambda x: x[0])
        top = cand[:5]
        if not top:
            continue
        margin = (top[1][0] - top[0][0]) if len(top) > 1 else 9.9
        r = {
            "char": top[0][1], "main": c["main"], "num": c["num"],
            "stroke": stroke or "", "strokeMin": c.get("strokeMin") or "",
            "page": page, "col": c["col"], "y": c["y"],
            "score": round(top[0][0], 4), "margin": round(margin, 4),
            "top": ",".join(f"{ch}:{v:.2f}" for v, ch, _ in top),
            "bbox": f"{c['x0']},{c['y']},{c['x1']},{c['y1']}",
        }
        out_rows.append(r)
        if n % 500 == 0:
            print(f"[match2] {n}/{len(cells)}")

    out = Path(args.out)
    with out.open("w") as fh:
        fh.write("char\tmain\tnum\tstroke\tstrokeMin\tpage\tcol\ty\tscore\tmargin\ttop\tbbox\n")
        for r in out_rows:
            fh.write("\t".join(str(r[k]) for k in
                               ("char", "main", "num", "stroke", "strokeMin", "page", "col", "y",
                                "score", "margin", "top", "bbox")) + "\n")
    print(f"[match2] 写出 {len(out_rows)} 行 → {out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
