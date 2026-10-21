#!/usr/bin/env node
// 字典字表管线：CJK 基本区 20,902 字 → rawfile/strokes/dict.json
//
// 现有 9,574 字沿用 Make Me a Hanzi 的拼音/部首（多音字、课本部首写法更完整）；
// 其余字从 Unihan 补 kMandarin / kRSUnicode / kTotalStrokes。
//
// 产出：
//   entry/src/main/resources/rawfile/strokes/dict.json
//     chars / pinyin / pinyinSearch / radicals / strokeCounts / hasStrokes
//     全部数组与 chars 按下标一一对齐，count = 20,902。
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
const LIC_DIR = path.join(ROOT, 'entry/src/main/resources/rawfile/licenses');
const TODAY = new Date().toISOString().slice(0, 10);

/** CJK 基本区：日常用字与绝大多数人名用字的范围 */
const RANGE_START = 0x4e00;
const RANGE_END = 0x9fa5;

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

/** 拼音去声调：NFD 拆掉组合符号（ü→u），只留小写字母和空格 */
function stripTone(s) {
  return s
    .normalize('NFD')
    .toLowerCase()
    .replace(/[^a-z ]+/g, ' ')
    .trim()
    .replace(/\s+/g, ' ');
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
      strokeCount: index.strokeCounts[i]
    });
  }
  const hasStrokesSet = new Set(index.chars);

  const files = ensureUnihan();
  fetchTo(LICENSE_URL, files.license);
  const readings = parseUnihan(files.readings, new Set(['kMandarin']));
  const irg = parseUnihan(files.irg, new Set(['kRSUnicode', 'kTotalStrokes']));
  const radicalMap = parseRadicals(files.radicals);
  log(`Unihan ${UCD_VERSION}，部首映射 ${radicalMap.size} 个`);

  const chars = [];
  const pinyin = [];
  const pinyinSearch = [];
  const radicals = [];
  const strokeCounts = [];
  const hasStrokes = [];
  const noPinyin = [];
  let inherited = 0;
  let fromUnihan = 0;

  for (let cp = RANGE_START; cp <= RANGE_END; cp++) {
    const ch = String.fromCodePoint(cp);
    const key = codePointKey(cp);
    chars.push(ch);
    const old = oldMeta.get(ch);
    if (old !== undefined) {
      inherited++;
      pinyin.push(old.pinyin);
      pinyinSearch.push(old.pinyinSearch);
      radicals.push(old.radical);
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
    radicals.push(radical);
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
    strokeCounts.push(old.strokeCount);
    hasStrokes.push(1);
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

  fs.writeFileSync(OUT, JSON.stringify({
    meta: `Dictionary index for U+4E00-U+9FA5 plus ${extras.length} pre-existing CJK radical/Ext-A ` +
      `characters (${total} chars). Pinyin/radical for the ${inherited} hanzi-writer-data characters ` +
      `from Make Me a Hanzi dictionary.txt (LGPL-3.0-or-later); the remaining ${fromUnihan} from ` +
      `Unihan ${UCD_VERSION} kMandarin/kRSUnicode/kTotalStrokes (Unicode License). ` +
      `Generated ${TODAY} by tools/extract-dict.mjs.`,
    generated: TODAY,
    ucdVersion: UCD_VERSION,
    count: total,
    chars,
    pinyin,
    pinyinSearch,
    radicals,
    strokeCounts,
    hasStrokes
  }));

  fs.mkdirSync(LIC_DIR, { recursive: true });
  const licenseText = fs.readFileSync(files.license, 'utf8');
  fs.writeFileSync(path.join(LIC_DIR, 'UNICODE-LICENSE.txt'), licenseText);
  fs.writeFileSync(path.join(LIC_DIR, 'DICTIONARY-NOTICE.txt'),
    `部首、拼音与笔画数数据来源\n` +
    `================================\n\n` +
    `一、现有 ${inherited} 字（有分笔笔顺数据的字）\n` +
    `来源：Make Me a Hanzi 项目的 dictionary.txt\n` +
    `（github.com/skishore/makemeahanzi，其字典数据衍生自 Unihan 与 CJKlib）。\n` +
    `许可：LGPL-3.0-or-later。\n\n` +
    `二、新增的 ${fromUnihan} 字（暂无分笔笔顺数据）\n` +
    `来源：Unicode 字符数据库 Unihan ${UCD_VERSION}\n` +
    `（www.unicode.org/Public/${UCD_VERSION}/ucd/），字段 kMandarin（拼音）、\n` +
    `kRSUnicode（部首）、kTotalStrokes（笔画数）。\n` +
    `许可：Unicode License（可商用，须保留版权与许可声明）。\n` +
    `完整许可文本见同目录 UNICODE-LICENSE.txt。\n\n` +
    `三、本应用中的改动\n` +
    `${TODAY}，由 tools/extract-dict.mjs 抽取上述字段，把部首编号转换为部首字，\n` +
    `合并为与字表对齐的 JSON 数组（strokes/dict.json），按 CJK 基本区\n` +
    `U+4E00–U+9FA5 共 ${total - extras.length} 字排列，后面保留原字库已有的\n` +
    `${extras.length} 个部首补充/扩展 A 部件字；字段内容未改动。\n` +
    `改后的数据同样按上述两份许可提供。\n`);

  const bytes = Buffer.byteLength(fs.readFileSync(OUT, 'utf8'));
  const withStrokes = hasStrokes.filter((v) => v === 1).length;
  log(`dict.json：${total} 字（分笔 ${withStrokes}，仅元数据 ${total - withStrokes}），` +
    `无拼音 ${noPinyin.length} 字，${(bytes / 1024).toFixed(0)}KB`);
  log('完成');
}

main();
