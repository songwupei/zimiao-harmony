#!/usr/bin/env node
// 元数据管线：makemeahanzi dictionary.txt → rawfile/strokes/meta.json
//
// 产出（数组与 strokes/index.json 的 chars 按下标一一对应）：
//   pinyin       带声调拼音，多音字用空格分隔（缺失为空串，全部字都有部首）
//   pinyinSearch 去声调小写字母，供搜索匹配（"miáo"→"miao"；ü→u、v→u）
//   radicals     字形部首（氵 艹 扌 这种，与课本写法一致）
//
// 用法：
//   node tools/extract-meta.mjs                # 自动下载（缓存到 tools/.cache/）
//   node tools/extract-meta.mjs --source FILE  # 用本地 dictionary.txt
//
// 许可：dictionary.txt 来自 Make Me a Hanzi 项目，其字典数据衍生自 Unihan / CJKlib，
// 按 **LGPL-3.0-or-later** 分发（2026-10-08 按上游 COPYING 核实；此前误记为
// CC-CEDICT / CC BY-SA）。随包附 licenses/DICTIONARY-NOTICE.txt 与 licenses/LGPL.txt
// （后者含 Unihan 的 COPYRIGHT AND PERMISSION NOTICE —— 它要求注明数据已改动）。

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { execFileSync } from 'node:child_process';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const URL = 'https://cdn.jsdelivr.net/gh/skishore/makemeahanzi@master/dictionary.txt';
const CACHE = path.join(ROOT, 'tools/.cache/mmah-dictionary.txt');
const INDEX = path.join(ROOT, 'entry/src/main/resources/rawfile/strokes/index.json');
const OUT = path.join(ROOT, 'entry/src/main/resources/rawfile/strokes/meta.json');
const LIC_DIR = path.join(ROOT, 'entry/src/main/resources/rawfile/licenses');
const GF0012 = path.join(ROOT, 'tools/data/radicals/gf0012.tsv');
const GF0011_GROUPS = path.join(ROOT, 'tools/data/radicals/gf0011-groups.json');
const TODAY = new Date().toISOString().slice(0, 10);

const log = (m) => console.log(`[meta] ${m}`);

/** 拼音去声调：NFD 拆分后去掉组合符号（ü→u 自动完成） */
function stripTone(s) {
  return s.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase();
}

function loadDictionary() {
  const argIdx = process.argv.indexOf('--source');
  if (argIdx !== -1) {
    const f = process.argv[argIdx + 1];
    if (!f || !fs.existsSync(f)) throw new Error(`--source 文件不存在：${f}`);
    return fs.readFileSync(f, 'utf8');
  }
  if (!fs.existsSync(CACHE)) {
    fs.mkdirSync(path.dirname(CACHE), { recursive: true });
    log(`下载 ${URL}`);
    execFileSync('curl', ['-fsSL', '--max-time', '120', '-o', CACHE, URL], { stdio: 'inherit' });
  }
  return fs.readFileSync(CACHE, 'utf8');
}

const index = JSON.parse(fs.readFileSync(INDEX, 'utf8'));
const chars = index.chars;

const dict = new Map();
for (const line of loadDictionary().trim().split('\n')) {
  const rec = JSON.parse(line);
  dict.set(rec.character, rec);
}

/**
 * GF 0012 归部表（char\tmain\tform\t……）。
 * 没有这张表时退回 MMAH 的康熙部首，并在 radicalSources 里标 1；
 * 有表时 9,574 字用规范值，radicalSources 标 0。
 */
function loadGf0012() {
  const map = new Map();
  if (!fs.existsSync(GF0012)) {
    log(`没有 ${path.relative(ROOT, GF0012)}，部首退回 MMAH/康熙口径`);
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
    // conflict/missing 的先不用；medium 且归部有变化的也先不用：
    // 宁可退回康熙，也不要把 OCR 没把握的改动写进发布包。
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

const gf0012 = loadGf0012();
// 康熙/MMAH 的旧写法也要尽量归到 GF 0011 主部首，筛选分组才一致（氵→水、亻→人）
const formToMain = new Map();
if (fs.existsSync(GF0011_GROUPS)) {
  const groups = JSON.parse(fs.readFileSync(GF0011_GROUPS, 'utf8'));
  for (const [form, main] of Object.entries(groups.formToMain)) formToMain.set(form, main);
}
const pinyin = [];
const pinyinSearch = [];
const radicals = [];
const radicalMains = [];
const radicalSources = [];
let missing = 0;
let noPinyin = 0;
let gfCovered = 0;

// MMAH 的首读音不总是日常最常用读音（如 肋 lē、杠 gāng）。
// 这几个字按常用读音重排，第二个读音仍保留，搜索也能匹配。
const PINYIN_ORDER_FIXES = new Map([
  ['肋', ['lèi', 'lē']],
  ['杠', ['gàng', 'gāng']],
  ['驯', ['xùn', 'xún']],
  ['罗', ['luó', 'luō']],
  ['迹', ['jì', 'jī']],
  ['绩', ['jì', 'jī']],
  ['卓', ['zhuó', 'zhuō']],
  ['拓', ['tuò', 'tà']],
  ['著', ['zhù', 'zhe']],
  ['沈', ['shěn', 'chén']],
  ['瞭', ['liào', 'liǎo']],
  ['乾', ['qián', 'gān']],
  ['咳', ['ké', 'hāi']],
  ['绷', ['bēng', 'běng']],
  ['辗', ['zhǎn', 'niǎn']],
  ['臊', ['sào', 'sāo']],
  ['啥', ['shá', 'shà']],
  ['茄', ['qié', 'jiā']],
  ['甚', ['shèn', 'shén']],
  ['怔', ['zhèng', 'zhēng']],
  ['拽', ['zhuài', 'zhuāi', 'yè']],
  ['挣', ['zhèng', 'zhēng']],
  ['削', ['xiāo', 'xuē']],
  ['耙', ['pá', 'bà']],
  ['掺', ['chān', 'càn']],
  ['椎', ['zhuī', 'chuí']],
  ['琢', ['zhuó', 'zuó']],
  ['晃', ['huàng', 'huǎng']],
  ['脊', ['jǐ', 'jí']],
]);

// 少数几个字 MMAH 给的读音里混有不常用的异读，直接按常用读音整组替换。
const PINYIN_REPLACES = new Map([
  ['甸', ['diàn']],
  ['呢', ['ne', 'ní']],
]);

for (const ch of chars) {
  const rec = dict.get(ch);
  if (rec === undefined) {
    missing++;
    pinyin.push('');
    pinyinSearch.push('');
    radicals.push('');
    radicalMains.push('');
    radicalSources.push('1');
    continue;
  }
  const replace = PINYIN_REPLACES.get(ch);
  const fix = PINYIN_ORDER_FIXES.get(ch);
  const readings = replace || (fix ? [...new Set([...fix, ...(rec.pinyin || [])])] : (rec.pinyin || []));
  const py = readings.join(' ');
  if (py.length === 0) noPinyin++;
  pinyin.push(py);
  pinyinSearch.push(readings.map(stripTone).join(' '));
  const gf = gf0012.get(ch);
  if (gf !== undefined) {
    radicals.push(gf.form);
    radicalMains.push(gf.main);
    radicalSources.push('0');
    gfCovered++;
  } else {
    const oldForm = rec.radical || '';
    radicals.push(oldForm);
    radicalMains.push(formToMain.get(oldForm) ?? oldForm);
    radicalSources.push('1');
  }
}

if (missing > 0) {
  throw new Error(`有 ${missing} 个字在字典里找不到，字表与字典不匹配，检查数据源`);
}
for (const [name, arr] of [['pinyin', pinyin], ['pinyinSearch', pinyinSearch],
  ['radicals', radicals], ['radicalMains', radicalMains], ['radicalSources', radicalSources]]) {
  if (arr.length !== chars.length) {
    throw new Error(`meta 数组长度不一致：${name}=${arr.length}，chars=${chars.length}`);
  }
}
if (gfCovered !== chars.length) {
  log(`GF 0012 覆盖 ${gfCovered}/${chars.length} 字，其余 ${chars.length - gfCovered} 字沿用 MMAH 康熙部首`);
}

fs.writeFileSync(OUT, JSON.stringify({
  meta: `Pinyin from Make Me a Hanzi dictionary.txt (Unihan/CJKlib derived, LGPL-3.0-or-later); ` +
    `radicals from GF 0012-2009 for ${gfCovered} chars (form + main), MMAH/Kangxi fallback for the rest. ` +
    `Extracted ${TODAY} by tools/extract-meta.mjs. See licenses/DICTIONARY-NOTICE.txt and licenses/LGPL.txt.`,
  generated: TODAY,
  count: chars.length,
  chars,
  pinyin,
  pinyinSearch,
  radicals,
  radicalMains,
  radicalSources: radicalSources.join(''),
}));

// DICTIONARY-NOTICE.txt 由 tools/extract-dict.mjs 统一生成（含扩展字库与规范级别说明），
// 这里不再覆盖，避免把完整来源声明写回旧模板。

const radicalKinds = new Set(radicals.filter((r) => r.length > 0));
const bytes = Buffer.byteLength(fs.readFileSync(OUT, 'utf8'));
log(`meta.json：${chars.length} 字，部首 ${radicalKinds.size} 种，无拼音 ${noPinyin} 字，${(bytes / 1024).toFixed(0)}KB`);
log('完成');
