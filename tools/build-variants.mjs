#!/usr/bin/env node
// 简繁对照管线：Unihan 16.0.0 → rawfile/strokes/variants.json
//
// 数据源是 Unihan 的 kTraditionalVariant（kSimplifiedVariant 与它互为镜像，
// 脚本会断言两边一致，防止上游改成单边数据）。只收《通用规范汉字表》一级
// 至三级里、且在本应用基本字表中的规范字，得到「规范字 → 繁体形」对照。
//
// 两条规则：
//   1. 繁体形本身又收进《通用规范汉字表》的（乾、著、於、瞭……），保留对照
//      关系，但不标成「繁体专用字」—— 它们本身是规范字，有自己的用法。
//   2. 明确不是简繁关系的 Unihan 噪声（复→覆、只→戠……）由 MANUAL_DROP
//      剔除，每条都写理由；全部候选与结论会落到审校表，便于人工复核。
//
// 产出：
//   entry/src/main/resources/rawfile/strokes/variants.json
//     pairs：           [规范字, 繁体形][]，按规范字、再按繁体形码点排序；
//     traditionalOnly：[繁体专用字, 对应规范字][]，角标与详情互链用。
//   tools/data/variants-review.tsv
//     全部候选（含被剔除的）+ 规范级别 + 结论，供人工复核。
//
// 用法：
//   node tools/build-variants.mjs           # 生成
//   node tools/build-variants.mjs --check   # 只校验，不写盘
//
// 前置：tools/.cache/unihan-16.0.0/Unihan_Variants.txt（extract-dict.mjs 会缓存
// 整个 Unihan 包）；数据源按 Unicode License 分发，说明见 DICTIONARY-NOTICE。

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const UCD_VERSION = '16.0.0';
const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const CACHE = path.join(ROOT, 'tools/.cache', `unihan-${UCD_VERSION}`);
const VARIANTS_SRC = path.join(CACHE, 'Unihan_Variants.txt');
const DICT = path.join(ROOT, 'entry/src/main/resources/rawfile/strokes/dict.json');
const OUT = path.join(ROOT, 'entry/src/main/resources/rawfile/strokes/variants.json');
const REVIEW = path.join(ROOT, 'tools/data/variants-review.tsv');

/**
 * 人工剔除表：Unihan 里有、但不是简繁关系的噪声。
 * 键是「规范字<TAB>繁体形」。每条都必须能在候选里找到，否则脚本报错 ——
 * 上游数据变化后，失效条目会立刻暴露，而不是悄悄留在表里。
 */
const MANUAL_DROP = new Map([
  ['复\t覆', '覆本身是规范字（翻覆），不是「复」的繁体；复的繁体是復/複'],
  ['只\t戠', '戠是声旁字（zhí），不是「只」的繁体；只的繁体是隻/衹'],
  ['采\t埰', '埰是食邑义的古字，不是「采」的繁体；采的繁体是採'],
  ['么\t幺', '幺本身是规范字（排行最小），不是「么」的繁体'],
  ['么\t麽', '麽是麼的异体，且本身收入规范字表；保留「么→麼」即可'],
  ['苏\t囌', '囌只用于「啰囌」，不是「苏」的繁体；苏的繁体是蘇'],
  ['向\t曏', '曏是「从前」义的古字，不是「向」的繁体；向的繁体是嚮'],
  ['埯\t垵', '垵是地名用字，不是「埯」的繁体'],
  ['咤\t吒', '吒本身是规范字（哪吒），与「叱咤」的咤不是简繁关系'],
  ['坂\t阪', '阪是日本地名/异体用字，与「坂」不是规范的简繁关系'],
]);

const cp = (s) => s.codePointAt(0) ?? 0;

function fail(msg) {
  console.error(`错误：${msg}`);
  process.exit(1);
}

function readDict() {
  if (!fs.existsSync(DICT)) fail(`找不到 ${path.relative(ROOT, DICT)}`);
  const dict = JSON.parse(fs.readFileSync(DICT, 'utf8'));
  if (dict.count !== dict.chars.length) fail('dict.json 的 count 与 chars 长度不一致');
  return dict;
}

/** 解析 Unihan 的双向变体字段，并断言 kTraditionalVariant / kSimplifiedVariant 镜像 */
function readUnihan() {
  if (!fs.existsSync(VARIANTS_SRC)) {
    fail(`找不到 ${path.relative(ROOT, VARIANTS_SRC)}；先跑 node tools/extract-dict.mjs 下载 Unihan`);
  }
  const trad = []; // [规范字, 繁体形]
  const simp = []; // [繁体形, 规范字]（kSimplifiedVariant 的原始方向）
  const lines = fs.readFileSync(VARIANTS_SRC, 'utf8').split('\n');
  for (const line of lines) {
    if (!line || line[0] === '#') continue;
    const m = line.match(/^U\+([0-9A-F]+)\t(kTraditionalVariant|kSimplifiedVariant)\t(.+)$/);
    if (!m) continue;
    const src = String.fromCodePoint(parseInt(m[1], 16));
    const values = m[3].trim().split(/\s+/).filter(Boolean)
      .map((v) => String.fromCodePoint(parseInt(v.replace('U+', ''), 16)));
    const dir = m[2] === 'kTraditionalVariant' ? trad : simp;
    for (const v of values) dir.push([src, v]);
  }
  if (trad.length === 0) fail('Unihan_Variants.txt 里没有 kTraditionalVariant 数据');

  const forward = new Set(trad.map(([s, t]) => `${s}\t${t}`));
  const backward = new Set(simp.map(([t, s]) => `${s}\t${t}`));
  let missingBack = 0;
  let missingForward = 0;
  for (const key of forward) if (!backward.has(key)) missingBack++;
  for (const key of backward) if (!forward.has(key)) missingForward++;
  if (missingBack > 0 || missingForward > 0) {
    fail(`Unihan 两个方向不对称：kTraditionalVariant 独有 ${missingBack} 条、` +
      `kSimplifiedVariant 独有 ${missingForward} 条（上游数据变了，先人工核对）`);
  }
  return trad;
}

/** 与 dictionary 里的 tghz 字段同口径：只收 1–3 级 */
function readTghz(dict) {
  const str = typeof dict.tghz === 'string' ? dict.tghz : '';
  if (str.length !== dict.count) fail(`dict.tghz 长度 ${str.length} ≠ count ${dict.count}`);
  const levels = new Map();
  for (let i = 0; i < dict.count; i++) {
    const level = str.charCodeAt(i) - 48;
    if (level >= 1 && level <= 3) levels.set(dict.chars[i], level);
  }
  return levels;
}

function buildCandidateRows(dict) {
  const inDict = new Set(dict.chars);
  const tghz = readTghz(dict);
  const trad = readUnihan();

  const seen = new Set();
  const candidates = [];
  for (const [simpChar, tradChar] of trad) {
    // 规范字必须是本应用基本字表里的《通用规范汉字表》字；
    // 繁体形也必须在基本字表里，否则详情页打不开它。
    if (!inDict.has(simpChar) || !inDict.has(tradChar)) continue;
    if (simpChar === tradChar) continue;
    if (!tghz.has(simpChar)) continue;
    const key = `${simpChar}\t${tradChar}`;
    if (seen.has(key)) continue;
    seen.add(key);
    candidates.push([simpChar, tradChar]);
  }
  candidates.sort((a, b) => cp(a[0]) - cp(b[0]) || cp(a[1]) - cp(b[1]));

  // 人工剔除表的条目必须仍能命中，防止上游变化后表悄悄失效
  const candidateKeys = new Set(candidates.map(([s, t]) => `${s}\t${t}`));
  for (const key of MANUAL_DROP.keys()) {
    if (!candidateKeys.has(key)) {
      fail(`人工剔除表里的「${key.replace('\t', '→')}」已不在 Unihan 候选里，请复核`);
    }
  }

  const rows = [];
  const kept = [];
  for (const [simpChar, tradChar] of candidates) {
    const key = `${simpChar}\t${tradChar}`;
    const dropReason = MANUAL_DROP.get(key);
    const tradLevel = tghz.get(tradChar) ?? 0;
    rows.push({
      status: dropReason === undefined ? 'keep' : 'drop',
      simpChar,
      tradChar,
      simpLevel: tghz.get(simpChar),
      tradLevel,
      note: dropReason ?? '',
    });
    if (dropReason === undefined) kept.push([simpChar, tradChar]);
  }
  return { rows, kept, tghz };
}

function buildTraditionalOnly(kept, tghz) {
  const simpKeys = new Set(kept.map(([s]) => s));
  const sources = new Map(); // 繁体形 → 规范字列表
  for (const [s, t] of kept) {
    const list = sources.get(t) ?? [];
    list.push(s);
    sources.set(t, list);
  }
  const out = [];
  sources.forEach((simps, tradChar) => {
    // 本身是规范字（乾/著/於）或是别的规范字的简化形（苧）→ 不是繁体专用
    if (simpKeys.has(tradChar)) return;
    if (tghz.has(tradChar)) return;
    // 一个繁体形偶尔对应多个简化形（線←线/缐、鍾←钟/锺）：
    // 取规范级别最低的，同级取码点小的，详情页链接才落到常用字上。
    let best = simps[0];
    let bestRank = 9;
    for (const s of simps) {
      const level = tghz.get(s) ?? 0;
      const rank = level > 0 ? level : 4;
      if (rank < bestRank || (rank === bestRank && cp(s) < cp(best))) {
        best = s;
        bestRank = rank;
      }
    }
    out.push([tradChar, best]);
  });
  out.sort((a, b) => cp(a[0]) - cp(b[0]));
  return out;
}

function renderJson(pairs, traditionalOnly) {
  const lines = [];
  lines.push('{');
  lines.push('  "version": 1,');
  lines.push(`  "count": ${pairs.length},`);
  lines.push('  "pairs": [');
  for (let i = 0; i < pairs.length; i++) {
    const comma = i < pairs.length - 1 ? ',' : '';
    lines.push(`    ${JSON.stringify(pairs[i])}${comma}`);
  }
  lines.push('  ],');
  lines.push('  "traditionalOnly": [');
  for (let i = 0; i < traditionalOnly.length; i++) {
    const comma = i < traditionalOnly.length - 1 ? ',' : '';
    lines.push(`    ${JSON.stringify(traditionalOnly[i])}${comma}`);
  }
  lines.push('  ]');
  lines.push('}');
  return `${lines.join('\n')}\n`;
}

function renderReview(rows) {
  const lines = ['status\tsimplified\ttraditional\tsimp_tghz\ttrad_tghz\ttrad_only\tnote'];
  for (const row of rows) {
    // 与 buildTraditionalOnly 同一判据：繁体形不是规范字，也不是别的规范字的简化形
    const tradIsSimpKey = rows.some((r) => r.status === 'keep' && r.simpChar === row.tradChar);
    const tradOnly = row.status === 'keep' && row.tradLevel === 0 && !tradIsSimpKey;
    const note = row.note.length > 0 ? row.note : (row.tradLevel > 0 ? '繁体形本身是规范字' : '');
    lines.push([
      row.status,
      row.simpChar,
      row.tradChar,
      `${row.simpLevel}`,
      `${row.tradLevel}`,
      tradOnly ? 'yes' : '',
      note.replace(/[\t\n]/g, ' '),
    ].join('\t'));
  }
  return `${lines.join('\n')}\n`;
}

function firstDiffLine(a, b) {
  const al = a.split('\n');
  const bl = b.split('\n');
  const n = Math.max(al.length, bl.length);
  for (let i = 0; i < n; i++) {
    if (al[i] !== bl[i]) return `第 ${i + 1} 行：\n  现有 ${JSON.stringify(al[i] ?? '')}\n  生成 ${JSON.stringify(bl[i] ?? '')}`;
  }
  return '内容相同但字节不同';
}

function main() {
  const check = process.argv.includes('--check');
  const dict = readDict();
  const { rows, kept, tghz } = buildCandidateRows(dict);
  const traditionalOnly = buildTraditionalOnly(kept, tghz);
  const json = renderJson(kept, traditionalOnly);
  const review = renderReview(rows);

  const simpCount = new Set(kept.map(([s]) => s)).size;
  const tradCount = new Set(kept.map(([, t]) => t)).size;
  const dropCount = rows.length - kept.length;
  const kb = (Buffer.byteLength(json) / 1024).toFixed(0);

  if (check) {
    let ok = true;
    if (!fs.existsSync(OUT)) {
      console.error(`错误：缺少 ${path.relative(ROOT, OUT)}，先跑 node tools/build-variants.mjs`);
      ok = false;
    } else if (fs.readFileSync(OUT, 'utf8') !== json) {
      console.error(`错误：variants.json 与数据源不一致\n${firstDiffLine(fs.readFileSync(OUT, 'utf8'), json)}`);
      ok = false;
    }
    if (!fs.existsSync(REVIEW)) {
      console.error(`错误：缺少 ${path.relative(ROOT, REVIEW)}，先跑 node tools/build-variants.mjs`);
      ok = false;
    } else if (fs.readFileSync(REVIEW, 'utf8') !== review) {
      console.error(`错误：审校表与数据源不一致\n${firstDiffLine(fs.readFileSync(REVIEW, 'utf8'), review)}`);
      ok = false;
    }
    if (!ok) process.exit(1);
    console.log(`简繁对照数据一致：${kept.length} 对 / ${simpCount} 规范字 / ` +
      `${tradCount} 繁体形 / ${traditionalOnly.length} 繁体专用`);
    return;
  }

  fs.writeFileSync(OUT, json);
  fs.writeFileSync(REVIEW, review);
  console.log(`简繁对照：${kept.length} 对 / ${simpCount} 规范字 / ${tradCount} 繁体形 / ` +
    `${traditionalOnly.length} 繁体专用，剔除 ${dropCount} 对`);
  console.log(`  ${path.relative(ROOT, OUT)}：${rows.length} 条候选，${kb}KB`);
  console.log(`  ${path.relative(ROOT, REVIEW)}：${rows.length} 行（keep ${kept.length} / drop ${dropCount}）`);
}

main();
