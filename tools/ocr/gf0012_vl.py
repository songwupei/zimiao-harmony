# /// script
# requires-python = ">=3.12,<3.14"
# dependencies = [
#   "httpx>=0.27",
#   "pillow>=10",
#   "numpy>=1.26",
# ]
# ///
"""GF 0012 单字格的 Qwen-VL 候选约束识别 / 校准 / 批量跑。

设计原则（与 TODO-QWEN-VL.md 一致）：
  - 默认只做「从候选里选一个」，候选由现有 GF 0012 数据生成，兜住幻觉；
  - 自由识别只作为候选全不中时的兜底；
  - 每格结果落 TSV，可断点续跑；不直接改发布数据。

用法：
  # 1) 连通性/看图样张
  uv run --python 3.12 tools/ocr/gf0012_vl.py probe \
      --image /tmp/crop.png --prompt "只输出图中汉字"

  # 2) 正文 high 格校准（200 格，1 并发）
  uv run --python 3.12 tools/ocr/gf0012_vl.py calibrate-main \
      --limit 200 --concurrency 1

  # 3) 批量跑目标格（输入 TSV 见 README/脚本内说明）
  uv run --python 3.12 tools/ocr/gf0012_vl.py run \
      --targets tools/.cache/gf0012/vl-targets.tsv --concurrency 1

环境变量：
  QWEN_BASE_URL  默认 http://172.16.10.34:8000/v1
  QWEN_MODEL     默认 qwen3-vl-32b
  QWEN_API_KEY   优先；否则读 CWGS_QWEN_API_KEY
"""
from __future__ import annotations

import argparse
import base64
import json
import os
import random
import re
import sys
import time
from collections import Counter, defaultdict
from concurrent.futures import ThreadPoolExecutor, as_completed
from dataclasses import dataclass
from pathlib import Path

import httpx
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT / "tools/.cache/gf0012"
MAINPAGES = CACHE / "mainpages"
APPENDIX_PAGES = CACHE / "pages"
MAIN_TSV = ROOT / "tools/data/radicals/gf0012-main.tsv"
GF0012_TSV = ROOT / "tools/data/radicals/gf0012.tsv"
OCR_TSV = ROOT / "tools/data/radicals/gf0012-ocr.tsv"
DICT = ROOT / "entry/src/main/resources/rawfile/strokes/dict.json"
OUT_CELLS = CACHE / "main-raw/qwen-vl-cells.tsv"
CALIB_MD = ROOT / "tools/data/radicals/qwen-vl-calibration.md"
CALIB_TSV = CACHE / "main-raw/qwen-vl-calibration.tsv"

BASE_URL = os.environ.get("QWEN_BASE_URL", "http://172.16.10.34:8000/v1").rstrip("/")
MODEL = os.environ.get("QWEN_MODEL", "qwen3-vl-32b")
API_KEY = os.environ.get("QWEN_API_KEY") or os.environ.get("CWGS_QWEN_API_KEY", "")
PROMPT_VERSION = "v1"
# 上传图压缩：256px 长边 + JPEG q85。150dpi 源字本身只有 ~40px，
# 再大只是给视觉编码器灌像素；压小后 payload ~2–4KB，显著降低显存峰值。
IMAGE_LONG_EDGE = int(os.environ.get("QWEN_IMAGE_LONG_EDGE", "256"))
IMAGE_QUALITY = int(os.environ.get("QWEN_JPEG_QUALITY", "85"))
HAN = re.compile(r"[一-鿿]")
NONE_RE = re.compile(r"NONE|none|None|无法|看不清")

PROMPT_FREE = (
    "这是《GF 0012-2009》扫描件中的一个汉字单字格（可能是冷僻字或异体字）。"
    "请逐字转录图中字形，不要做简繁转换。只输出这个汉字；看不清输出 NONE。"
    "不要解释，不要标点。"
)
PROMPT_CAND = (
    "你在校对《GF 0012-2009》正文归部表的扫描件字格。图中是一个汉字（单字）。\n"
    "它属于第 {num} 部「{main}」。\n"
    "候选字（按笔画数排序）：{candidates}\n"
    "只输出图中字对应的候选字（一个汉字）；如果图中字不在候选里，输出 NONE。"
    "不要解释，不要标点。"
)
PROMPT_APPENDIX = (
    "这是《GB13000.1字符集汉字部首归部表》附录 A 的一格，格式是“字（部首）”。\n"
    "请只输出 JSON：{\"char\":\"…\",\"radical\":\"…\"}\n"
    "char 是括号前的字，radical 是括号里的部首。按图中字形逐字转录，"
    "不要做简繁转换；看不清输出 NONE。不要输出其它内容。"
)
PROMPT_CAND_APP = (
    "这是《GF 0012-2009》附录 A 的一格，格式是“字（部首）”。图中括号前的字是候选之一。\n"
    "候选字（按附录笔画序）：{candidates}\n"
    "只输出图中字对应的候选字（一个汉字）；如果都不像，输出 NONE。"
    "不要解释，不要标点。"
)


# ---------------------------------------------------------------- data helpers

def read_tsv(path: Path) -> list[dict[str, str]]:
    if not path.exists():
        return []
    lines = path.read_text(encoding="utf-8").splitlines()
    if not lines:
        return []
    head = lines[0].split("\t")
    return [dict(zip(head, line.split("\t"))) for line in lines[1:] if line]


@dataclass
class DictInfo:
    chars: list[str]
    main: list[str]
    old_main: dict[str, str]
    stroke: list[int]
    has_strokes: list[int]
    index: dict[str, int]


def load_dict_info() -> DictInfo:
    d = json.load(open(DICT, encoding="utf-8"))
    gf = {r["char"]: r for r in read_tsv(GF0012_TSV)}
    return DictInfo(
        chars=d["chars"],
        main=d["radicalMains"],
        old_main={ch: r.get("oldMain", "") for ch, r in gf.items()},
        stroke=d["strokeCounts"],
        has_strokes=d["hasStrokes"],
        index={ch: i for i, ch in enumerate(d["chars"])},
    )


def stroke_groups(main_rows: list[dict[str, str]]) -> dict[str, list[int]]:
    groups: dict[str, set[int]] = defaultdict(set)
    for r in main_rows:
        try:
            groups[r["main"]].add(int(r["stroke"]))
        except (KeyError, ValueError):
            continue
    return {k: sorted(v) for k, v in groups.items()}


def candidate_chars(info: DictInfo, groups: dict[str, list[int]],
                    main: str, stroke: int, limit: int = 200,
                    default_only: bool = True) -> list[str]:
    """同一部、同一笔画组里的候选字。

    正文表的 `stroke` 是笔画组下界；下一组的 `stroke` 减一就是上界。
    """
    vals = groups.get(main, [])
    higher = [v for v in vals if v > stroke]
    hi = min(higher) - 1 if higher else stroke + 4
    picked: list[str] = []
    for i, ch in enumerate(info.chars):
        if default_only and info.has_strokes[i] != 1:
            continue
        s = info.stroke[i]
        if not (stroke <= s <= hi):
            continue
        if info.main[i] == main or info.old_main.get(ch) == main:
            picked.append(ch)
    picked.sort(key=lambda ch: (abs(info.stroke[info.index[ch]] - stroke),
                                info.stroke[info.index[ch]], ord(ch)))
    return picked[:limit]


def crop_cell(page_dir: Path, page: str | int, bbox: str,
              pad: int = 2, long_edge: int | None = None,
              quality: int | None = None) -> bytes:
    x0, y0, x1, y1 = (int(v) for v in bbox.split(","))
    png = page_dir / f"p{int(page):03d}.png"
    if not png.exists():
        raise FileNotFoundError(png)
    le = long_edge or IMAGE_LONG_EDGE
    with Image.open(png) as im:
        im = im.convert("RGB")
        box = (max(0, x0 - pad), max(0, y0 - pad),
               min(im.width, x1 + pad), min(im.height, y1 + pad))
        crop = im.crop(box)
        # 统一放到白底；长边默认 256，仅放大不缩小。
        w, h = crop.size
        scale = le / max(w, h)
        if scale > 1:
            crop = crop.resize((max(1, round(w * scale)), max(1, round(h * scale))),
                               Image.Resampling.LANCZOS)
        canvas = Image.new("RGB", (crop.width + 24, crop.height + 24), "white")
        canvas.paste(crop, (12, 12))
        import io
        buf = io.BytesIO()
        # 文字边缘用 4:4:4，避免 JPEG 色度子采样糊掉笔画。
        canvas.save(buf, format="JPEG", quality=quality or IMAGE_QUALITY,
                    optimize=True, subsampling=0)
        return buf.getvalue()


MAIN_COLUMNS = [(330, 545), (650, 870), (975, 1195), (1300, 1515), (1620, 1835), (1940, 2155)]
BODY_TOP, BODY_BOTTOM = 340, 3350
INK_TH, MERGE_GAP, MAX_BAND_H, MIN_INK = 220, 35, 150, 12


def _column_bands(gray: np.ndarray, x0: int, x1: int) -> list[tuple[int, int]]:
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
    out: list[tuple[int, int]] = []
    for s, e in merged:
        m = gray[s:e + 1, x0:x1] < INK_TH
        if int(m.sum()) < MIN_INK or e - s + 1 > MAX_BAND_H:
            continue
        out.append((s, e + 1))
    return out


def main_cell_box(page: str | int, ink_bbox: str) -> str:
    """把正文表的墨迹 bbox 扩成「本列 + 本行」的干净格子，避免带到上/下字。"""
    png = MAINPAGES / f"p{int(page):03d}.png"
    if not png.exists():
        return ink_bbox
    x0, y0, x1, y1 = (int(v) for v in ink_bbox.split(","))
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    ci = min(range(len(MAIN_COLUMNS)),
             key=lambda i: 0 if MAIN_COLUMNS[i][0] <= cx <= MAIN_COLUMNS[i][1]
             else min(abs(cx - MAIN_COLUMNS[i][0]), abs(cx - MAIN_COLUMNS[i][1])))
    colx0, colx1 = MAIN_COLUMNS[ci]
    with Image.open(png) as im:
        gray = np.array(im.convert("L"))
    for a, b in _column_bands(gray, colx0, colx1):
        if a - 10 <= cy <= b + 10:
            half = max((x1 - x0) / 2 + 18, 30)
            return (f"{max(colx0, int(cx - half))},{min(a, y0)},"
                    f"{min(colx1, int(cx + half))},{max(b, y1)}")
    return ink_bbox


def first_han(text: str) -> str:
    m = HAN.search(text or "")
    return m.group(0) if m else ""


def normalize_answer(text: str) -> tuple[str, str]:
    """返回 (第一个汉字, 归一化标记)。NONE/空输出单独标记。"""
    t = (text or "").strip()
    if NONE_RE.search(t):
        return "", "none"
    chars = HAN.findall(t)
    if not chars:
        return "", "invalid"
    return chars[0], "ok"


# ---------------------------------------------------------------- model client

def call_model(image: bytes, prompt: str, max_tokens: int = 24,
               timeout: float = 60.0, retries: int = 2) -> dict:
    b64 = base64.b64encode(image).decode()
    mime = "image/jpeg" if image[:2] == b"\xff\xd8" else "image/png"
    payload = {
        "model": MODEL,
        "messages": [{"role": "user", "content": [
            {"type": "image_url", "image_url": {"url": f"data:{mime};base64," + b64}},
            {"type": "text", "text": prompt},
        ]}],
        "temperature": 0,
        "max_tokens": max_tokens,
    }
    headers = {"Content-Type": "application/json"}
    if API_KEY:
        headers["Authorization"] = "Bearer " + API_KEY
    last = None
    t0 = time.time()
    for attempt in range(retries + 1):
        try:
            with httpx.Client(timeout=timeout) as client:
                r = client.post(f"{BASE_URL}/chat/completions", json=payload, headers=headers)
                r.raise_for_status()
                d = r.json()
            content = d["choices"][0]["message"]["content"]
            return {"content": content, "latency": time.time() - t0,
                    "usage": d.get("usage", {}), "error": ""}
        except Exception as e:  # noqa: BLE001 - 记录后重试
            last = f"{type(e).__name__}: {e}"
            if attempt < retries:
                time.sleep(1.0 + attempt)
    return {"content": "", "latency": time.time() - t0, "usage": {}, "error": last or "unknown"}


# ---------------------------------------------------------------- calibration

def pick_main_samples(rows: list[dict[str, str]], limit: int, seed: int = 20261102) -> list[dict]:
    rnd = random.Random(seed)
    buckets = {"simple": [], "medium": [], "complex": []}
    info = load_dict_info()
    for r in rows:
        if r.get("confidence") != "high":
            continue
        ch = r["char"]
        i = info.index.get(ch)
        if i is None or info.has_strokes[i] != 1:
            continue
        s = info.stroke[i]
        key = "simple" if s <= 6 else ("medium" if s <= 12 else "complex")
        buckets[key].append(r)
    for v in buckets.values():
        rnd.shuffle(v)
    want = {"simple": limit * 35 // 100,
            "medium": limit * 35 // 100,
            "complex": limit - 2 * (limit * 35 // 100)}
    out = []
    for k, v in buckets.items():
        out.extend(v[:want[k]])
    rnd.shuffle(out)
    return out[:limit]


def calibrate_main(limit: int, concurrency: int) -> int:
    rows = read_tsv(MAIN_TSV)
    samples = pick_main_samples(rows, limit)
    if not samples:
        print("没有可校准的正文 high 格", file=sys.stderr)
        return 1
    info = load_dict_info()
    groups = stroke_groups(rows)
    print(f"[calib] {len(samples)} 格，模型 {MODEL}，并发 {concurrency}")

    results: list[dict] = []

    def work(r: dict) -> dict:
        ch = r["char"]
        main = r["main"]
        stroke = int(r["stroke"] or 0)
        cand = candidate_chars(info, groups, main, stroke)
        cand_hit = ch in cand
        box = main_cell_box(r["page"], r["bbox"])
        img = crop_cell(MAINPAGES, r["page"], box, pad=0)
        free = call_model(img, PROMPT_FREE)
        free_char, free_state = normalize_answer(free["content"])
        c = call_model(img, PROMPT_CAND.format(num=r["num"], main=main,
                                                candidates=" ".join(cand)),
                       max_tokens=24) if cand else {"content": "", "latency": 0,
                                                    "usage": {}, "error": "no-candidates"}
        cand_char, cand_state = normalize_answer(c["content"])
        return {
            "char": ch, "main": main, "page": r["page"], "num": r["num"],
            "stroke": stroke, "candidates": len(cand), "candidateHit": int(cand_hit),
            "freeRaw": free["content"], "freeChar": free_char, "freeState": free_state,
            "freeOk": int(free_char == ch), "freeLatency": round(free["latency"], 3),
            "candRaw": c["content"], "candChar": cand_char, "candState": cand_state,
            "candOk": int(cand_char == ch), "candLatency": round(c["latency"], 3),
            "error": free["error"] or c["error"],
        }

    with ThreadPoolExecutor(max_workers=max(1, concurrency)) as ex:
        futs = [ex.submit(work, r) for r in samples]
        for i, f in enumerate(as_completed(futs), 1):
            results.append(f.result())
            if i % 20 == 0:
                print(f"[calib] {i}/{len(samples)}")

    results.sort(key=lambda x: (x["page"], int(x["num"] or 0), x["char"]))
    CALIB_TSV.parent.mkdir(parents=True, exist_ok=True)
    cols = list(results[0].keys())
    with CALIB_TSV.open("w", encoding="utf-8") as fh:
        fh.write("\t".join(cols) + "\n")
        for r in results:
            fh.write("\t".join(str(r.get(k, "")) for k in cols) + "\n")

    # 汇总：整体 + 笔画分层
    def bucket(s: int) -> str:
        return "简单(≤6)" if s <= 6 else ("中等(7-12)" if s <= 12 else "复杂(≥13)")

    by_bucket: dict[str, list[dict]] = defaultdict(list)
    for r in results:
        by_bucket[bucket(r["stroke"])].append(r)
    n = len(results)
    free_ok = sum(r["freeOk"] for r in results)
    cand_ok = sum(r["candOk"] for r in results)
    recall = sum(r["candidateHit"] for r in results)
    errors = [r for r in results if r["error"]]
    invalid = sum(r["freeState"] != "ok" for r in results)
    lat = [r["freeLatency"] for r in results if r["freeLatency"] >= 0]

    md = [f"# Qwen-VL 校准（正文表 high 格）", "",
          f"- 生成：{time.strftime('%Y-%m-%d %H:%M')}",
          f"- 模型：`{MODEL}`，端点 `{BASE_URL}`，提示词 `{PROMPT_VERSION}`",
          f"- 样本：{n} 格（正文表 confidence=high，默认 9,574 字内）",
          f"- 并发：{concurrency}", "",
          "## 总体", "",
          "| 指标 | 结果 |", "|---|---:|",
          f"| 候选召回（真值在候选表里） | {recall}/{n} = {recall/n*100:.1f}% |",
          f"| 候选选择 top-1 | {cand_ok}/{n} = {cand_ok/n*100:.1f}% |",
          f"| 自由识别 top-1 | {free_ok}/{n} = {free_ok/n*100:.1f}% |",
          f"| 自由识别非法/NONE | {invalid}/{n} = {invalid/n*100:.1f}% |",
          f"| 平均单请求延迟（自由识别） | {sum(lat)/max(1,len(lat)):.2f}s |",
          f"| 请求错误 | {len(errors)} |", "",
          "## 分笔画难度", "",
          "| 分层 | 格数 | 候选召回 | 候选 top-1 | 自由 top-1 |",
          "|---|---:|---:|---:|---:|"]
    for k in ("简单(≤6)", "中等(7-12)", "复杂(≥13)"):
        v = by_bucket.get(k, [])
        if not v:
            continue
        md.append(f"| {k} | {len(v)} | {sum(x['candidateHit'] for x in v)/len(v)*100:.1f}% | "
                  f"{sum(x['candOk'] for x in v)/len(v)*100:.1f}% | "
                  f"{sum(x['freeOk'] for x in v)/len(v)*100:.1f}% |")
    md += ["", "## 失败样例（前 20）", "",
           "| 字 | 部 | 页 | 候选数 | 自由输出 | 候选输出 |", "|---|---|---:|---:|---|---|"]
    fails = [r for r in results if not r["candOk"]][:20]
    for r in fails:
        md.append(f"| {r['char']} | {r['main']} | {r['page']} | {r['candidates']} | "
                  f"{r['freeRaw']!r} | {r['candRaw']!r} |")
    if not fails:
        md.append("| — | — | — | — | — | — |")
    CALIB_MD.write_text("\n".join(md) + "\n", encoding="utf-8")
    print(f"[calib] 候选召回 {recall}/{n} = {recall/n*100:.1f}%")
    print(f"[calib] 候选 top-1 {cand_ok}/{n} = {cand_ok/n*100:.1f}%")
    print(f"[calib] 自由 top-1 {free_ok}/{n} = {free_ok/n*100:.1f}%")
    print(f"[calib] 写出 {CALIB_TSV} / {CALIB_MD}")
    return 0


MANUAL_TSV = ROOT / "tools/data/radicals/gf0012-manual.tsv"
APPENDIX_BOXES = CACHE / "raw/appendix-boxes.tsv"


def read_manual() -> list[dict]:
    rows: list[dict] = []
    for line in MANUAL_TSV.read_text(encoding="utf-8").splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        p = line.split("\t")
        if len(p) >= 3:
            rows.append({"char": p[0], "main": p[1], "form": p[2],
                         "note": p[3] if len(p) > 3 else ""})
    return rows


def form_to_mains() -> dict[str, set[str]]:
    m: dict[str, set[str]] = defaultdict(set)
    for r in read_tsv(GF0012_TSV):
        if r.get("form") and r.get("main"):
            m[r["form"]].add(r["main"])
    for r in read_manual():
        if r.get("form") and r.get("main"):
            m[r["form"]].add(r["main"])
    return m


def calibrate_appendix() -> int:
    """用人工核定的 32 条做附录「字（部首）」JSON 校准。"""
    manual = read_manual()
    if not manual:
        print("没有人工金标", file=sys.stderr)
        return 1
    boxes = {(r["page"], r["row"], r["col"]): r["bbox"]
             for r in read_tsv(APPENDIX_BOXES)}
    if not boxes:
        print(f"缺少 {APPENDIX_BOXES}；先运行 gf0012_appendix_boxes.py", file=sys.stderr)
        return 1
    by: dict[str, list[tuple[float, dict]]] = defaultdict(list)
    for r in read_tsv(OCR_TSV):
        try:
            page = int(r["page"])
            score = float(r["score"] or 0)
        except (KeyError, ValueError):
            continue
        if page < 128 or not r.get("char"):
            continue
        by[r["char"]].append((score, r))

    samples = []
    missing = []
    for g in manual:
        cands = by.get(g["char"], [])
        cands.sort(key=lambda x: (x[1].get("main") == g["main"], x[0]), reverse=True)
        chosen = None
        for score, r in cands:
            key = (r["page"], r["row"], r["col"])
            if key in boxes:
                chosen = (score, r, key)
                break
        if chosen is None:
            missing.append(g["char"])
            continue
        score, r, key = chosen
        samples.append({**g, "page": r["page"], "row": r["row"], "col": r["col"],
                        "bbox": boxes[key], "ocrMain": r.get("main", ""),
                        "ocrScore": score})

    print(f"[calib-app] 金标 {len(manual)} 条，可用 {len(samples)} 条，缺格 {len(missing)}：{missing}")
    f2ms = form_to_mains()
    results = []

    def work(s: dict) -> dict:
        img = crop_cell(APPENDIX_PAGES, s["page"], s["bbox"], pad=0)
        res = call_model(img, PROMPT_APPENDIX, max_tokens=64, timeout=120)
        text = res["content"]
        ch = radical = ""
        parsed = False
        m = re.search(r"\{.*?\}", text, re.S)
        if m:
            try:
                obj = json.loads(m.group(0))
                ch = first_han(obj.get("char") or "")
                radical = first_han(obj.get("radical") or "")
                parsed = bool(ch and radical)
            except json.JSONDecodeError:
                pass
        vl_mains = f2ms.get(radical, {radical})
        return {"char": s["char"], "main": s["main"], "form": s["form"],
                "page": s["page"], "row": s["row"], "col": s["col"],
                "ocrMain": s["ocrMain"], "ocrScore": round(s["ocrScore"], 4),
                "raw": text.replace("\t", " ").replace("\n", " "),
                "vlChar": ch, "vlRadical": radical,
                "vlMain": "/".join(sorted(vl_mains)),
                "charOk": int(ch == s["char"]),
                "radicalOk": int(s["main"] in vl_mains),
                "parsed": int(parsed), "latency": round(res["latency"], 3),
                "error": res["error"]}

    with ThreadPoolExecutor(max_workers=1) as ex:
        for i, r in enumerate(ex.map(work, samples), 1):
            results.append(r)
            if i % 5 == 0:
                print(f"[calib-app] {i}/{len(samples)}")

    out = CACHE / "main-raw/qwen-vl-appendix-calibration.tsv"
    out.parent.mkdir(parents=True, exist_ok=True)
    cols = list(results[0].keys()) if results else []
    with out.open("w", encoding="utf-8") as fh:
        fh.write("\t".join(cols) + "\n")
        for r in results:
            fh.write("\t".join(str(r.get(k, "")) for k in cols) + "\n")

    n = len(results)
    char_ok = sum(r["charOk"] for r in results)
    rad_ok = sum(r["radicalOk"] for r in results)
    parsed = sum(r["parsed"] for r in results)
    lines = ["# Qwen-VL 校准（附录 A · 人工金标）", "",
             f"- 生成：{time.strftime('%Y-%m-%d %H:%M')}",
             f"- 模型：`{MODEL}`，提示词 `{PROMPT_VERSION}`",
             f"- 金标：{n} 条（`gf0012-manual.tsv`）；缺格 {len(missing)} 条：{ ' '.join(missing) or '无'}",
             "", "| 指标 | 结果 |", "|---|---:|",
             f"| JSON 解析成功 | {parsed}/{n} = {parsed/max(1,n)*100:.1f}% |",
             f"| char 精确一致 | {char_ok}/{n} = {char_ok/max(1,n)*100:.1f}% |",
             f"| radical 归一到主部首后一致 | {rad_ok}/{n} = {rad_ok/max(1,n)*100:.1f}% |",
             "", "## 逐条", "",
             "| 字 | 期望部 | 页 | 行/列 | OCR 部/分 | VL char | VL radical | 判定 |",
             "|---|---|---:|---|---:|---|---|---|"]
    for r in results:
        ok = "✅" if (r["charOk"] and r["radicalOk"]) else (
            f"char{'✅' if r['charOk'] else '❌'} rad{'✅' if r['radicalOk'] else '❌'}")
        lines.append(f"| {r['char']} | {r['main']} | {r['page']} | {r['row']}/{r['col']} | "
                     f"{r['ocrMain']}/{r['ocrScore']:.2f} | {r['vlChar']} | {r['vlRadical']} | {ok} |")
    (ROOT / "tools/data/radicals/qwen-vl-appendix-calibration.md").write_text(
        "\n".join(lines) + "\n", encoding="utf-8")
    print(f"[calib-app] char {char_ok}/{n} = {char_ok/max(1,n)*100:.1f}%")
    print(f"[calib-app] radical {rad_ok}/{n} = {rad_ok/max(1,n)*100:.1f}%")
    print(f"[calib-app] 写出 {out}")
    return 0


# ---------------------------------------------------------------- probe / run

def probe(image: str, prompt: str) -> int:
    img = Path(image).read_bytes()
    out = call_model(img, prompt, max_tokens=32, timeout=120)
    print(json.dumps({"model": MODEL, "content": out["content"],
                      "latency": round(out["latency"], 3),
                      "usage": out["usage"], "error": out["error"]},
                     ensure_ascii=False, indent=2))
    return 0 if not out["error"] else 1


def build_target_prompt(r: dict, info: DictInfo,
                        groups: dict[str, list[int]]) -> tuple[str, int, list[str]]:
    main = r.get("main", "")
    stroke = int(r.get("stroke", 0) or 0)
    cand = r.get("candidates", "").split() or (
        candidate_chars(info, groups, main, stroke) if main and stroke else [])
    kind = r.get("kind", "main")
    mode = r.get("prompt", "")
    if cand and (mode == "cand" or kind == "appendix"):
        return PROMPT_CAND_APP.format(candidates=" ".join(cand)), 24, cand
    if kind == "appendix" and not main:
        return PROMPT_APPENDIX, 48, cand
    if cand:
        return PROMPT_CAND.format(num=r.get("num", ""), main=main,
                                  candidates=" ".join(cand)), 24, cand
    return PROMPT_FREE, 24, cand


def run_targets(targets: str, concurrency: int, out: str | None = None,
                dry_run: bool = False, max_failures: int = 10) -> int:
    rows = read_tsv(Path(targets))
    if not rows:
        print(f"目标表为空：{targets}", file=sys.stderr)
        return 1
    info = load_dict_info()
    groups = stroke_groups(read_tsv(MAIN_TSV))
    if dry_run:
        for r in rows[:10]:
            prompt, mt, cand = build_target_prompt(r, info, groups)
            print(f"--- kind={r.get('kind')} p{r.get('page')} "
                  f"{r.get('row')}/{r.get('col')} cand={len(cand)} max_tokens={mt}")
            print(prompt[:600])
        return 0
    out_path = Path(out) if out else OUT_CELLS
    out_path.parent.mkdir(parents=True, exist_ok=True)
    done: set[str] = set()
    if out_path.exists():
        for r in read_tsv(out_path):
            # 只把成功的格子记为完成；服务崩溃时的 error 行下次重试。
            if r.get("error"):
                continue
            done.add(r.get("key", ""))
    fh = out_path.open("a", encoding="utf-8")
    if out_path.stat().st_size == 0:
        fh.write("key\tpage\trow\tcol\tmain\tlabel\tvlChar\tvlRadical\tcandidateHit\t"
                 "raw\tmodel\tlatency\timgBytes\terror\n")
    lock = __import__("threading").Lock()

    def work(r: dict) -> dict:
        page = r["page"]
        main = r.get("main", "")
        label = r.get("char", "")
        kind = r.get("kind", "main")
        prompt, max_tokens, cand = build_target_prompt(r, info, groups)
        page_dir = MAINPAGES if kind == "main" else APPENDIX_PAGES
        box = main_cell_box(page, r["bbox"]) if kind == "main" else r["bbox"]
        img = crop_cell(page_dir, page, box, pad=0)
        res = call_model(img, prompt, max_tokens=max_tokens)
        text = res["content"]
        ch, state = normalize_answer(text)
        radical = ""
        if kind == "appendix":
            m = re.search(r"\{.*\}", text, re.S)
            if m:
                try:
                    obj = json.loads(m.group(0))
                    ch = first_han(obj.get("char") or "")
                    radical = first_han(obj.get("radical") or "")
                except json.JSONDecodeError:
                    pass
        key = f"{kind}:{page}:{r.get('row','')}:{r.get('col','')}:{r.get('num','')}"
        return {"key": key, "page": page, "row": r.get("row", ""),
                "col": r.get("col", ""), "main": main, "label": label,
                "vlChar": ch, "vlRadical": radical,
                "candidateHit": int(label in cand) if cand else "",
                "raw": text.replace("\t", " ").replace("\n", " "),
                "model": MODEL, "latency": round(res["latency"], 3),
                "imgBytes": len(img), "error": res["error"]}

    todo = [r for r in rows if f"{r.get('kind','main')}:{r['page']}:{r.get('row','')}:{r.get('col','')}:{r.get('num','')}" not in done]
    print(f"[run] {len(todo)} 格待跑（已完成 {len(done)}），并发 {concurrency}")
    consecutive = 0
    stopped = False
    with ThreadPoolExecutor(max_workers=max(1, concurrency)) as ex:
        futs = [ex.submit(work, r) for r in todo]
        try:
            for i, f in enumerate(as_completed(futs), 1):
                res = f.result()
                with lock:
                    fh.write("\t".join(str(res[k]) for k in
                                       ("key", "page", "row", "col", "main", "label",
                                        "vlChar", "vlRadical", "candidateHit", "raw",
                                        "model", "latency", "imgBytes", "error")) + "\n")
                    fh.flush()
                if res.get("error"):
                    consecutive += 1
                else:
                    consecutive = 0
                if consecutive >= max_failures:
                    print(f"[run] 连续失败 {consecutive} 次，停止；"
                          f"已完成 {i}/{len(todo)}（失败的格下次会重试）")
                    stopped = True
                    break
                if i % 50 == 0:
                    print(f"[run] {i}/{len(todo)}")
        finally:
            if stopped:
                ex.shutdown(wait=False, cancel_futures=True)
    fh.close()
    print(f"[run] 写出 {out_path}")
    return 0


def main() -> int:
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)

    p = sub.add_parser("probe")
    p.add_argument("--image", required=True)
    p.add_argument("--prompt", default=PROMPT_FREE)

    c = sub.add_parser("calibrate-main")
    c.add_argument("--limit", type=int, default=200)
    c.add_argument("--concurrency", type=int, default=1)

    ca = sub.add_parser("calibrate-appendix")

    r = sub.add_parser("run")
    r.add_argument("--targets", required=True,
                   help="TSV: page bbox main stroke kind[main|appendix] char row col num "
                        "[candidates prompt]")
    r.add_argument("--concurrency", type=int, default=1)
    r.add_argument("--out", default="",
                   help="输出 TSV；默认 qwen-vl-cells.tsv（候选跑批用 qwen-vl-candidates.tsv）")
    r.add_argument("--dry-run", action="store_true",
                   help="只打印前 10 条的提示词，不调模型")
    r.add_argument("--max-failures", type=int, default=10,
                   help="连续失败多少次自动停（服务崩溃保护）")

    args = ap.parse_args()
    if not API_KEY:
        print("缺少 QWEN_API_KEY / CWGS_QWEN_API_KEY", file=sys.stderr)
        return 2
    if args.cmd == "probe":
        return probe(args.image, args.prompt)
    if args.cmd == "calibrate-main":
        return calibrate_main(args.limit, args.concurrency)
    if args.cmd == "calibrate-appendix":
        return calibrate_appendix()
    if args.cmd == "run":
        return run_targets(args.targets, args.concurrency, args.out or None,
                           args.dry_run, args.max_failures)
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
