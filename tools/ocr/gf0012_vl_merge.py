# /// script
# requires-python = ">=3.12,<3.14"
# dependencies = []
# ///
"""把「附录定位 + 小候选」的 VL 结果整理成可复核的增补提案。

不直接改发布数据。输入：
  appendix-index.tsv          每格候选/区间（gf0012_appendix_index.py）
  appendix-target-cells.tsv   每个回退字 → 预测格（同上）
  qwen-vl-candidates.tsv      小候选跑批结果（gf0012_vl.py run --out ...）
  qwen-vl-cells.tsv           全附录 JSON 扫描结果（部首/字）
  gf0012-ocr.tsv              旧 rapidocr 结果
  gf0012.tsv                  当前最终表
  gf0012-manual.tsv           人工金标
  unihan-variants.json        Unihan 异体映射（工具缓存）

输出：
  gf0012-vl-proposal.tsv      建议新增/修正的条目（带多路证据）
  gf0012-vl-review.tsv        冲突/缺格，需要人工看图复核

判定口径（150dpi 源下的保守口径）：
  vl-high   = 模型在预测格里选中目标字（或异体） + 该格部首合法
              + OCR/正文表/人工金标至少一路旁证
  vl-medium = 模型选中目标字 + 定位一致，但只有模型自己支持
  review    = 模型没选中、候选冲突、部首非法、或无预测格
"""
from __future__ import annotations

import argparse
import json
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT / "tools/.cache/gf0012"
INDEX = CACHE / "main-raw/appendix-index.tsv"
TARGET_CELLS = CACHE / "main-raw/appendix-target-cells.tsv"
CAND = CACHE / "main-raw/qwen-vl-candidates.tsv"
SCAN = CACHE / "main-raw/qwen-vl-cells.tsv"
OCR = ROOT / "tools/data/radicals/gf0012-ocr.tsv"
MAIN_TSV = ROOT / "tools/data/radicals/gf0012-main.tsv"
FINAL = ROOT / "tools/data/radicals/gf0012.tsv"
MANUAL = ROOT / "tools/data/radicals/gf0012-manual.tsv"
VARIANTS = CACHE / "unihan-variants.json"
GROUPS = ROOT / "tools/data/radicals/gf0011-groups.json"
OUT_PROPOSAL = ROOT / "tools/data/radicals/gf0012-vl-proposal.tsv"
OUT_REVIEW = ROOT / "tools/data/radicals/gf0012-vl-review.tsv"


def read_tsv(path: Path) -> list[dict[str, str]]:
    if not path.exists():
        return []
    lines = path.read_text(encoding="utf-8").splitlines()
    if not lines:
        return []
    head = lines[0].split("\t")
    return [dict(zip(head, line.split("\t"))) for line in lines[1:] if line]


def read_manual() -> dict[str, dict]:
    out = {}
    for line in MANUAL.read_text(encoding="utf-8").splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        p = line.split("\t")
        if len(p) >= 3:
            out[p[0]] = {"main": p[1], "form": p[2],
                         "note": p[3] if len(p) > 3 else ""}
    return out


def load_variants() -> dict[str, set[str]]:
    if not VARIANTS.exists():
        return {}
    return {k: set(v) for k, v in json.loads(VARIANTS.read_text()).items()}


def form_to_mains() -> dict[str, set[str]]:
    m: dict[str, set[str]] = defaultdict(set)
    for r in read_tsv(FINAL):
        if r.get("form") and r.get("main"):
            m[r["form"]].add(r["main"])
    for r in read_manual().values():
        if r.get("form") and r.get("main"):
            m[r["form"]].add(r["main"])
    return m


def same(a: str, b: str, variants: dict[str, set[str]]) -> bool:
    if not a or not b:
        return False
    return a == b or b in variants.get(a, set()) or a in variants.get(b, set())


def load_mains() -> set[str]:
    g = json.loads(GROUPS.read_text(encoding="utf-8"))
    return {m["radical"] for m in g["main"]}


def variant_mains(mains: set[str], variants: dict[str, set[str]]) -> dict[str, set[str]]:
    """把异体/繁体写法归到主部首：戸/戶→户、兌→兑、載→载。"""
    out: dict[str, set[str]] = defaultdict(set)
    for m in mains:
        out[m].add(m)
        for v in variants.get(m, set()):
            if v not in mains:
                out[v].add(m)
    return out


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--pages", default="", help="只处理这些页，如 128-140；默认全部")
    ap.add_argument("--out", default=str(OUT_PROPOSAL))
    ap.add_argument("--review-out", default=str(OUT_REVIEW))
    args = ap.parse_args()

    pages = None
    if args.pages:
        pages = set()
        for part in args.pages.split(","):
            if "-" in part:
                a, b = part.split("-", 1)
                pages.update(range(int(a), int(b) + 1))
            else:
                pages.add(int(part))

    variants = load_variants()
    f2m = form_to_mains()
    manual = read_manual()
    final_rows = read_tsv(FINAL)
    final = {r["char"]: r for r in final_rows}
    mains = load_mains() | {r["main"] for r in final_rows if r.get("main")}
    vm = variant_mains(mains, variants)

    def radical_mains(rad: str) -> set[str]:
        if not rad:
            return set()
        return (f2m.get(rad, set()) | vm.get(rad, set())
                | ({rad} if rad in mains else set()))
    ocr = {(r["page"], r["row"], r["col"]): r for r in read_tsv(OCR)}
    main_rows = {r["char"]: r for r in read_tsv(MAIN_TSV)}
    scan = {}
    for r in read_tsv(SCAN):
        if r.get("vlChar"):
            scan[(r["page"], r["row"], r["col"])] = r
    cand = {}
    for r in read_tsv(CAND):
        if r.get("vlChar"):
            cand[(r["page"], r["row"], r["col"])] = r

    by_target: dict[str, list[dict]] = defaultdict(list)
    for r in read_tsv(TARGET_CELLS):
        if pages and int(r["page"]) not in pages:
            continue
        by_target[r["char"]].append(r)

    proposal: list[dict] = []
    review: list[dict] = []
    for ch, rows in by_target.items():
        rows.sort(key=lambda r: (int(r["candidateCount"]), int(r["cellRank"])))
        evidence = []
        for r in rows:
            key = (r["page"], r["row"], r["col"])
            c = cand.get(key, {})
            s = scan.get(key, {})
            o = ocr.get(key, {})
            cand_ch = c.get("vlChar", "")
            scan_ch = s.get("vlChar", "")
            ocr_ch = o.get("char", "")
            vl_rad = s.get("vlRadical", "")
            ocr_rad = o.get("main", "")
            vl_mains = radical_mains(vl_rad)
            ocr_mains = radical_mains(ocr_rad)
            hits = {
                "cand": same(ch, cand_ch, variants),
                "scan": same(ch, scan_ch, variants),
                "ocr": same(ch, ocr_ch, variants),
            }
            if not any(hits.values()):
                continue
            # 该格是否与本字的人工/旧部先验一致
            row = final.get(ch, {})
            prior = (manual.get(ch) or {}).get("main") or row.get("oldMain", "")
            # 优先取与先验一致的那一路印刷部首；都不一致时用 VL（归部变化项）
            if prior and prior in vl_mains:
                radicals, radical = {prior}, vl_rad
            elif prior and prior in ocr_mains:
                radicals, radical = {prior}, ocr_rad
            elif vl_mains:
                radicals, radical = vl_mains, vl_rad
            elif ocr_mains:
                radicals, radical = ocr_mains, ocr_rad
            else:
                radicals, radical = set(), ""
            radical_ok = bool(prior) and prior in radicals
            mr = main_rows.get(ch, {})
            main_table = any(same(ch, x, variants)
                             for x in (mr.get("appChar", ""), mr.get("fontChar", ""),
                                       mr.get("slowChar", "")) if x)
            evidence.append({
                "cell": key, "cand": cand_ch, "scan": scan_ch, "ocr": ocr_ch,
                "radical": radical, "radicals": radicals, "prior": prior,
                "hits": hits, "radical_ok": radical_ok,
                "main_table": main_table, "candidateCount": int(r["candidateCount"]),
            })
        if not evidence:
            review.append({"char": ch, "reason": "no-model-hit",
                           "cells": len(rows)})
            continue
        # 选证据最强的一格：两路命中 > 单路；再看候选数
        def score(e: dict):
            return (-(sum(e["hits"].values())), -int(e["radical_ok"]),
                    e["candidateCount"])
        best = sorted(evidence, key=score)[0]
        conflicts = [e for e in evidence
                     if (e["cand"] and not e["hits"]["cand"])
                     or (e["scan"] and not e["hits"]["scan"])]
        best_conflict = ((best["cand"] and not best["hits"]["cand"])
                         or (best["scan"] and not best["hits"]["scan"]))
        proposed = sorted(best["radicals"])
        model_hit = best["hits"]["cand"] or best["hits"]["scan"]
        side = best["hits"]["ocr"] or best["main_table"]
        changed = bool(best["prior"]) and best["prior"] not in best["radicals"]
        if len(proposed) != 1 or not model_hit:
            conf = "review"
            main = proposed[0] if len(proposed) == 1 else (best["prior"] or "")
        else:
            main = proposed[0]
            if changed and not manual.get(ch):
                # 归部变化必须人工确认，VL 只给 medium
                conf = "vl-medium"
            elif best_conflict and not (best["hits"]["cand"] and best["hits"]["scan"]):
                # 同一最优格里候选跑批和全扫读的字不一致 → 人工看
                conf = "review"
            elif side:
                conf = "vl-high"
            else:
                conf = "vl-medium"
        rec = {
            "char": ch, "main": main,
            # 显示附形必须是能归一到 main 的已知写法；印刷异体（戸等）退回主部首
            "form": (best["radical"] if (best["radical"] in f2m
                                        or best["radical"] == main) else main),
            "page": best["cell"][0], "row": best["cell"][1],
            "col": best["cell"][2],
            "cand": best["cand"], "scan": best["scan"], "ocr": best["ocr"],
            "radical": best["radical"], "prior": best["prior"],
            "candHit": int(best["hits"]["cand"]),
            "scanHit": int(best["hits"]["scan"]),
            "ocrHit": int(best["hits"]["ocr"]),
            "radicalOk": int(best["radical_ok"]),
            "mainTable": int(best["main_table"]),
            "candidateCount": best["candidateCount"],
            "confidence": conf,
            "note": "" if not conflicts else f"conflicts={len(conflicts)}",
        }
        if conf == "review":
            review.append({"char": ch, "reason": "conflict/radical", "cells": len(rows)})
        elif conf == "vl-medium" and changed and not manual.get(ch):
            review.append({"char": ch, "reason": "radical-changed", "cells": len(rows)})
        else:
            proposal.append(rec)

    outp = Path(args.out)
    outp.parent.mkdir(parents=True, exist_ok=True)
    cols = ["char", "main", "form", "page", "row", "col", "cand", "scan", "ocr",
            "radical", "prior", "candHit", "scanHit", "ocrHit", "radicalOk",
            "mainTable", "candidateCount", "confidence", "note"]
    with outp.open("w", encoding="utf-8") as fh:
        fh.write("\t".join(cols) + "\n")
        for r in sorted(proposal, key=lambda x: (-x["candidateCount"], x["char"])):
            fh.write("\t".join(str(r.get(k, "")) for k in cols) + "\n")

    rpath = Path(args.review_out)
    rpath.parent.mkdir(parents=True, exist_ok=True)
    with rpath.open("w", encoding="utf-8") as fh:
        fh.write("char\treason\tcells\n")
        for r in review:
            fh.write(f"{r['char']}\t{r['reason']}\t{r['cells']}\n")

    hi = sum(1 for r in proposal if r["confidence"] == "vl-high")
    med = sum(1 for r in proposal if r["confidence"] == "vl-medium")
    print(f"[merge] 提案 {len(proposal)}（vl-high {hi} / vl-medium {med}），"
          f"复核 {len(review)} → {outp} / {rpath}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
