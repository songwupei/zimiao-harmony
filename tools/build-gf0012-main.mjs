#!/usr/bin/env node
// 正文归部表字形匹配结果 → 每字一条的归部表（tools/data/radicals/gf0012-main.tsv）
//
// 输入：
//   tools/.cache/gf0012/main-raw/main-match2.tsv   逐格匹配（gf0012_main_match2.py）
//   tools/data/radicals/gf0012.tsv                 附录 A 结果（旧部首/附录确认作先验）
//   tools/data/radicals/gf0011-groups.json          201 主部首 + 附形
//   dict.json                                      字表 / 笔画数 / 旧部首
//
// 输出：
//   tools/data/radicals/gf0012-main.tsv
//   tools/data/radicals/gf0012-main-report.md
//
// 用法：node tools/build-gf0012-main.mjs
//
// 说明：正文表每个格子属于哪一部是**版面**决定的（部标题可靠），
// 字形匹配只解决「这一格是哪个字」。同一个字可能被多格误认，按
// 字形分 + 旧部首/附录先验取最可信的一格；分差太小或分数太高标 low。

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const CACHE = path.join(ROOT, 'tools/.cache/gf0012');
const OUT = path.join(ROOT, 'tools/data/radicals');
const MATCH = path.join(CACHE, 'main-raw/main-match2.tsv');
const CROSS = path.join(CACHE, 'main-raw/main-cross.tsv');
const SLOW = path.join(CACHE, 'main-raw/main-slow.tsv');
const APPENDIX = path.join(OUT, 'gf0012.tsv');
const GROUPS = path.join(OUT, 'gf0011-groups.json');
const DICT = path.join(ROOT, 'entry/src/main/resources/rawfile/strokes/dict.json');

const log = (m) => console.log(`[main-table] ${m}`);

function readTsv(file) {
  if (!fs.existsSync(file)) return [];
  const lines = fs.readFileSync(file, 'utf8').split('\n').filter((x) => x);
  const head = lines[0].split('\t');
  return lines.slice(1).map((line) => {
    const cols = line.split('\t');
    return Object.fromEntries(head.map((h, i) => [h, cols[i] ?? '']));
  });
}

const groups = JSON.parse(fs.readFileSync(GROUPS, 'utf8'));
const formToMain = new Map(Object.entries(groups.formToMain));
const mainSet = new Set(groups.main.map((x) => x.radical));
const dict = JSON.parse(fs.readFileSync(DICT, 'utf8'));
const strokeCount = new Map();
const oldRadical = new Map();
for (let i = 0; i < dict.chars.length; i++) {
  strokeCount.set(dict.chars[i], dict.strokeCounts[i]);
  oldRadical.set(dict.chars[i], dict.radicals[i]);
}

// 附录里已确认的部（high/verified/medium），只作先验，不覆盖正文表。
const appMain = new Map();
for (const r of readTsv(APPENDIX)) {
  if (['high', 'verified', 'medium'].includes(r.confidence) && r.main) {
    appMain.set(r.char, r.main);
  }
}

function oldMainOf(ch) {
  const r = oldRadical.get(ch) || '';
  return formToMain.get(r) || r;
}

function supportOf(ch, main) {
  if (!ch || !main) return 0;
  let s = 0;
  const om = oldMainOf(ch);
  if (om === main) s += 0.5;
  else if (om === '阝' && (main === '邑' || main === '阜')) s += 0.5;
  if (appMain.get(ch) === main) s += 0.8;
  return s;
}

// 慢 OCR（6–42 页逐格重认）只作交叉校验：同字加分，异字略减分；
// 部号一致也加分。它不覆盖 Chamfer 的字形结果。
const slowByPage = new Map();
for (const s of readTsv(SLOW)) {
  if (!s.page || !s.col || !s.y) continue;
  const key = `${s.page}|${s.col}`;
  let arr = slowByPage.get(key);
  if (!arr) slowByPage.set(key, (arr = []));
  arr.push(s);
}
for (const arr of slowByPage.values()) {
  arr.sort((a, b) => Math.abs(Number(a.y) - Number(b.y)));
}
log(`慢 OCR 交叉 ${[...slowByPage.values()].reduce((n, a) => n + a.length, 0)} 格`);

// 正文格 ↔ 附录同形格互认（同扫描 Chamfer）：比字体渲染可靠得多。
const crossByKey = new Map();
for (const r of readTsv(CROSS)) {
  if (r.page && r.col && r.y) crossByKey.set(`${r.page}|${r.col}|${r.y}`, r);
}
log(`同形互认 ${crossByKey.size} 格`);

const basicSet = new Set(dict.chars.filter((ch) => {
  const cp = ch.codePointAt(0);
  return cp >= 0x4e00 && cp <= 0x9fa5;
}));

const rows = readTsv(MATCH);
log(`字形匹配 ${rows.length} 格`);
const byChar = new Map();
for (const r of rows) {
  if (!r.main || !mainSet.has(r.main)) continue;
  const margin = Number(r.margin);
  const cr = crossByKey.get(`${r.page}|${r.col}|${r.y}`);
  // 同形互认优先：附录该格的字就是正文这一格的字；互认分数很低才用。
  let cellChar = r.char;
  let cellMain = r.main;
  let cellScore = Number(r.score);
  let source = 'font';
  let crossScore = '';
  let appChar = '';
  let appScore = '';
  let appMain = '';
  let fontChar = r.char;
  if (cr && cr.unique === '1' && cr.appChar && basicSet.has(cr.appChar)
      && Number(cr.crossScore) <= 0.95 && mainSet.has(cr.main)
      // 同形互认必须同部：附录格和正文格的部号不同，说明配到了别的部的格子。
      && cr.main === r.main) {
    // 同形互认确定「是哪一个附录格」；字名取两路证据：
    // 字体匹配很稳（分低、margin 大）时信字体；复杂字字体分不稳时信附录字 OCR。
    const fontConfident = Number(r.score) <= 1.5 && Number(r.margin) >= 0.35;
    const appScoreNum = Number(cr.appScore || 0);
    const sameChar = cr.fontChar && cr.fontChar === cr.appChar;
    // 附录 OCR 只用来认字，不能顺手改部：只有 OCR 分很高、附录印的部
    // 和正文格所在部一致、且这个字在旧部首口径下本来就归这一部时，
    // 才接受附录字。否则退回字体匹配 —— 字形相同的另一个部的字会被
    // 同形互认配进来（「潼」被读成「唐」0.64 分，结果唐被写进水部；
    // 「忮」被读成「校」0.98 分，校被写进心部），这类错误比认不出更糟。
    const appCharOldMain = oldMainOf(cr.appChar);
    const appOldMainOk = appCharOldMain === r.main ||
      (appCharOldMain === '阝' && (r.main === '邑' || r.main === '阜'));
    const appTrusted = appScoreNum >= 0.95 && cr.appMain === r.main && appOldMainOk;
    if (sameChar) {
      cellChar = cr.appChar;
    } else if (fontConfident) {
      cellChar = r.char;
    } else if (appTrusted) {
      cellChar = cr.appChar;
    } else if (r.char) {
      cellChar = r.char;
    } else {
      cellChar = cr.appChar;
    }
    // 部号以正文表的版面段落为准。附录同形格只用来认字：它的部号
    // （cr.main）是附录格所在的部，可能和正文格不是同一个部；直接拿来
    // 当本格归部会把「唐」这类字错误地记到「水」部（2026-11 实测）。
    // 两边部号不一致时，同形互认跨了部，只保留正文表的字形结果。
    cellMain = r.main;
    cellScore = Number(cr.crossScore);
    source = 'cross';
    crossScore = cellScore;
    appChar = cr.appChar;
    appScore = cr.appScore;
    appMain = cr.appMain;
    fontChar = r.char;
  }
  if (!cellChar || !mainSet.has(cellMain) || !Number.isFinite(cellScore)) continue;
  const slow = (slowByPage.get(`${r.page}|${r.col}`) ?? [])
    .find((s) => Math.abs(Number(s.y) - Number(r.y)) <= 10 && s.char);
  const slowChar = slow?.char ?? '';
  const slowAgree = slowChar !== '' && slowChar === cellChar;
  const slowMain = slow?.main ?? '';
  const slowMainAgree = slowMain !== '' && slowMain === cellMain;
  const slowAdj = slowAgree ? 0.2 : (slowChar !== '' ? -0.1 : 0);
  const adj = cellScore - supportOf(cellChar, cellMain) - Math.min(0.3, margin * 0.2) + slowAdj;
  let arr = byChar.get(cellChar);
  if (!arr) byChar.set(cellChar, (arr = []));
  arr.push({
    char: cellChar, main: cellMain, page: r.page, num: r.num,
    col: r.col, y: r.y, score: cellScore, margin, adj, bbox: r.bbox,
    support: supportOf(cellChar, cellMain),
    source, crossScore, appChar, appScore, appMain, fontChar,
    slowChar, slowAgree: slowAgree ? 1 : 0,
    slowMain, slowMainAgree: slowMainAgree ? 1 : 0,
  });
}

const result = [];
const report = [];
for (const [ch, list] of byChar) {
  list.sort((a, b) => a.adj - b.adj);
  const best = list[0];
  const other = list.find((x) => x.main !== best.main);
  const mainSetForChar = new Set(list.map((x) => x.main));
  let conf = 'high';
  if (best.source === 'cross') {
    // 同形互认：Chamfer 越低越可信；字名本身还要有证据
    // （选了附录字 → 附录 OCR 分够；选了字体字 → 字体就是这一格的字）。
    const appChosen = best.char === best.appChar;
    const charOk = appChosen ? Number(best.appScore) >= 0.5 : best.char === best.fontChar;
    const supported = best.support > 0 || best.appMain === best.main;
    conf = best.score <= 0.6 && supported && charOk ? 'high'
      : (best.score <= 0.9 && charOk ? 'medium' : 'low');
    if (mainSetForChar.size > 1 && best.score > 0.5) {
      conf = conf === 'high' ? 'medium' : conf;
    }
  } else {
    // 字形匹配对复杂字会串（同一个常用字认到几十格），发布数据宁可少
    // 也不要把同字多部的猜测写进去：support=0 且多部冲突直接 low。
    conf = 'low';
    if (best.support > 0 && best.score <= 1.6 && best.margin >= 0.35) conf = 'high';
    else if (best.support > 0 && best.score <= 2.5 && best.margin >= 0.18) conf = 'medium';
    else if (best.support === 0 && best.score <= 1.2 && best.margin >= 0.5) conf = 'medium';
    if (other && other.adj - best.adj < 0.8) conf = 'low';
    if (mainSetForChar.size > 1 && best.support === 0) conf = 'low';
  }
  result.push({
    char: ch,
    main: best.main,
    page: best.page,
    num: best.num,
    score: best.score.toFixed(3),
    margin: best.margin.toFixed(3),
    confidence: conf,
    source: best.source,
    support: best.support > 0 ? 1 : 0,
    alt: [...mainSetForChar].filter((m) => m !== best.main).join(',') || '',
    candidates: list.length,
    stroke: strokeCount.get(ch) ?? '',
    oldMain: oldMainOf(ch),
    changed: oldMainOf(ch) !== best.main ? 1 : 0,
    crossScore: best.crossScore,
    appChar: best.appChar,
    appScore: best.appScore,
    appMain: best.appMain,
    fontChar: best.fontChar,
    slowChar: best.slowChar,
    slowAgree: best.slowAgree,
    slowMain: best.slowMain,
    slowMainAgree: best.slowMainAgree,
    bbox: best.bbox,
  });
  if (conf !== 'high' || mainSetForChar.size > 1) {
    report.push({
      char: ch, chosen: best.main, conf,
      candidates: list.slice(0, 5).map((x) => `${x.main}@p${x.page}:${x.score.toFixed(2)}/${x.margin.toFixed(2)}`).join(' '),
    });
  }
}

result.sort((a, b) => a.char.codePointAt(0) - b.char.codePointAt(0));
const out = path.join(OUT, 'gf0012-main.tsv');
const head = ['char', 'main', 'page', 'num', 'score', 'margin', 'confidence', 'support',
  'source', 'crossScore', 'appChar', 'appScore', 'appMain', 'fontChar',
  'alt', 'candidates', 'stroke', 'oldMain', 'changed', 'slowChar', 'slowAgree',
  'slowMain', 'slowMainAgree', 'bbox'];
const tsv = (arr) => arr.map((r) => head.map((h) => r[h] ?? '').join('\t')).join('\n') + '\n';
fs.writeFileSync(out, head.join('\t') + '\n' + tsv(result));

const byConf = {};
for (const r of result) byConf[r.confidence] = (byConf[r.confidence] ?? 0) + 1;
const changed = result.filter((r) => r.changed === 1);
log(`写出 ${result.length} 字 → ${out}`);
log(`confidence ${JSON.stringify(byConf)}；归部变化 ${changed.length}；多格字 ${report.length}`);

const reportPath = path.join(OUT, 'gf0012-main-report.md');
const lines = [
  '# GF 0012 正文归部表字形匹配报告',
  '',
  `- 匹配格数：${rows.length}`,
  `- 去重后字数：${result.length}`,
  `- 置信度：${Object.entries(byConf).map(([k, v]) => `${k} ${v}`).join('，')}`,
  `- 与旧康熙部不同：${changed.length}`,
  '',
  '## 需要复核（低置信 / 多部冲突）',
  '',
  '| 字 | 选择 | 置信 | 候选（部@页:分/margin） |',
  '|---|---|---|---|',
  ...report.slice(0, 500).map((r) => `| ${r.char} | ${r.chosen} | ${r.conf} | ${r.candidates} |`),
];
fs.writeFileSync(reportPath, lines.join('\n') + '\n');
log(`报告 → ${reportPath}`);
