# /// script
# requires-python = ">=3.12,<3.14"
# dependencies = [
#   "pillow>=10",
#   "numpy>=1.26",
#   "scipy>=1.11",
# ]
# ///
"""正文表同一部内的「笔画序」序列对齐。

正文表每一部把该部的字按笔画序排列；我们已经知道这一格的**部**（版面
标题），但复杂字的字形匹配会串。这里利用顺序：

  1. 候选字 = 旧部首/附录归这一部的字 + 该格字形匹配的前 10（改归部冷僻字）；
  2. 候选按 (笔画数, 笔画类型串) 排序（cnchar-order 的具体笔画名归一化，
     hanzi-writer 中轴几何兜底）；
  3. 字格按正文表阅读顺序排列；同部内做单调序列对齐（DP），
     发射分数 = Chamfer 字形分 + 旧部/附录/同形互认的加分；
  4. 回溯得到每格的字；对齐不上的格回退字形匹配 top-1。

输出：tools/.cache/gf0012/main-raw/section-align.tsv
"""
from __future__ import annotations

import argparse
import json
import sys
from collections import defaultdict
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT / "tools/.cache/gf0012"
RAW = CACHE / "main-raw"
DICT = ROOT / "entry/src/main/resources/rawfile/strokes/dict.json"
GROUPS = ROOT / "tools/data/radicals/gf0011-groups.json"
CNCHAR = ROOT / "tools/data/radicals/cnchar-stroke-order.tsv"
MEDIAN = CACHE / "stroke-order.tsv"
TEMPLATES = CACHE / "main-chamfer-templates.npz"
APPENDIX = ROOT / "tools/data/radicals/gf0012.tsv"
CROSS = RAW / "main-cross.tsv"
MATCH = RAW / "main-match2.tsv"
REL = RAW / "relabel-cells.jsonl"
OUT = RAW / "section-align.tsv"
SIZE = 64
INK = 230


def mask(img: Image.Image, th: int = INK) -> np.ndarray | None:
    a = np.array(img.convert("L"))
    m = a < th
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
    ap.add_argument("--section", type=int, default=0)
    ap.add_argument("--out", default=str(OUT))
    args = ap.parse_args()

    groups = json.loads(GROUPS.read_text())
    mains = [m["radical"] for m in groups["main"]]
    form_to_main = groups.get("formToMain", {})
    d = json.loads(DICT.read_text())
    chars = d["chars"]
    stroke_count = {ch: s for ch, s in zip(chars, d["strokeCounts"])}
    old_main = {}
    for ch, rad in zip(chars, d["radicals"]):
        old_main[ch] = "阝" if rad == "阝" else form_to_main.get(rad, rad)
    app_main = {}
    for r in read_tsv(APPENDIX):
        if r.get("confidence") in ("high", "verified", "medium") and r.get("main"):
            app_main[r["char"]] = r["main"]
    # 笔画序 key：cnchar 优先，hanzi-writer 中轴兜底
    key = {}
    for r in read_tsv(CNCHAR):
        key[r["char"]] = (int(r["count"]), r["types"])
    for r in read_tsv(MEDIAN):
        key.setdefault(r["char"], (int(r["count"]), r["types"]))
    # 附录印刷部首
    app_cell_main = {}
    for r in read_tsv(ROOT / "tools/data/radicals/gf0012-ocr.tsv"):
        if r.get("page") and r.get("row") and r.get("col"):
            app_cell_main[(r["page"], r["row"], r["col"])] = r.get("main", "")

    # 正文格、同形互认、字形 top
    cells = [json.loads(x) for x in REL.read_text().splitlines() if x]
    cross = {(r["page"], r["col"], r["y"]): r for r in read_tsv(CROSS)}
    font_top = {}
    for r in read_tsv(MATCH):
        tops = []
        for part in (r.get("top") or "").split(","):
            if ":" in part:
                ch = part.split(":")[0]
                tops.append(ch)
        font_top[(str(r["page"]), str(r["col"]), str(r["y"]))] = tops

    z = np.load(TEMPLATES, allow_pickle=False)
    chars_by_stroke = {}
    for s in range(1, 31):
        if f"chars_{s}" in z:
            chars_by_stroke[s] = (list(map(str, z[f"chars_{s}"])),
                                  z[f"masks_{s}"].astype(np.float32),
                                  z[f"dists_{s}"].astype(np.float32))

    by_section = defaultdict(list)
    for c in cells:
        by_section[c["num"]].append(c)
    for sec in by_section:
        by_section[sec].sort(key=lambda c: (c["page"], c["col"], c["y"]))

    out = []
    sections = [args.section] if args.section else sorted(by_section)
    for sec in sections:
        cs = by_section.get(sec)
        if not cs:
            continue
        M = mains[sec - 1]
        # 候选：附录已确认归本部的 + 旧部首归本部且附录没有改判的；
        # 再加同形互认的字和字形很强（margin 大）的 top-1。
        # 以前把每格字形前 10 全加进来，2,000+ 候选里大半是串出来的常用字，
        # DP 反而被噪声带偏。
        def is_cand(ch):
            am = app_main.get(ch)
            if am == M:
                return True
            if am and am != M:
                return False
            return old_main.get(ch) == M
        cand = {ch for ch in chars if is_cand(ch)}
        for c in cs:
            cr = cross.get((str(c["page"]), str(c["col"]), str(c["y"])))
            if cr and cr.get("appChar") and cr.get("appChar") in stroke_count:
                cand.add(cr["appChar"])
            ft = font_top.get((str(c["page"]), str(c["col"]), str(c["y"])), [])
            if ft:
                cand.add(ft[0])
        def sk(ch):
            s = stroke_count.get(ch, 0)
            k = key.get(ch)
            types = k[1] if k and k[0] == s else "~"
            return (s, types, ch)
        clist = sorted(cand, key=sk)
        if not clist:
            continue
        # 字格掩码
        imgs = {}
        cmasks = []
        valid = []
        for c in cs:
            im = imgs.get(c["page"])
            if im is None:
                im = Image.open(CACHE / f"mainpages/p{c['page']:03d}.png").convert("L")
                imgs[c["page"]] = im
            m = mask(im.crop((c["x0"], c["y"], c["x1"], c["y1"])))
            if m is None:
                m = np.zeros((SIZE, SIZE), bool)
            cmasks.append(m.ravel())
            valid.append(c)
        CM = np.stack(cmasks).astype(np.float32)
        Ccnt = CM.sum(axis=1)
        CD = np.stack([distance_transform_edt(~m).ravel() for m in cmasks]).astype(np.float32)
        # 候选模板（按笔画分组取）
        T = np.zeros((len(clist), SIZE * SIZE), np.float32)
        TD = np.zeros((len(clist), SIZE * SIZE), np.float32)
        have = np.zeros(len(clist), bool)
        pos = {s: {ch: i for i, ch in enumerate(items[0])} for s, items in chars_by_stroke.items()}
        for j, ch in enumerate(clist):
            s = stroke_count.get(ch, 0)
            items = chars_by_stroke.get(s)
            if not items or ch not in pos[s]:
                continue
            idx = pos[s][ch]
            T[j] = items[1][idx]
            TD[j] = items[2][idx]
            have[j] = True
        # 字形分：cell × candidate
        sc1 = (TD @ CM.T) / np.maximum(1, Ccnt)            # cand × cell
        sc2 = (CD @ T.T) / np.maximum(1, T.sum(axis=1))    # cell × cand
        font = sc1.T + sc2
        # 加分：旧部/附录/同形互认/字形 top
        bonus = np.zeros_like(font)
        for i, c in enumerate(valid):
            cr = cross.get((str(c["page"]), str(c["col"]), str(c["y"])))
            ft = font_top.get((str(c["page"]), str(c["col"]), str(c["y"])), [])
            sc = c.get("stroke")
            smax = c.get("strokeMax") or sc
            for j, ch in enumerate(clist):
                b = 0.0
                if old_main.get(ch) == M:
                    b += 0.4
                if app_main.get(ch) == M:
                    b += 0.6
                if cr and cr.get("appChar") == ch:
                    b += 1.0
                if ft and ft[0] == ch:
                    b += 0.3
                if sc and not (int(sc) - 1 <= stroke_count.get(ch, 0) <= int(smax) + 1):
                    b -= 2.0
                bonus[i, j] = b
        emit = bonus - font
        # 单调 DP（允许跳过格子/候选）；skip-candidate 用 prefix max 向量化
        n, m = emit.shape
        gap = -0.8
        dp = np.full((n + 1, m + 1), -1e9, np.float32)
        back = np.zeros((n + 1, m + 1), np.int8)
        dp[0, 0] = 0
        for j in range(1, m + 1):
            dp[0, j] = dp[0, j - 1] + gap
            back[0, j] = 2
        ar = np.arange(m + 1, dtype=np.float32)
        for i in range(1, n + 1):
            prev = dp[i - 1]
            match = prev[:-1] + emit[i - 1]
            skip_cell = prev[1:] + gap
            dp[i, 1:] = np.maximum(match, skip_cell)
            back[i, 1:] = np.where(match >= skip_cell, 0, 1)
            dp[i, 0] = dp[i - 1, 0] + gap
            back[i, 0] = 1
            run = np.maximum.accumulate(dp[i] - gap * ar)
            cand2 = gap * ar + np.concatenate(([-1e9], run[:-1]))
            take = cand2 > dp[i]
            dp[i] = np.where(take, cand2, dp[i])
            back[i] = np.where(take, 2, back[i])
        # 回溯
        assign = {}
        i, j = n, m
        while i > 0 and j > 0:
            b = back[i, j]
            if b == 0:
                assign[i - 1] = j - 1
                i -= 1
                j -= 1
            elif b == 1:
                i -= 1
            else:
                j -= 1
        for i, c in enumerate(valid):
            cr = cross.get((str(c["page"]), str(c["col"]), str(c["y"])), {})
            ft = font_top.get((str(c["page"]), str(c["col"]), str(c["y"])), [])
            if i in assign:
                ch = clist[assign[i]]
                out.append({"page": c["page"], "col": c["col"], "y": c["y"],
                            "num": sec, "main": M, "char": ch,
                            "score": round(float(emit[i, assign[i]]), 3),
                            "candRank": assign[i], "source": "align",
                            "appChar": cr.get("appChar", ""), "fontChar": ft[0] if ft else ""})
            else:
                out.append({"page": c["page"], "col": c["col"], "y": c["y"],
                            "num": sec, "main": M, "char": ft[0] if ft else "",
                            "score": "", "candRank": "", "source": "font",
                            "appChar": cr.get("appChar", "")})
        print(f"[align] 部 {sec} {M}: cells {n}, cand {m}, aligned {len(assign)}")

    outp = Path(args.out)
    with outp.open("w") as fh:
        head = ["page", "col", "y", "num", "main", "char", "score", "candRank", "source", "appChar", "fontChar"]
        fh.write("\t".join(head) + "\n")
        for r in out:
            fh.write("\t".join(str(r.get(k, "")) for k in head) + "\n")
    print(f"[align] 写出 {len(out)} 格 → {outp}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
