#!/usr/bin/env node
// 全量数据端到端校验：拿 rawfile 里真实要发货的数据，按 StrokeDataLoader 在
// 设备上用的同一套公式（码点 >> 6 << 6 → b<hex>.json）把每个字取一遍，
// 并用真实 PathParser 把每条笔画路径全解析。
//
// 抓的是这类哑弹：字表里有、分片里没有；路径解析出不来命令；
// 笔画数与 index 对不上；中线点缺失。
//
// 用法：node tools/verify-data.mjs    （退出码非 0 即有断言失败）

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { pinyinPairError } from './lib/pinyin.mjs';
import { syncSources } from './lib/sync-sources.mjs';

syncSources(['PathParser']);
const { PathParser } = await import('./.cache/PathParser.ts');

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const DIR = path.join(ROOT, 'entry/src/main/resources/rawfile/strokes');
const BUCKET_BITS = 6; // 与 StrokeDataLoader.BUCKET_BITS 一致

let failures = 0;
const fail = (msg) => { failures++; if (failures <= 20) console.log(`  FAIL ${msg}`); };

const t0 = Date.now();
const index = JSON.parse(fs.readFileSync(path.join(DIR, 'index.json'), 'utf8'));
console.log(`字表 ${index.count} 字，strokeCounts ${index.strokeCounts.length} 项`);

if (index.chars.length !== index.count || index.strokeCounts.length !== index.count) {
  fail('index 的 count 与 chars/strokeCounts 长度不一致');
}

// 默认档拼音单独校验：骉/驫 这类字不在默认档，但 meta 的派生口径必须一致。
const metaPath = path.join(DIR, 'meta.json');
if (!fs.existsSync(metaPath)) {
  fail('meta.json 缺失');
} else {
  const meta = JSON.parse(fs.readFileSync(metaPath, 'utf8'));
  if (meta.chars.length !== meta.count || meta.pinyin.length !== meta.count ||
      meta.pinyinSearch.length !== meta.count) {
    fail('meta 的 count 与 chars/pinyin/pinyinSearch 长度不一致');
  }
  for (let i = 0; i < meta.count; i++) {
    const error = pinyinPairError(meta.pinyin[i], meta.pinyinSearch[i], meta.chars[i]);
    if (error) fail(`meta ${error}`);
  }
}

// 分片整体读入（353 个文件约 29MB，node 侧没问题）
const shardFiles = fs.readdirSync(DIR).filter((f) => f.startsWith('b') && f.endsWith('.json'));
const shards = new Map();
for (const f of shardFiles) {
  shards.set(f.replace(/\.json$/, ''), JSON.parse(fs.readFileSync(path.join(DIR, f), 'utf8')));
}
console.log(`分片 ${shards.size} 个`);

// dict.json：应用真正加载的字表（CJK 基本区 20,902 + 原字库 43 个扩展/部件字）。
// 所有字段必须与 chars 按下标一一对齐；有分笔数据的字必须能在分片里取到。
const dictPath = path.join(DIR, 'dict.json');
if (!fs.existsSync(dictPath)) {
  fail('dict.json 缺失（列表/搜索/详情都从它取字）');
} else {
  const dict = JSON.parse(fs.readFileSync(dictPath, 'utf8'));
  const keys = ['chars', 'pinyin', 'pinyinSearch', 'radicals', 'strokeCounts', 'hasStrokes'];
  if (dict.count !== dict.chars.length) {
    fail(`dict.count=${dict.count} 与 chars 长度 ${dict.chars.length} 不一致`);
  }
  for (const k of keys) {
    if (dict[k].length !== dict.count) fail(`dict.${k} 长度 ${dict[k].length} ≠ count ${dict.count}`);
  }
  const dictSet = new Set(dict.chars);
  if (dictSet.size !== dict.count) fail(`dict.chars 有重复：${dict.count - dictSet.size} 个`);

  // 黄金字：锁住这次修复的源头（Unihan 补拼音 + NFD 去声调）。
  const pinyinGolden = [
    ['骉', 'biāo', 'biao'],
    ['驫', 'biāo', 'biao'],
    ['丆', 'hǎn', 'han'],
    ['乾', 'qián gān', 'qian gan'],
    ['了', 'le liǎo', 'le liao'],
    ['淼', 'miǎo', 'miao'],
    ['国', 'guó', 'guo'],
  ];
  for (const [ch, pinyin, search] of pinyinGolden) {
    const i = dict.chars.indexOf(ch);
    if (i < 0) {
      fail(`黄金字「${ch}」不在 dict.json`);
    } else if (dict.pinyin[i] !== pinyin || dict.pinyinSearch[i] !== search) {
      fail(`黄金字「${ch}」拼音不对：${JSON.stringify(dict.pinyin[i])} / ` +
        `${JSON.stringify(dict.pinyinSearch[i])}，应为 ${JSON.stringify(pinyin)} / ${JSON.stringify(search)}`);
    }
  }

  // 主部首/来源：0 = GF 0012，1 = 康熙/Unihan；扩展区应全为 1
  const mains = dict.radicalMains ?? [];
  const sources = typeof dict.radicalSources === 'string' ? dict.radicalSources : '';
  if (mains.length !== dict.count) fail(`dict.radicalMains 长度 ${mains.length} ≠ count ${dict.count}`);
  if (sources.length !== dict.count) fail(`dict.radicalSources 长度 ${sources.length} ≠ count ${dict.count}`);
  let gfRadicals = 0;
  for (let i = 0; i < dict.count; i++) {
    if (!mains[i]) fail(`「${dict.chars[i]}」缺主部首`);
    if (sources[i] === '0') {
      gfRadicals++;
    } else if (sources[i] !== '1') {
      fail(`「${dict.chars[i]}」部首来源异常：${sources[i]}`);
    }
  }

  // 基本区必须一字不缺（这是「2 万多字」的口径）
  let missingBase = 0;
  for (let cp = 0x4e00; cp <= 0x9fa5; cp++) {
    if (!dictSet.has(String.fromCodePoint(cp))) missingBase++;
  }
  if (missingBase > 0) fail(`CJK 基本区缺 ${missingBase} 字`);

  // 分片里的字必须都在 dict 里，否则列表里搜不到
  const dictStrokeSet = new Set();
  const indexCountMap = new Map();
  for (let i = 0; i < index.chars.length; i++) indexCountMap.set(index.chars[i], index.strokeCounts[i]);

  let radicalMissing = 0;
  let pinyinMissing = 0;
  for (let i = 0; i < dict.count; i++) {
    const ch = dict.chars[i];
    if (!(dict.strokeCounts[i] > 0)) fail(`「${ch}」笔画数缺失`);
    if (!dict.radicals[i]) {
      radicalMissing++;
      if (radicalMissing <= 5) fail(`「${ch}」缺部首`);
    }
    if (!/^[a-z ]*$/.test(dict.pinyinSearch[i])) {
      fail(`「${ch}」拼音搜索串异常：${dict.pinyinSearch[i]}`);
    }
    const pinyinError = pinyinPairError(dict.pinyin[i], dict.pinyinSearch[i], ch);
    if (pinyinError) fail(pinyinError);
    if (dict.pinyinSearch[i].length > 0 && dict.pinyin[i].length === 0) {
      fail(`「${ch}」有搜索拼音但无声调拼音`);
    }
    if (dict.pinyin[i].length === 0) pinyinMissing++;
    if (dict.hasStrokes[i] === 1) {
      dictStrokeSet.add(ch);
      const n = indexCountMap.get(ch);
      if (n === undefined) {
        fail(`「${ch}」标了有分笔数据，但不在 index.json 里`);
      } else if (n !== dict.strokeCounts[i]) {
        fail(`「${ch}」笔画数与分笔数据对不上：${dict.strokeCounts[i]} vs ${n}`);
      }
    } else if (indexCountMap.has(ch)) {
      fail(`「${ch}」在 index.json 里有分笔数据，但 dict 标成没有`);
    }
  }
  for (const ch of index.chars) {
    if (!dictSet.has(ch)) fail(`分片字「${ch}」不在 dict.json 里`);
  }
  if (dictStrokeSet.size !== index.chars.length) {
    fail(`dict 中有分笔数据的字 ${dictStrokeSet.size} ≠ 分片字数 ${index.chars.length}`);
  }

  // GF 0012 金标：归部 + 显示附形都必须对上（防止 data 管线回退时悄悄改坏）
  const GOLD = {
    兔: ['刀', '⺈'], 免: ['刀', '⺈'], 争: ['刀', '⺈'], 化: ['人', '亻'],
    元: ['一', '一'], 充: ['亠', '亠'], 克: ['十', '十'], 六: ['亠', '亠'],
    冬: ['夂', '夂'], 军: ['冖', '冖'], 去: ['土', '土'], 意: ['音', '音'],
    居: ['尸', '尸'], 电: ['田', '田'], 彬: ['木', '木'], 赣: ['音', '音'],
    闻: ['门', '门'], 颖: ['页', '页'], 都: ['邑', '阝'],
  };
  for (const [ch, [main, form]] of Object.entries(GOLD)) {
    const i = dict.chars.indexOf(ch);
    if (i < 0) {
      fail(`金标「${ch}」不在 dict.json`);
      continue;
    }
    if (dict.radicalMains[i] !== main) {
      fail(`金标「${ch}」主部首 ${dict.radicalMains[i]} ≠ ${main}`);
    }
    if (dict.radicals[i] !== form) {
      fail(`金标「${ch}」显示附形 ${dict.radicals[i]} ≠ ${form}`);
    }
  }

  const radicalKinds = new Set(dict.radicals).size;
  console.log(`dict.json：${dict.count} 字，分笔 ${dictStrokeSet.size}，仅元数据 ${dict.count - dictStrokeSet.size}，` +
    `部首 ${radicalKinds} 种，无拼音 ${pinyinMissing} 字，缺部首 ${radicalMissing} 字`);

  // —— 规范级别（dict + 两个扩展包）——
  const tghz = typeof dict.tghz === 'string' ? dict.tghz : '';
  if (tghz.length !== dict.count) {
    fail(`dict.tghz 长度 ${tghz.length} ≠ count ${dict.count}`);
  }
  const levels = new Map();
  const levelCounts = [0, 0, 0, 0];
  for (let i = 0; i < dict.count; i++) {
    const lv = tghz.charCodeAt(i) - 48;
    if (!(lv >= 0 && lv <= 3)) {
      fail(`「${dict.chars[i]}」规范级别异常：${tghz[i]}`);
      continue;
    }
    if (lv > 0) levels.set(dict.chars[i], lv);
    levelCounts[lv]++;
  }

  // —— 扩展包：与 dict 同构、无分笔几何、与基本区不重复 ——
  const allChars = new Set(dict.chars);
  function verifyExt(name, expected, lo, hi) {
    const file = path.join(DIR, name);
    if (!fs.existsSync(file)) {
      fail(`${name} 缺失`);
      return null;
    }
    const d = JSON.parse(fs.readFileSync(file, 'utf8'));
    if (d.count !== expected || d.chars.length !== expected) {
      fail(`${name} 应为 ${expected} 字，实际 count=${d.count} chars=${d.chars.length}`);
    }
    for (const k of ['pinyin', 'pinyinSearch', 'radicals', 'strokeCounts', 'hasStrokes']) {
      if (d[k].length !== d.count) fail(`${name}.${k} 长度 ${d[k].length} ≠ count ${d.count}`);
    }
    const t = typeof d.tghz === 'string' ? d.tghz : '';
    if (t.length !== d.count) fail(`${name}.tghz 长度 ${t.length} ≠ count ${d.count}`);
    const mains = d.radicalMains ?? [];
    const sources = typeof d.radicalSources === 'string' ? d.radicalSources : '';
    if (mains.length !== d.count) fail(`${name}.radicalMains 长度 ${mains.length} ≠ count ${d.count}`);
    if (sources.length !== d.count) fail(`${name}.radicalSources 长度 ${sources.length} ≠ count ${d.count}`);
    const seen = new Set();
    let noRadical = 0;
    let noStrokes = 0;
    let withGeometry = 0;
    for (let i = 0; i < d.count; i++) {
      const ch = d.chars[i];
      const cp = ch.codePointAt(0);
      if (seen.has(ch) || allChars.has(ch)) fail(`${name} 的「${ch}」与其他字表重复`);
      seen.add(ch);
      if (cp < lo || cp > hi) fail(`${name} 的「${ch}」不在 U+${lo.toString(16)}–U+${hi.toString(16)}`);
      if (!(d.strokeCounts[i] > 0)) {
        noStrokes++;
        if (noStrokes <= 5) fail(`${name} 的「${ch}」笔画数缺失`);
      }
      if (!d.radicals[i]) {
        noRadical++;
        if (noRadical <= 5) fail(`${name} 的「${ch}」缺部首`);
      }
      if (!mains[i]) fail(`${name} 的「${ch}」缺主部首`);
      if (sources[i] !== '1') fail(`${name} 的「${ch}」部首来源应为康熙（1），实际 ${sources[i]}`);
      if (d.hasStrokes[i] !== 0) withGeometry++;
      if (!/^[a-z ]*$/.test(d.pinyinSearch[i])) fail(`${name} 的「${ch}」拼音搜索串异常`);
      const pinyinError = pinyinPairError(d.pinyin[i], d.pinyinSearch[i], ch);
      if (pinyinError) fail(`${name} ${pinyinError}`);
      if (d.pinyinSearch[i].length > 0 && d.pinyin[i].length === 0) {
        fail(`${name} 的「${ch}」有搜索拼音但无声调拼音`);
      }
      const lv = t.charCodeAt(i) - 48;
      if (!(lv >= 0 && lv <= 3)) {
        fail(`${name} 的「${ch}」规范级别异常：${t[i]}`);
        continue;
      }
      if (lv > 0) levels.set(ch, lv);
      levelCounts[lv]++;
    }
    if (withGeometry > 0) fail(`${name} 有 ${withGeometry} 字标了分笔数据，扩展包不应带几何`);
    for (const ch of d.chars) allChars.add(ch);
    console.log(`${name}：${d.count} 字，部首 ${new Set(d.radicals).size} 种，缺部首 ${noRadical} 字`);
    return d;
  }
  const extA = verifyExt('dict-ext-a.json', 6561, 0x3400, 0x4dbf);
  const extB = verifyExt('dict-ext-b.json', 42720, 0x20000, 0x2a6df);

  // —— 各级字数清单（设置页显示，必须和实际数据一致）——
  const manifestPath = path.join(DIR, 'dict-manifest.json');
  if (!fs.existsSync(manifestPath)) {
    fail('dict-manifest.json 缺失（设置页字数要靠它）');
  } else {
    const m = JSON.parse(fs.readFileSync(manifestPath, 'utf8'));
    const extACount = extA === null ? -1 : extA.count;
    const extBCount = extB === null ? -1 : extB.count;
    if (m.base !== dict.count) fail(`manifest.base=${m.base} ≠ dict ${dict.count}`);
    if (m.strokes !== dictStrokeSet.size) fail(`manifest.strokes=${m.strokes} ≠ 分笔 ${dictStrokeSet.size}`);
    if (m.extA !== extACount) fail(`manifest.extA=${m.extA} ≠ ${extACount}`);
    if (m.extB !== extBCount) fail(`manifest.extB=${m.extB} ≠ ${extBCount}`);
    if (m.tier1 !== dict.count + extACount) fail(`manifest.tier1=${m.tier1} ≠ ${dict.count + extACount}`);
    if (m.tier2 !== dict.count + extACount + extBCount) {
      fail(`manifest.tier2=${m.tier2} ≠ ${dict.count + extACount + extBCount}`);
    }
  }

  // —— 兼容汉字 / 角色层补充字（1.4.2 起不进可见字表）——
  const isCompat = (ch) => {
    const cp = ch.codePointAt(0);
    return (cp >= 0xf900 && cp <= 0xfaff) || (cp >= 0x2f800 && cp <= 0x2fa1f);
  };
  for (const [name, d] of [['dict', dict], ['dict-ext-a', extA], ['dict-ext-b', extB]]) {
    if (!d) continue;
    const bad = d.chars.filter(isCompat);
    if (bad.length > 0) {
      fail(`${name} 含 ${bad.length} 个兼容汉字（应 NFKC 折叠，不能进可见表）：${bad.slice(0, 5).join(' ')}`);
    }
  }
  if (dictStrokeSet.size !== 9574) {
    fail(`默认可练/可见字应为 9,574，实际 ${dictStrokeSet.size}`);
  }
  if (dict.count + (extA?.count ?? 0) !== 27506) {
    fail(`tier 1 应为 27,506，实际 ${dict.count + (extA?.count ?? 0)}`);
  }
  if (dict.count + (extA?.count ?? 0) + (extB?.count ?? 0) !== 70226) {
    fail(`tier 2 应为 70,226，实际 ${dict.count + (extA?.count ?? 0) + (extB?.count ?? 0)}`);
  }
  const tradPath = path.join(DIR, 'traditional-library.json');
  if (!fs.existsSync(tradPath)) {
    fail('traditional-library.json 缺失（简繁角色层）');
  } else {
    const trad = JSON.parse(fs.readFileSync(tradPath, 'utf8'));
    const sup = trad.supplement ?? [];
    if (sup.length !== 49) fail(`traditional supplement 应为 49，实际 ${sup.length}`);
    for (const s of sup) {
      if (dictSet.has(s.char)) fail(`supplement「${s.char}」混进了 dict`);
      if (!isCompat(s.char)) {
        // 3 个 Ext C 不是兼容字，但同样不在 70,226 内，只做角色层
        const cp = s.char.codePointAt(0);
        if (cp < 0x20000 || cp > 0x3ffff) fail(`supplement「${s.char}」既不是兼容字也不在扩展区`);
      }
    }
  }
  const vrPath = path.join(DIR, 'variants-region.json');
  if (fs.existsSync(vrPath)) {
    const vr = JSON.parse(fs.readFileSync(vrPath, 'utf8'));
    const bad = [];
    for (const e of vr.entries ?? []) {
      if (isCompat(e.standard)) bad.push(e.standard);
      for (const k of ['cnTrad', 'cnVariants', 'cnAliases', 'twStandard']) {
        for (const f of e[k] ?? []) if (isCompat(f.char)) bad.push(f.char);
      }
    }
    if (bad.length > 0) fail(`variants-region 含 ${bad.length} 个兼容汉字：${bad.slice(0, 5).join(' ')}`);
  }

  // —— 一级/二级字表必须与打包数据逐字对上；三级只能查总数 ——
  const readLevelFile = (file, expected) => {
    const chars = fs.readFileSync(file, 'utf8').split('\n').map((s) => s.trim()).filter((s) => s.length > 0);
    if (chars.length !== expected) fail(`${path.basename(file)} 应为 ${expected} 字，实际 ${chars.length}`);
    return chars;
  };
  const level1 = readLevelFile(path.join(ROOT, 'tools/data/tghz-level-1.txt'), 3500);
  const level2 = readLevelFile(path.join(ROOT, 'tools/data/tghz-level-2.txt'), 3000);
  let l1Found = 0;
  for (const ch of level1) {
    const lv = levels.get(ch);
    if (lv === undefined) continue;
    if (lv !== 1) fail(`「${ch}」应为一级字，实际 ${lv}`);
    l1Found++;
  }
  let l2Found = 0;
  for (const ch of level2) {
    const lv = levels.get(ch);
    if (lv === undefined) continue;
    if (lv !== 2) fail(`「${ch}」应为二级字，实际 ${lv}`);
    l2Found++;
  }
  if (l1Found !== 3500) fail(`一级字只找到 ${l1Found}/3500`);
  // 二级缺 1 字：𬉼（U+2C27C，扩展 E 区，当前字库只到扩展 B）
  if (l2Found !== 2999) fail(`二级字只找到 ${l2Found}/2999`);
  if (levelCounts[1] !== 3500) fail(`一级字打包 ${levelCounts[1]} 字，应为 3500`);
  if (levelCounts[2] !== 2999) fail(`二级字打包 ${levelCounts[2]} 字，应为 2999`);
  if (levelCounts[3] !== 1443) fail(`三级字打包 ${levelCounts[3]} 字，应为 1443`);
  console.log(`规范级别：一级 ${levelCounts[1]} / 二级 ${levelCounts[2]} / 三级 ${levelCounts[3]}，` +
    `未收入 ${levelCounts[0]} 字（表内另有 163 字在扩展 C 及以后，当前字库不含）`);
}

// 分片内的字必须也在 index 里（防孤儿数据），且无跨桶重复
const indexSet = new Set(index.chars);
const seen = new Set();
for (const [name, shard] of shards) {
  for (const ch of shard.chars) {
    if (!indexSet.has(ch)) fail(`分片 ${name} 的「${ch}」不在 index 里`);
    if (seen.has(ch)) fail(`「${ch}」在多个分片里重复出现`);
    seen.add(ch);
  }
  if (shard.chars.length !== shard.data.length) fail(`分片 ${name} chars/data 长度不一致`);
}

let totalStrokes = 0;
let maxPath = 0;
let maxShardChars = 0;
let minShardChars = Infinity;

for (let i = 0; i < index.chars.length; i++) {
  const ch = index.chars[i];
  const cp = ch.codePointAt(0);
  if (cp > 0xffff) fail(`「${ch}」是 BMP 外字符，加载公式需要复查`);

  // —— 与设备端一致的取数路径 ——
  const base = (cp >> BUCKET_BITS) << BUCKET_BITS;
  const name = `b${base.toString(16)}`;
  const shard = shards.get(name);
  if (shard === undefined) { fail(`「${ch}」找不到分片 ${name}`); continue; }
  const k = shard.chars.indexOf(ch);
  if (k < 0) { fail(`「${ch}」不在分片 ${name} 里`); continue; }
  const data = shard.data[k];

  // —— 数据形状 ——
  if (!data || !Array.isArray(data.strokes) || !Array.isArray(data.medians)) {
    fail(`「${ch}」strokes/medians 缺失`); continue;
  }
  if (data.strokes.length === 0) fail(`「${ch}」笔画数为 0`);
  if (data.strokes.length !== data.medians.length) fail(`「${ch}」笔画/中线数量不一致`);
  if (data.strokes.length !== index.strokeCounts[i]) {
    fail(`「${ch}」笔画数与 index 对不上：${data.strokes.length} vs ${index.strokeCounts[i]}`);
  }
  totalStrokes += data.strokes.length;

  for (let s = 0; s < data.strokes.length; s++) {
    const d = data.strokes[s];
    maxPath = Math.max(maxPath, d.length);
    const cmds = PathParser.parse(d);
    if (cmds.length === 0) { fail(`「${ch}」第 ${s} 笔解析为空`); continue; }
    let mCount = 0, zCount = 0;
    for (const c of cmds) {
      const need = { M: 2, L: 2, Q: 4, C: 6, Z: 0 }[c.op];
      if (need === undefined) { fail(`「${ch}」第 ${s} 笔出现未知指令 ${c.op}`); break; }
      if (c.args.length !== need) { fail(`「${ch}」第 ${s} 笔 ${c.op} 参数个数 ${c.args.length}≠${need}`); break; }
      if (c.args.some((n) => !Number.isFinite(n))) { fail(`「${ch}」第 ${s} 笔 ${c.op} 有非有限数`); break; }
      if (c.op === 'M') mCount++;
      if (c.op === 'Z') zCount++;
    }
    if (mCount !== 1 || zCount !== 1) {
      fail(`「${ch}」第 ${s} 笔 M=${mCount} Z=${zCount}（预期各 1）`);
    }
  }

  for (let s = 0; s < data.medians.length; s++) {
    const m = data.medians[s];
    if (!Array.isArray(m) || m.length < 2) { fail(`「${ch}」第 ${s} 笔中线点不足`); continue; }
    for (const p of m) {
      if (!Array.isArray(p) || p.length !== 2 || !Number.isFinite(p[0]) || !Number.isFinite(p[1])) {
        fail(`「${ch}」第 ${s} 笔中线点格式错误`); break;
      }
    }
  }
}

for (const [, shard] of shards) {
  maxShardChars = Math.max(maxShardChars, shard.chars.length);
  minShardChars = Math.min(minShardChars, shard.chars.length);
}

// ---- 一级字简释/组词与名句 ----
// level1.json 在批量起草期间可能还没收满；
// poem-lines.json 只是详情页的增强卡，缺文件时只报告，不判失败。
// 名句现在可覆盖全量可见字（不只一级），用 all.json 的 chars 校验。
const level1Set = new Set(fs.readFileSync(path.join(ROOT, 'tools/data/tghz-level-1.txt'), 'utf8')
  .split('\n').map((s) => s.trim()).filter(Boolean));
if (level1Set.size !== 3500) fail(`一级字表应为 3500 字，实际 ${level1Set.size}`);

const lexPath = path.join(ROOT, 'entry/src/main/resources/rawfile/lexicon/level1.json');
if (!fs.existsSync(lexPath)) {
  console.log('简释/组词：尚未生成（批量起草中可缺）');
} else {
  const lex = JSON.parse(fs.readFileSync(lexPath, 'utf8'));
  if (lex.count !== lex.chars.length) fail(`level1.count=${lex.count} 与 chars 长度 ${lex.chars.length} 不一致`);
  for (const k of ['pinyin', 'glosses', 'words']) {
    if (lex[k].length !== lex.count) fail(`level1.${k} 长度 ${lex[k].length} ≠ count ${lex.count}`);
  }
  const seen = new Set();
  for (let i = 0; i < lex.count; i++) {
    const ch = lex.chars[i];
    if (seen.has(ch)) fail(`level1.chars 重复：「${ch}」`);
    seen.add(ch);
    if (!level1Set.has(ch)) fail(`level1 收录了非一级字：「${ch}」`);
    if (!lex.glosses[i]) fail(`「${ch}」简释为空`);
    if (!Array.isArray(lex.words[i]) || lex.words[i].length === 0) {
      fail(`「${ch}」没有组词`);
    } else if (lex.words[i].some((w) => typeof w !== 'string' || !w.includes(ch))) {
      fail(`「${ch}」的组词不含本字：${lex.words[i].join('|')}`);
    }
  }
  console.log(`简释/组词：${lex.count}/3500 字${lex.draft ? '（draft，未收满）' : ''}`);
}

const poemPath = path.join(ROOT, 'entry/src/main/resources/rawfile/lexicon/poem-lines.json');
if (!fs.existsSync(poemPath)) {
  console.log('名句：尚未生成（可选）');
} else {
  const poem = JSON.parse(fs.readFileSync(poemPath, 'utf8'));
  const allLexPath = path.join(ROOT, 'entry/src/main/resources/rawfile/lexicon/all.json');
  let poemChars = level1Set;
  if (fs.existsSync(allLexPath)) {
    const allLex = JSON.parse(fs.readFileSync(allLexPath, 'utf8'));
    if (Array.isArray(allLex.chars) && allLex.chars.length) poemChars = new Set(allLex.chars);
  }
  if (poem.count !== poem.chars.length || poem.lines.length !== poem.count) {
    fail(`poem-lines 长度不一致：count=${poem.count} chars=${poem.chars.length} lines=${poem.lines.length}`);
  }
  const seen = new Set();
  let totalLines = 0;
  for (let i = 0; i < poem.count; i++) {
    const ch = poem.chars[i];
    if (seen.has(ch)) fail(`poem-lines.chars 重复：「${ch}」`);
    seen.add(ch);
    if (!poemChars.has(ch)) fail(`名句关联了默认字表外的字：「${ch}」`);
    const entries = poem.lines[i];
    if (!Array.isArray(entries) || entries.length < 1 || entries.length > 2) {
      fail(`「${ch}」应有 1–2 句名句，实际 ${Array.isArray(entries) ? entries.length : '非数组'}`);
      continue;
    }
    for (const item of entries) {
      totalLines++;
      if (!item || typeof item.text !== 'string' || !item.text) { fail(`「${ch}」名句正文为空`); continue; }
      if (!item.text.includes(ch)) fail(`「${ch}」的名句不含本字：${item.text}`);
      if (!item.title || !item.author || !item.dynasty || !item.poemId) {
        fail(`「${ch}」名句出处不全：${item.text}`);
      }
      const han = (item.text.match(/\p{Script=Han}/gu) || []).length;
      if (han < 3 || han > 16) fail(`「${ch}」名句 ${han} 个汉字，超出 3–16：${item.text}`);
    }
  }
  console.log(`名句：${poem.count}/${poemChars.size} 字，${totalLines} 句（覆盖 ${(poem.count / poemChars.size * 100).toFixed(1)}%）`);
}

// ---- 简繁对照 ----
// 数据由 tools/build-variants.mjs 生成；这里按设备端口径再对一遍字表与级别，
// 防止手改 JSON 或管线回退后出现「繁体形不在字库」「规范字未收入表」。
const variantsPath = path.join(DIR, 'variants.json');
if (!fs.existsSync(variantsPath)) {
  fail('variants.json 缺失（字形筛选/简繁搜索/详情互链都依赖它）');
} else {
  const variants = JSON.parse(fs.readFileSync(variantsPath, 'utf8'));
  if (variants.count !== variants.pairs.length) {
    fail(`variants.count=${variants.count} 与 pairs 长度 ${variants.pairs.length} 不一致`);
  }
  const dict2 = JSON.parse(fs.readFileSync(dictPath, 'utf8'));
  const dictChars = new Set(dict2.chars);
  const tghzStr = typeof dict2.tghz === 'string' ? dict2.tghz : '';
  const levelOf = new Map();
  for (let i = 0; i < dict2.count && i < tghzStr.length; i++) {
    const level = tghzStr.charCodeAt(i) - 48;
    if (level >= 1 && level <= 3) levelOf.set(dict2.chars[i], level);
  }
  const seenPairs = new Set();
  const simpSet = new Set();
  const tradSet = new Set();
  for (const pair of variants.pairs) {
    if (!Array.isArray(pair) || pair.length !== 2 ||
        typeof pair[0] !== 'string' || typeof pair[1] !== 'string') {
      fail(`variants.pairs 格式异常：${JSON.stringify(pair)}`);
      continue;
    }
    const simp = pair[0];
    const trad = pair[1];
    if (simp === trad) fail(`简繁相同的对照：「${simp}」`);
    if (!dictChars.has(simp)) fail(`规范字「${simp}」不在 dict.json`);
    if (!dictChars.has(trad)) fail(`繁体形「${trad}」不在 dict.json`);
    if (!levelOf.has(simp)) fail(`规范字「${simp}」未收入《通用规范汉字表》`);
    const key = `${simp}\t${trad}`;
    if (seenPairs.has(key)) fail(`重复的简繁对照：「${simp}→${trad}」`);
    seenPairs.add(key);
    simpSet.add(simp);
    tradSet.add(trad);
  }
  const tradOnlyList = variants.traditionalOnly ?? [];
  const tradOnlySet = new Set();
  for (const pair of tradOnlyList) {
    if (!Array.isArray(pair) || pair.length !== 2) {
      fail(`variants.traditionalOnly 格式异常：${JSON.stringify(pair)}`);
      continue;
    }
    const trad = pair[0];
    const simp = pair[1];
    if (!tradSet.has(trad)) fail(`繁体专用字「${trad}」不在 pairs 里`);
    if (!simpSet.has(simp)) fail(`繁体专用字「${trad}」对应的规范字「${simp}」不在 pairs 里`);
    if (levelOf.has(trad)) fail(`「${trad}」本身收入规范字表，不应标为繁体专用`);
    if (simpSet.has(trad)) fail(`「${trad}」也是规范字，不应标为繁体专用`);
    if (tradOnlySet.has(trad)) fail(`繁体专用字重复：「${trad}」`);
    tradOnlySet.add(trad);
  }

  // 金标：常用对照必须存在；本身是规范字的繁体形不得标成繁体专用
  const GOLD_PAIRS = [
    ['国', '國'], ['学', '學'], ['发', '發'], ['发', '髮'],
    ['后', '後'], ['干', '乾'], ['干', '幹'], ['里', '裏'], ['台', '臺'],
  ];
  for (const [simp, trad] of GOLD_PAIRS) {
    if (!seenPairs.has(`${simp}\t${trad}`)) fail(`金标简繁对照缺失：「${simp}→${trad}」`);
  }
  const GOLD_TRAD_ONLY = ['國', '學', '後', '裏', '臺'];
  for (const ch of GOLD_TRAD_ONLY) {
    if (!tradOnlySet.has(ch)) fail(`金标繁体专用字没标出来：「${ch}」`);
  }
  const GOLD_STANDARD = ['乾', '著', '於', '瞭', '覆'];
  for (const ch of GOLD_STANDARD) {
    if (tradOnlySet.has(ch)) fail(`「${ch}」本身是规范字，不应标成繁体专用`);
  }
  if (seenPairs.has('复\t覆')) fail('「复→覆」是 Unihan 噪声，应在人工剔除表里');

  console.log(`简繁对照：${variants.count} 对 / ${simpSet.size} 规范字 / ` +
    `${tradSet.size} 繁体形 / ${tradOnlySet.size} 繁体专用`);
}

console.log(`解析完成：${index.count} 字 / ${totalStrokes} 笔，最长路径 ${maxPath} 字符，耗时 ${((Date.now() - t0) / 1000).toFixed(1)}s`);
console.log(`分片装载规模：最少 ${minShardChars} 字 / 最多 ${maxShardChars} 字`);
console.log(failures === 0 ? '全部断言通过' : `${failures} 个断言失败`);
process.exit(failures === 0 ? 0 : 1);
