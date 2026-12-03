#!/usr/bin/env node
// 字典字表管线：CJK 基本区 20,902 字 → rawfile/strokes/dict.json
//
// 现有 9,574 字沿用 Make Me a Hanzi 的拼音/部首（多音字、课本部首写法更完整）；
// 其余字从 Unihan 补 kMandarin / kRSUnicode / kTotalStrokes。
//
// 产出：
//   entry/src/main/resources/rawfile/strokes/dict.json
//     基本区字表（20,945 字）：chars / pinyin / pinyinSearch / radicals /
//     strokeCounts / hasStrokes，全部数组与 chars 按下标一一对齐。
//   entry/src/main/resources/rawfile/strokes/dict-ext-a.json
//     扩展 A 区（U+3400–U+4DBF）中基本区字表没有的字（约 6,561 字）。
//   entry/src/main/resources/rawfile/strokes/dict-ext-b.json
//     扩展 B 区（U+20000–U+2A6DF）全部字（约 42,720 字，非 BMP）。
//   扩展包与 dict.json 同构，tier = 1 / 2，hasStrokes 全为 0。
//   entry/src/main/resources/rawfile/strokes/dict-manifest.json
//     各级字库的字数（设置页显示用，不必为此加载扩展包）。
//
// 三个字典包都带一个与 chars 对齐的 `tghz` 字符串：每位 0–3，表示该字在
// 《通用规范汉字表》（2013）中的级别（1 一级 / 2 二级 / 3 三级 / 0 未收入）。
// 一级、二级字表见 tools/data/tghz-level-1.txt、tghz-level-2.txt；
// 三级字表由“Unihan kTGHZ2013 全集 − 一级 − 二级”推出，脚本内校验 3,500 /
// 3,000 / 1,605 与总表 8,105 字。
//   entry/src/main/resources/rawfile/licenses/UNICODE-LICENSE.txt
//   entry/src/main/resources/rawfile/licenses/DICTIONARY-NOTICE.txt（合并说明）
//
// 用法（必须在 extract-strokes.mjs、extract-meta.mjs 之后跑）：
//   node tools/extract-dict.mjs
//
// 许可：Unihan 数据按 Unicode License 分发（可商用，须保留版权与许可声明）；
// Make Me a Hanzi 字典部分仍是 LGPL-3.0-or-later。改动与来源见 NOTICE。

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { assertPinyinTable, stripTone } from './lib/pinyin.mjs';
import { execFileSync } from 'node:child_process';

const UCD_VERSION = '16.0.0';
const BASE = `https://www.unicode.org/Public/${UCD_VERSION}/ucd`;
const UNIHAN_URL = `${BASE}/Unihan.zip`;
const RADICALS_URL = `${BASE}/CJKRadicals.txt`;
const LICENSE_URL = 'https://www.unicode.org/license.txt';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const CACHE = path.join(ROOT, 'tools/.cache', `unihan-${UCD_VERSION}`);
const STROKES_DIR = path.join(ROOT, 'entry/src/main/resources/rawfile/strokes');
const INDEX = path.join(STROKES_DIR, 'index.json');
const META = path.join(STROKES_DIR, 'meta.json');
const OUT = path.join(STROKES_DIR, 'dict.json');
const EXT_A_OUT = path.join(STROKES_DIR, 'dict-ext-a.json');
const EXT_B_OUT = path.join(STROKES_DIR, 'dict-ext-b.json');
const MANIFEST_OUT = path.join(STROKES_DIR, 'dict-manifest.json');
const TGHZ_LEVEL1 = path.join(ROOT, 'tools/data/tghz-level-1.txt');
const TGHZ_LEVEL2 = path.join(ROOT, 'tools/data/tghz-level-2.txt');
const LIC_DIR = path.join(ROOT, 'entry/src/main/resources/rawfile/licenses');
const GF0012 = path.join(ROOT, 'tools/data/radicals/gf0012.tsv');
const GF0011_GROUPS = path.join(ROOT, 'tools/data/radicals/gf0011-groups.json');
const TODAY = new Date().toISOString().slice(0, 10);

/** 《通用规范汉字表》三级字数（2013 年公布） */
const TGHZ_COUNTS = [3500, 3000, 1605];
const TGHZ_TOTAL = 8105;

/** CJK 基本区：日常用字与绝大多数人名用字的范围 */
const RANGE_START = 0x4e00;
const RANGE_END = 0x9fa5;
/** 扩展 A 区：生僻人名/地名用字，系统字体基本覆盖 */
const EXT_A_START = 0x3400;
const EXT_A_END = 0x4dbf;
/** 扩展 B 区：大量古字/方言字，系统字体几乎不覆盖 */
const EXT_B_START = 0x20000;
const EXT_B_END = 0x2a6df;

const log = (m) => console.log(`[dict] ${m}`);

function fetchTo(url, dest) {
  if (fs.existsSync(dest)) {
    return;
  }
  fs.mkdirSync(path.dirname(dest), { recursive: true });
  log(`下载 ${url}`);
  execFileSync('curl', ['-fsSL', '--max-time', '180', '-A', 'zimiao-data-pipeline', '-o', dest, url], {
    stdio: 'inherit'
  });
}

function ensureUnihan() {
  const zip = path.join(CACHE, 'Unihan.zip');
  fetchTo(UNIHAN_URL, zip);
  const readings = path.join(CACHE, 'Unihan_Readings.txt');
  if (!fs.existsSync(readings)) {
    fs.mkdirSync(CACHE, { recursive: true });
    execFileSync('unzip', ['-o', '-q', zip, '-d', CACHE], { stdio: 'inherit' });
  }
  const radicals = path.join(CACHE, 'CJKRadicals.txt');
  fetchTo(RADICALS_URL, radicals);
  return {
    readings,
    irg: path.join(CACHE, 'Unihan_IRGSources.txt'),
    radicals,
    license: path.join(CACHE, 'unicode-license.txt')
  };
}

/** Unihan 行格式：U+XXXX\t字段\t值 */
function parseUnihan(file, wanted) {
  const out = new Map();
  for (const line of fs.readFileSync(file, 'utf8').split('\n')) {
    if (line.length === 0 || line[0] === '#') {
      continue;
    }
    const parts = line.split('\t');
    if (parts.length < 3 || !wanted.has(parts[1])) {
      continue;
    }
    let rec = out.get(parts[0]);
    if (rec === undefined) {
      rec = {};
      out.set(parts[0], rec);
    }
    rec[parts[1]] = parts[2];
  }
  return out;
}

/** CJKRadicals.txt：部首号; Kangxi 部首字符; 独立成字的统一汉字 */
function parseRadicals(file) {
  const out = new Map();
  for (const line of fs.readFileSync(file, 'utf8').split('\n')) {
    if (line.length === 0 || line[0] === '#') {
      continue;
    }
    const [no, , unified] = line.split(';').map((s) => s.trim());
    if (no === undefined || unified === undefined) {
      continue;
    }
    out.set(Number(no), String.fromCodePoint(parseInt(unified, 16)));
  }
  return out;
}

function codePointKey(cp) {
  return `U+${cp.toString(16).toUpperCase().padStart(4, '0')}`;
}

/** 读一级/二级字表：一行一个字，忽略空行与 # 注释 */
function readLevelList(file, expected) {
  const chars = [];
  for (const line of fs.readFileSync(file, 'utf8').split('\n')) {
    const s = line.trim();
    if (s.length === 0 || s[0] === '#') {
      continue;
    }
    if (Array.from(s).length !== 1) {
      throw new Error(`${path.basename(file)} 有一行不是单个汉字：「${s}」`);
    }
    chars.push(s);
  }
  if (chars.length !== expected) {
    throw new Error(`${path.basename(file)} 应为 ${expected} 字，实际 ${chars.length}`);
  }
  if (new Set(chars).size !== chars.length) {
    throw new Error(`${path.basename(file)} 有重复字`);
  }
  return chars;
}

/**
 * 构建 字 → 规范级别 映射（1/2/3；不在表内不放入）。
 *
 * 一级、二级用本地列表；三级 = Unihan kTGHZ2013 全集 − 一级 − 二级。
 * kTGHZ2013 的条数正好是官方总表 8,105 字，用它兜住三级字表里
 * 容易抄错的非 BMP 字；三个数一起校验，任何一处对不上就报错。
 */
function buildTghzLevels(readings) {
  const official = new Set();
  readings.forEach((rec, key) => {
    if (rec.kTGHZ2013 !== undefined) {
      official.add(String.fromCodePoint(parseInt(key.slice(2), 16)));
    }
  });
  if (official.size !== TGHZ_TOTAL) {
    throw new Error(`Unihan kTGHZ2013 应为 ${TGHZ_TOTAL} 字，实际 ${official.size}`);
  }
  const level1 = readLevelList(TGHZ_LEVEL1, TGHZ_COUNTS[0]);
  const level2 = readLevelList(TGHZ_LEVEL2, TGHZ_COUNTS[1]);
  const l1 = new Set(level1);
  const l2 = new Set(level2);
  for (const ch of level1) {
    if (!official.has(ch)) {
      throw new Error(`一级字「${ch}」不在 Unihan kTGHZ2013 总表里`);
    }
  }
  for (const ch of level2) {
    if (!official.has(ch)) {
      throw new Error(`二级字「${ch}」不在 Unihan kTGHZ2013 总表里`);
    }
  }
  const overlap = level1.filter((ch) => l2.has(ch));
  if (overlap.length > 0) {
    throw new Error(`一级/二级字表重复：${overlap.join('')}`);
  }
  const level3 = [];
  official.forEach((ch) => {
    if (!l1.has(ch) && !l2.has(ch)) {
      level3.push(ch);
    }
  });
  if (level3.length !== TGHZ_COUNTS[2]) {
    throw new Error(`三级字表应为 ${TGHZ_COUNTS[2]} 字，实际 ${level3.length}`);
  }
  const map = new Map();
  for (const ch of level1) {
    map.set(ch, 1);
  }
  for (const ch of level2) {
    map.set(ch, 2);
  }
  for (const ch of level3) {
    map.set(ch, 3);
  }
  return map;
}

/**
 * 抽取一个码点区间的 Unihan 元数据。
 * 未分配码点、缺部首/笔画数的记录跳过；已经在基本区字表里的字也跳过
 * （扩展 A 区有 31 字与基本区重复）。
 */
function collectRange(start, end, skip, tables) {
  const chars = [];
  const pinyin = [];
  const pinyinSearch = [];
  const radicals = [];
  const radicalMains = [];
  const strokeCounts = [];
  const levels = [];
  const noPinyin = [];
  let skipped = 0;
  for (let cp = start; cp <= end; cp++) {
    const ch = String.fromCodePoint(cp);
    const key = codePointKey(cp);
    const rec = tables.irg.get(key);
    const mandarin = tables.readings.get(key)?.kMandarin ?? '';
    if (rec === undefined && mandarin.length === 0) {
      continue; // 未分配码点
    }
    if (skip.has(ch)) {
      skipped++;
      continue;
    }
    const radicalNo = parseInt((rec?.kRSUnicode ?? '').split('.')[0], 10);
    const radical = Number.isFinite(radicalNo) ? tables.radicalMap.get(radicalNo) : undefined;
    const strokes = parseInt(rec?.kTotalStrokes ?? '0', 10) || 0;
    if (radical === undefined || strokes <= 0) {
      // 搜不到部首、排不了笔画数，收进来只会是坏数据
      continue;
    }
    const py = mandarin.trim();
    if (py.length === 0) {
      noPinyin.push(ch);
    }
    chars.push(ch);
    pinyin.push(py);
    pinyinSearch.push(stripTone(py));
    radicals.push(radical);
    radicalMains.push(tables.formToMain.get(radical) ?? radical); // 扩展 A/B：康熙部，能并组就并到 GF 0011 主部首
    strokeCounts.push(strokes);
    levels.push(String(tables.tghz.get(ch) ?? 0));
  }
  return { chars, pinyin, pinyinSearch, radicals, radicalMains, strokeCounts, levels, noPinyin, skipped };
}

/** 扩展包自检：数组对齐、无重复、拼音搜索串合法 */
function checkPack(label, table) {
  const n = table.chars.length;
  for (const arr of [table.pinyin, table.pinyinSearch, table.radicals,
    table.radicalMains, table.strokeCounts, table.levels]) {
    if (arr.length !== n) {
      throw new Error(`${label}数组长度不一致：${arr.length} != ${n}`);
    }
  }
  if (new Set(table.chars).size !== n) {
    throw new Error(`${label}有重复字`);
  }
  for (let i = 0; i < n; i++) {
    if (!/^[a-z ]*$/.test(table.pinyinSearch[i])) {
      throw new Error(`${label}拼音搜索串异常：「${table.chars[i]}」${table.pinyinSearch[i]}`);
    }
    if (!/^[0-3]$/.test(table.levels[i])) {
      throw new Error(`${label}规范级别异常：「${table.chars[i]}」${table.levels[i]}`);
    }
  }
}

function writePack(file, tier, start, end, table, note) {
  checkPack(note, table);
  assertPinyinTable(note, table);
  fs.writeFileSync(file, JSON.stringify({
    meta: `${note} (${table.chars.length} chars, ${codePointKey(start)}-${codePointKey(end)}). ` +
      `Pinyin/radical/stroke count from Unihan ${UCD_VERSION} ` +
      `(kMandarin/kRSUnicode/kTotalStrokes, Unicode License). No stroke geometry. ` +
      `Generated ${TODAY} by tools/extract-dict.mjs.`,
    generated: TODAY,
    ucdVersion: UCD_VERSION,
    tier,
    range: [codePointKey(start), codePointKey(end)],
    count: table.chars.length,
    chars: table.chars,
    pinyin: table.pinyin,
    pinyinSearch: table.pinyinSearch,
    radicals: table.radicals,
    radicalMains: table.radicalMains,
    // 扩展区不在 GF 0012 范围：1 = Unihan 康熙部首
    radicalSources: new Array(table.chars.length).fill('1').join(''),
    strokeCounts: table.strokeCounts,
    hasStrokes: new Array(table.chars.length).fill(0),
    tghz: table.levels.join('')
  }));
}

/** GF 0012 归部表：char → { main, form }。没有表时全部退回 Unihan 康熙部首。 */
function loadGf0012() {
  const map = new Map();
  if (!fs.existsSync(GF0012)) {
    log(`没有 ${path.relative(ROOT, GF0012)}，基本区部首沿用 Unihan 康熙口径`);
    return map;
  }
  for (const line of fs.readFileSync(GF0012, 'utf8').trim().split('\n')) {
    if (!line || line.startsWith('#')) {
      continue;
    }
    const cols = line.split('\t');
    if (cols[0] === 'char' || cols.length < 3 || !cols[0] || !cols[1] || !cols[2]) {
      continue;
    }
    const confidence = cols[4] ?? '';
    const changed = cols[7] === '1';
    if (confidence === 'conflict' || confidence === 'missing' ||
        confidence === 'strokemismatch' || confidence === 'proxymismatch' || (confidence === 'medium' && changed)) {
      continue;
    }
    map.set(cols[0], { main: cols[1], form: cols[2], confidence });
  }
  return map;
}

/** GF 0011 写法→主部首；旧康熙/附形都尽量并到同一组（氵→水、亻→人） */
function loadFormToMain() {
  const map = new Map();
  if (!fs.existsSync(GF0011_GROUPS)) return map;
  const groups = JSON.parse(fs.readFileSync(GF0011_GROUPS, 'utf8'));
  for (const [form, main] of Object.entries(groups.formToMain)) map.set(form, main);
  return map;
}

function main() {
  if (!fs.existsSync(INDEX) || !fs.existsSync(META)) {
    throw new Error('缺少 index.json / meta.json，请先跑 tools/extract-strokes.mjs 和 tools/extract-meta.mjs');
  }
  const index = JSON.parse(fs.readFileSync(INDEX, 'utf8'));
  const meta = JSON.parse(fs.readFileSync(META, 'utf8'));
  if (meta.count !== index.count) {
    throw new Error(`meta.json（${meta.count}）与 index.json（${index.count}）数量不一致`);
  }
  const oldMeta = new Map();
  for (let i = 0; i < meta.count; i++) {
    oldMeta.set(meta.chars[i], {
      pinyin: meta.pinyin[i],
      pinyinSearch: meta.pinyinSearch[i],
      radical: meta.radicals[i],
      // 新 meta.json 有这两列；老数据没有时退回「主部首 = 写法 / 康熙口径」
      radicalMain: meta.radicalMains?.[i] ?? meta.radicals[i],
      radicalSource: meta.radicalSources?.[i] ?? '1',
      strokeCount: index.strokeCounts[i]
    });
  }
  const hasStrokesSet = new Set(index.chars);
  const gf0012 = loadGf0012();
  const formToMain = loadFormToMain();

  const files = ensureUnihan();
  fetchTo(LICENSE_URL, files.license);
  const readings = parseUnihan(files.readings, new Set(['kMandarin', 'kTGHZ2013']));
  const irg = parseUnihan(files.irg, new Set(['kRSUnicode', 'kTotalStrokes']));
  const radicalMap = parseRadicals(files.radicals);
  const tghz = buildTghzLevels(readings);
  log(`Unihan ${UCD_VERSION}，部首映射 ${radicalMap.size} 个，` +
    `通用规范汉字表 ${tghz.size} 字（${TGHZ_COUNTS.join(' / ')}）`);

  const chars = [];
  const pinyin = [];
  const pinyinSearch = [];
  const radicals = [];
  const radicalMains = [];
  const radicalSources = [];
  const strokeCounts = [];
  const hasStrokes = [];
  const tghzLevels = [];
  const noPinyin = [];
  let inherited = 0;
  let fromUnihan = 0;

  for (let cp = RANGE_START; cp <= RANGE_END; cp++) {
    const ch = String.fromCodePoint(cp);
    const key = codePointKey(cp);
    chars.push(ch);
    tghzLevels.push(String(tghz.get(ch) ?? 0));
    const old = oldMeta.get(ch);
    if (old !== undefined) {
      inherited++;
      pinyin.push(old.pinyin);
      pinyinSearch.push(old.pinyinSearch);
      radicals.push(old.radical);
      radicalMains.push(old.radicalMain);
      radicalSources.push(old.radicalSource);
      strokeCounts.push(old.strokeCount);
      hasStrokes.push(hasStrokesSet.has(ch) ? 1 : 0);
      continue;
    }
    fromUnihan++;
    const rec = irg.get(key) ?? {};
    const mandarin = readings.get(key)?.kMandarin ?? '';
    const py = mandarin.trim();
    if (py.length === 0) {
      noPinyin.push(ch);
    }
    const radicalNo = parseInt((rec.kRSUnicode ?? '').split('.')[0], 10);
    const radical = Number.isFinite(radicalNo) ? (radicalMap.get(radicalNo) ?? '') : '';
    const strokes = parseInt(rec.kTotalStrokes ?? '0', 10) || 0;
    pinyin.push(py);
    pinyinSearch.push(stripTone(py));
    const gf = gf0012.get(ch);
    if (gf !== undefined) {
      radicals.push(gf.form);
      radicalMains.push(gf.main);
      radicalSources.push('0');
    } else {
      radicals.push(radical);
      radicalMains.push(formToMain.get(radical) ?? radical); // Unihan 康熙部，能并组就并到 GF 0011 主部首
      radicalSources.push('1');
    }
    strokeCounts.push(strokes);
    hasStrokes.push(hasStrokesSet.has(ch) ? 1 : 0);
  }

  // 原字库里还有 43 个基本区之外的字（CJK 部首补充、扩展 A 的部件字）。
  // 它们本来就能搜到、能看笔顺，扩字时不能丢：排在基本区之后原样保留。
  const extras = index.chars
    .filter((ch) => {
      const cp = ch.codePointAt(0);
      return cp < RANGE_START || cp > RANGE_END;
    })
    .sort((a, b) => (a.codePointAt(0) ?? 0) - (b.codePointAt(0) ?? 0));
  for (const ch of extras) {
    const old = oldMeta.get(ch);
    if (old === undefined) {
      throw new Error(`原字库的「${ch}」在 meta.json 里没有元数据`);
    }
    inherited++;
    chars.push(ch);
    pinyin.push(old.pinyin);
    pinyinSearch.push(old.pinyinSearch);
    radicals.push(old.radical);
    radicalMains.push(old.radicalMain);
    radicalSources.push(old.radicalSource);
    strokeCounts.push(old.strokeCount);
    hasStrokes.push(1);
    tghzLevels.push(String(tghz.get(ch) ?? 0));
  }

  const total = chars.length;
  if (total !== RANGE_END - RANGE_START + 1 + extras.length) {
    throw new Error(`字表数量异常：${total}`);
  }
  if (noPinyin.length > 0) {
    log(`无拼音 ${noPinyin.length} 字：${noPinyin.join('')}`);
  }
  const noRadical = radicals.filter((r) => r.length === 0).length;
  const noStrokes = strokeCounts.filter((n) => n <= 0).length;
  if (noRadical > 0 || noStrokes > 0) {
    throw new Error(`元数据缺失：部首 ${noRadical} 字、笔画数 ${noStrokes} 字`);
  }
  for (let i = 0; i < total; i++) {
    if (!/^[a-z ]*$/.test(pinyinSearch[i])) {
      throw new Error(`拼音搜索串异常：「${chars[i]}」${pinyinSearch[i]}`);
    }
  }
  assertPinyinTable('dict.json', { chars, pinyin, pinyinSearch });
  for (const [name, arr] of [['pinyin', pinyin], ['pinyinSearch', pinyinSearch],
    ['radicals', radicals], ['radicalMains', radicalMains], ['radicalSources', radicalSources],
    ['strokeCounts', strokeCounts], ['hasStrokes', hasStrokes], ['tghz', tghzLevels]]) {
    if (arr.length !== total) {
      throw new Error(`dict 数组长度不一致：${name}=${arr.length}，total=${total}`);
    }
  }

  fs.writeFileSync(OUT, JSON.stringify({
    meta: `Dictionary index for U+4E00-U+9FA5 plus ${extras.length} pre-existing CJK radical/Ext-A ` +
      `characters (${total} chars). Pinyin for the ${inherited} hanzi-writer-data characters ` +
      `from Make Me a Hanzi dictionary.txt (LGPL-3.0-or-later); the remaining ${fromUnihan} from ` +
      `Unihan ${UCD_VERSION} kMandarin/kRSUnicode/kTotalStrokes (Unicode License). ` +
      `Radicals: GF 0012-2009 for the basic block (main + form), Unihan Kangxi for Ext A/B and extras. ` +
      `Generated ${TODAY} by tools/extract-dict.mjs.`,
    generated: TODAY,
    ucdVersion: UCD_VERSION,
    count: total,
    chars,
    pinyin,
    pinyinSearch,
    radicals,
    radicalMains,
    radicalSources: radicalSources.join(''),
    strokeCounts,
    hasStrokes,
    tghz: tghzLevels.join('')
  }));

  // 扩展包：与 dict.json 同构、不带分笔几何，供「设置 → 扩展字库」按需加载
  const tables = { readings, irg, radicalMap, tghz, formToMain };
  const baseSet = new Set(chars);
  const extA = collectRange(EXT_A_START, EXT_A_END, baseSet, tables);
  const extB = collectRange(EXT_B_START, EXT_B_END, baseSet, tables);
  if (extA.chars.length === 0 || extB.chars.length === 0) {
    throw new Error(`扩展包为空：A=${extA.chars.length} B=${extB.chars.length}`);
  }
  writePack(EXT_A_OUT, 1, EXT_A_START, EXT_A_END, extA,
    'CJK Unified Ideographs Extension A lookup pack, excluding characters already in the base dictionary');
  writePack(EXT_B_OUT, 2, EXT_B_START, EXT_B_END, extB,
    'CJK Unified Ideographs Extension B lookup pack');

  // 设置页要显示各级字数，但不能为了显示去解析 1MB 的扩展包
  const baseStrokes = hasStrokes.filter((v) => v === 1).length;
  fs.writeFileSync(MANIFEST_OUT, JSON.stringify({
    generated: TODAY,
    ucdVersion: UCD_VERSION,
    base: total,
    strokes: baseStrokes,
    extA: extA.chars.length,
    extB: extB.chars.length,
    tier1: total + extA.chars.length,
    tier2: total + extA.chars.length + extB.chars.length,
    tghz: {
      level1: TGHZ_COUNTS[0],
      level2: TGHZ_COUNTS[1],
      level3: TGHZ_COUNTS[2],
      total: TGHZ_TOTAL
    }
  }, null, 2) + '\n');

  fs.mkdirSync(LIC_DIR, { recursive: true });
  const licenseText = fs.readFileSync(files.license, 'utf8');
  fs.writeFileSync(path.join(LIC_DIR, 'UNICODE-LICENSE.txt'), licenseText);
  fs.writeFileSync(path.join(LIC_DIR, 'DICTIONARY-NOTICE.txt'),
    `部首、拼音、笔画数与组词数据来源\n` +
    `================================\n\n` +
    `一、拼音、笔画与字义（有分笔笔顺数据的 ${inherited} 字）\n` +
    `拼音来源：Make Me a Hanzi 项目的 dictionary.txt\n` +
    `（github.com/skishore/makemeahanzi，其字典数据衍生自 Unihan 与 CJKlib）。\n` +
    `许可：LGPL-3.0-or-later。\n\n` +
    `二、部首归部（CJK 基本区 U+4E00–U+9FA5）\n` +
    `来源：GF 0012-2009《GB13000.1字符集汉字部首归部规范》\n` +
    `（教育部、国家语委 2009 年发布，语文出版社）与 GF 0011-2009《汉字部首表》。\n` +
    `本应用只使用规范的事实性归部结果，不复制规范正文、不随包分发规范原文。\n` +
    `基本区优先采用 GF 0012：每个字存 radical（字里实际出现的附形，如 ⺈、氵、亻）和\n` +
    `radicalMain（规范主部首，如 刀、水、人）；筛选取主部首，详情页显示「附形（主部首）」。\n` +
    `OCR/人工复核未能可靠归部的字沿用康熙部，radicalSources 标 1；已核定的标 0。\n` +
    `扩展 A/B 区与基本区外 ${extras.length} 个部首补充/扩展 A 部件字不在 GF 0012 范围，\n` +
    `继续使用 Unihan kRSUnicode 的康熙部首，radicalSources 标 1。\n\n` +
    `三、其余 ${fromUnihan + extA.chars.length + extB.chars.length} 字（暂无分笔笔顺数据）\n` +
    `拼音与笔画数来源：Unicode 字符数据库 Unihan ${UCD_VERSION}\n` +
    `（www.unicode.org/Public/${UCD_VERSION}/ucd/），字段 kMandarin（拼音）、\n` +
    `kRSUnicode（扩展区部首）、kTotalStrokes（笔画数）。\n` +
    `  · CJK 基本区中原来没有的 ${fromUnihan} 字（U+4E00–U+9FA5，部首仍走 GF 0012）\n` +
    `  · 扩展 A 区 ${extA.chars.length} 字（U+3400–U+4DBF，已去掉与基本区重复的 ${extA.skipped} 字）\n` +
    `  · 扩展 B 区 ${extB.chars.length} 字（U+20000–U+2A6DF）\n` +
    `许可：Unicode License（可商用，须保留版权与许可声明）。\n` +
    `完整许可文本见同目录 UNICODE-LICENSE.txt。\n\n` +
    `四、本应用中的改动\n` +
    `${TODAY}，由 tools/extract-dict.mjs 抽取上述字段，合并为与字表对齐的 JSON 数组：\n` +
    `  · strokes/dict.json：CJK 基本区 U+4E00–U+9FA5 共 ${total - extras.length} 字，\n` +
    `    后面保留原字库已有的 ${extras.length} 个部首补充/扩展 A 部件字；\n` +
    `  · strokes/dict-ext-a.json：扩展 A 区在基本区之外的 ${extA.chars.length} 字；\n` +
    `  · strokes/dict-ext-b.json：扩展 B 区 ${extB.chars.length} 字。\n` +
    `扩展包只在用户主动打开「扩展字库」后才会加载。\n` +
    `Unihan、Make Me a Hanzi 与 GF 0012 部分的改动同样按上述许可提供。\n\n` +
    `五、通用规范汉字表级别\n` +
    `来源：教育部、国家语言文字工作委员会 2013 年公布的《通用规范汉字表》\n` +
    `（共 ${TGHZ_TOTAL} 字：一级 ${TGHZ_COUNTS[0]}、二级 ${TGHZ_COUNTS[1]}、三级 ${TGHZ_COUNTS[2]}）。\n` +
    `一级、二级字表见 tools/data/tghz-level-1.txt、tghz-level-2.txt；\n` +
    `三级字表由 Unihan kTGHZ2013 全集减去一级、二级得出，并与公开转录交叉核对。\n` +
    `字典包的 tghz 字段逐字记录 0–3，0 表示未收入该表。\n` +
    `该表是公开发布的国家语言文字规范，本应用只做事实性标注。\n\n` +
    `六、简释与组词（9,574 个可见字）\n` +
    `简释：3,500 个一级字先由语言模型起草、逐条人工审校；2026-11-27 起另外\n` +
    `6,074 个字参考 Unicode Unihan ${UCD_VERSION} 的 kDefinition 与公开词典的义项，\n` +
    `由语言模型改写为 10–30 字的一句话简释，标为 draft，继续人工审校。\n` +
    `不复制任何字典、词典的释义原文。\n` +
    `组词：一级 3,500 字配 3–4 个常用词；用 jieba 中文分词词典（MIT 许可）的\n` +
    `词语和词频辅助筛选常用词，再经人工删改；发布包只保存最终词条，不包含\n` +
    `jieba 的释义或词频数据。\n` +
    `167 个无可靠来源的字暂用「生僻字，暂时没有简释」占位，后续补充。\n\n` +
    `七、简繁对照\n` +
    `来源：Unicode 字符数据库 Unihan ${UCD_VERSION} 的 kTraditionalVariant 与\n` +
    `kSimplifiedVariant 字段。收录《通用规范汉字表》一至三级字中、Unihan 给出\n` +
    `繁体对应的字组，由 tools/build-variants.mjs 生成 strokes/variants.json，\n` +
    `用于列表字形筛选、简繁搜索互通与详情页互链。\n` +
    `《通用规范汉字表》附件《规范字与繁体字、异体字对照表》尚未全量收录：\n` +
    `异体字暂不标注；「乾」「著」「於」等本身已收入规范字表的字按规范字显示，\n` +
    `不标为繁体专用字。\n` +
    `该部分同样按 Unicode License 分发，全文见同目录 UNICODE-LICENSE.txt。\n`);

  const bytes = Buffer.byteLength(fs.readFileSync(OUT, 'utf8'));
  const extABytes = Buffer.byteLength(fs.readFileSync(EXT_A_OUT, 'utf8'));
  const extBBytes = Buffer.byteLength(fs.readFileSync(EXT_B_OUT, 'utf8'));
  const withStrokes = baseStrokes;
  log(`dict.json：${total} 字（分笔 ${withStrokes}，仅元数据 ${total - withStrokes}），` +
    `无拼音 ${noPinyin.length} 字，${(bytes / 1024).toFixed(0)}KB`);
  log(`dict-ext-a.json：${extA.chars.length} 字（跳过基本区重复 ${extA.skipped}），` +
    `无拼音 ${extA.noPinyin.length} 字，${(extABytes / 1024).toFixed(0)}KB`);
  log(`dict-ext-b.json：${extB.chars.length} 字，无拼音 ${extB.noPinyin.length} 字，` +
    `${(extBBytes / 1024).toFixed(0)}KB`);
  log('完成');
}

main();
