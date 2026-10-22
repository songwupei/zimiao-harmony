#!/usr/bin/env node
// 一级字简释/组词批量工具。
//
// 唯一真源：tools/data/lexicon/level1.tsv
// 批次草稿：tools/.cache/lexicon/batch-NNN.tsv（不进仓库）
//
// 用法：
//   node tools/lexicon-batch.mjs status
//   node tools/lexicon-batch.mjs next --size 100 --batch 1 --ref <参考词典.json>
//   node tools/lexicon-batch.mjs review tools/.cache/lexicon/batch-001.tsv --ref <参考词典.json>
//   node tools/lexicon-batch.mjs merge  tools/.cache/lexicon/batch-001.tsv
//   node tools/lexicon-batch.mjs approve tools/.cache/lexicon/batch-001.tsv
//
// 参考词典只用于核对读音/义项和提取候选词，按 CC BY-ND 处理，不进仓库。
// 组词词频来自 jieba 词典（MIT）：tools/.cache/py/jieba/dict.txt。

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { loadLexicon } from './build-lexicon.mjs';
import {
  loadReference, matchReference, rankCandidates, loadJiebaCandidates,
  maxOverlap, stableHash, oneLine
} from './lib/lexicon-ref.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const LEVEL1 = path.join(ROOT, 'tools/data/tghz-level-1.txt');
const META = path.join(ROOT, 'entry/src/main/resources/rawfile/strokes/meta.json');
const TSV = path.join(ROOT, 'tools/data/lexicon/level1.tsv');
const SAMPLE = path.join(ROOT, 'tools/data/lexicon/sample.tsv');
const CACHE = path.join(ROOT, 'tools/.cache/lexicon');
const JIEBA = path.join(ROOT, 'tools/.cache/py/jieba/dict.txt');
const HEADER = ['char', 'pinyin', 'gloss', 'words', 'reviewed'];
const MANDATORY = new Set(['EMPTY', 'NO_REF', 'PINYIN_CONFLICT', 'PINYIN_TONE',
  'MULTI', 'HAS_CHAR', 'LONG_MATCH', 'FEW_WORDS']);
const SAMPLE_RATE = 20;

function parseArgs(argv) {
  const opts = {
    cmd: argv[0] || 'help',
    size: 100,
    batch: 0,
    ref: process.env.LEXICON_REF || '',
    file: '',
    force: false
  };
  for (let i = 1; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--size') {
      opts.size = Number(argv[++i]);
    } else if (a === '--batch') {
      opts.batch = Number(argv[++i]);
    } else if (a === '--ref') {
      opts.ref = argv[++i] || '';
    } else if (a === '--force') {
      opts.force = true;
    } else if (a === '--help' || a === '-h') {
      opts.cmd = 'help';
    } else if (!a.startsWith('--') && !opts.file) {
      opts.file = a;
    } else {
      throw new Error(`不认识的参数：${a}`);
    }
  }
  if (opts.ref) {
    opts.ref = path.resolve(opts.ref);
  }
  if (!Number.isInteger(opts.size) || opts.size <= 0) {
    throw new Error('--size 必须是正整数');
  }
  return opts;
}

function pad(n) {
  return String(n).padStart(3, '0');
}

function readLevel1() {
  return fs.readFileSync(LEVEL1, 'utf8').split(/\r?\n/)
    .map((s) => s.trim()).filter((s) => s.length > 0);
}

function readMetaPinyin() {
  const meta = JSON.parse(fs.readFileSync(META, 'utf8'));
  const map = new Map();
  for (let i = 0; i < meta.chars.length; i++) {
    map.set(meta.chars[i], meta.pinyin[i] || '');
  }
  return map;
}

function firstPinyin(pinyin) {
  return (pinyin || '').trim().split(/\s+/)[0] || '';
}

function readTsv(file) {
  if (!fs.existsSync(file)) {
    return [];
  }
  const lines = fs.readFileSync(file, 'utf8').split(/\r?\n/);
  let headerSeen = false;
  const rows = [];
  for (const line of lines) {
    if (!line.trim() || line.startsWith('#')) {
      continue;
    }
    const cols = line.split('\t');
    if (!headerSeen) {
      headerSeen = true;
      if (cols.join('\t') !== HEADER.join('\t')) {
        throw new Error(`${path.basename(file)} 表头不对，应为：${HEADER.join('\\t')}`);
      }
      continue;
    }
    if (cols.length < 5) {
      continue;
    }
    const [char, pinyin, gloss, wordsRaw, reviewedRaw] = cols.map((s) => s.trim());
    rows.push({
      char,
      pinyin,
      gloss,
      words: wordsRaw.split('|').map((s) => s.trim()).filter(Boolean),
      reviewed: reviewedRaw === '1'
    });
  }
  return rows;
}

function writeTsv(file, rows) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  const lines = [HEADER.join('\t')];
  for (const r of rows) {
    lines.push([r.char, r.pinyin, r.gloss, r.words.join('|'), r.reviewed ? '1' : '0'].join('\t'));
  }
  fs.writeFileSync(file, `${lines.join('\n')}\n`);
}

function writeRawTsv(file, lines) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, `${lines.map((cols) => cols.join('\t')).join('\n')}\n`);
}

function loadExisting() {
  const map = new Map();
  for (const r of readTsv(TSV)) {
    map.set(r.char, r);
  }
  return map;
}

function batchFiles() {
  if (!fs.existsSync(CACHE)) {
    return [];
  }
  return fs.readdirSync(CACHE)
    .filter((f) => /^batch-\d+\.tsv$/.test(f))
    .sort()
    .map((f) => path.join(CACHE, f));
}

function nextBatchNo() {
  let max = 0;
  for (const f of batchFiles()) {
    const m = /batch-(\d+)\.tsv$/.exec(f);
    if (m) {
      max = Math.max(max, Number(m[1]));
    }
  }
  return max + 1;
}

function batchNoOf(file) {
  const m = /batch-(\d+)\.tsv$/.exec(file);
  return m ? Number(m[1]) : 0;
}

function loadSample() {
  const map = new Map();
  for (const r of readTsv(SAMPLE)) {
    map.set(r.char, r);
  }
  return map;
}

function loadRefMap(opts) {
  if (!opts.ref) {
    return null;
  }
  if (!fs.existsSync(opts.ref)) {
    throw new Error(`找不到参考词典：${opts.ref}\n用 --ref 或环境变量 LEXICON_REF 指定`);
  }
  return loadReference(opts.ref);
}

function refFlags(match, candidates) {
  const flags = [];
  if (match.all.length === 0) {
    flags.push('NO_REF');
  } else if (!match.exact && !match.toneOnly) {
    flags.push('PINYIN_CONFLICT');
  } else if (!match.exact && match.toneOnly) {
    flags.push('PINYIN_TONE');
  }
  if (match.all.length > 1) {
    flags.push('MULTI');
  }
  const enough = candidates.filter((c) => c.refCount > 0 || c.freq >= 50).length >= 3;
  if (!enough) {
    flags.push('FEW_WORDS');
  }
  return flags;
}

function rowFlags(row, match, candidates, overlap, batchNo, forDraft) {
  const flags = refFlags(match, candidates);
  if (!forDraft) {
    if (!row.gloss || row.words.length < 3) {
      flags.push('EMPTY');
    }
    if (row.gloss && row.gloss.includes(row.char)) {
      flags.push('HAS_CHAR');
    }
    if (overlap && [...overlap].length >= 8) {
      flags.push(`LONG_MATCH(${overlap})`);
    }
    if (stableHash(`${row.char}:${batchNo}`) % 100 < SAMPLE_RATE) {
      flags.push('SAMPLE');
    }
  }
  return flags;
}

function showStats(existing) {
  const all = readLevel1();
  const reviewed = [...existing.values()].filter((r) => r.reviewed).length;
  console.log(`一级字 ${all.length}；level1.tsv ${existing.size} 条` +
    `（已审 ${reviewed}，待审 ${existing.size - reviewed}，未起草 ${all.length - existing.size}）`);
}

function cmdStatus(opts) {
  const all = readLevel1();
  const existing = loadExisting();
  showStats(existing);
  const pending = all.filter((c) => !existing.has(c));
  if (pending.length > 0) {
    console.log(`接下来：${pending.slice(0, 20).join('')}${pending.length > 20 ? '…' : ''}`);
  }
  if (opts.ref && fs.existsSync(opts.ref)) {
    const ref = loadReference(opts.ref);
    const covered = all.filter((c) => ref.has(c)).length;
    console.log(`参考词典：覆盖 ${covered}/${all.length}，缺 ${all.length - covered}`);
  } else {
    console.log('参考词典：未指定（--ref 或 LEXICON_REF）');
  }
  console.log(`jieba 词频：${fs.existsSync(JIEBA) ? '可用' : '缺失（组词只能靠参考例句）'}`);
  console.log(`批次文件：${batchFiles().length} 个`);
}

function cmdNext(opts) {
  const all = readLevel1();
  const meta = readMetaPinyin();
  const existing = loadExisting();
  const inBatches = new Set();
  for (const f of batchFiles()) {
    for (const r of readTsv(f)) {
      inBatches.add(r.char);
    }
  }
  const pending = all.filter((c) => !existing.has(c) && !inBatches.has(c));
  if (pending.length === 0) {
    console.log('没有待起草的字：level1.tsv 或批次文件已经覆盖全部一级字。');
    return;
  }
  const chars = pending.slice(0, opts.size);
  const batchNo = opts.batch > 0 ? opts.batch : nextBatchNo();
  const sample = loadSample();
  const ref = loadRefMap(opts);
  const jieba = loadJiebaCandidates(chars, JIEBA);

  const rows = [];
  const refLines = [['char', 'pinyin', 'metaPinyin', 'refPinyin', 'refGloss', 'candidates', 'flags']];
  const flagCount = new Map();
  const urgent = [];

  for (const char of chars) {
    const pinyin = firstPinyin(meta.get(char) || '');
    const s = sample.get(char);
    const row = {
      char,
      pinyin,
      gloss: s && s.pinyin === pinyin ? s.gloss : '',
      words: s && s.pinyin === pinyin ? s.words : [],
      reviewed: false
    };
    rows.push(row);

    const match = ref ? matchReference(ref, char, pinyin) : { all: [], selected: [], exact: false, toneOnly: false };
    const scope = match.selected.length > 0 ? match.selected : match.all;
    const candidates = rankCandidates(char, scope, jieba.get(char) || [], 12);
    const flags = rowFlags(row, match, candidates, '', batchNo, true);
    for (const f of flags) {
      flagCount.set(f, (flagCount.get(f) || 0) + 1);
    }
    if (flags.some((f) => MANDATORY.has(f))) {
      urgent.push(char);
    }
    refLines.push([
      char,
      pinyin,
      meta.get(char) || '',
      match.all.map((e) => e.pinyin).join(','),
      scope.map((e) => `${e.pinyin}：${oneLine(e.gloss)}`).join(' ‖ '),
      candidates.map((c) => `${c.word}(${c.freq}${c.refCount > 0 ? '*' : ''})`).join('|'),
      flags.join(',')
    ]);
  }

  const batchFile = path.join(CACHE, `batch-${pad(batchNo)}.tsv`);
  const refFile = path.join(CACHE, `batch-${pad(batchNo)}.reference.tsv`);
  writeTsv(batchFile, rows);
  writeRawTsv(refFile, refLines);

  console.log(`批次 ${pad(batchNo)}：${rows.length} 字`);
  console.log(`草稿   ${path.relative(ROOT, batchFile)}`);
  console.log(`参考表 ${path.relative(ROOT, refFile)}`);
  console.log(`标记   ${[...flagCount.entries()].map(([k, v]) => `${k}=${v}`).join(' ') || '无'}`);
  if (urgent.length > 0) {
    console.log(`必审   ${urgent.join('')}`);
  }
  console.log('填好 batch 里的 gloss/words 后，跑 review 生成审查表。');
}

function cmdReview(opts) {
  if (!opts.file) {
    throw new Error('review 需要指定 batch 文件');
  }
  const file = path.resolve(opts.file);
  const rows = readTsv(file);
  const batchNo = batchNoOf(file);
  const ref = loadRefMap(opts);
  const jieba = loadJiebaCandidates(rows.map((r) => r.char), JIEBA);

  const details = [];
  const mandatory = [];
  const sampled = [];
  for (const row of rows) {
    const match = ref ? matchReference(ref, row.char, row.pinyin) : { all: [], selected: [], exact: false, toneOnly: false };
    const scope = match.selected.length > 0 ? match.selected : match.all;
    const candidates = rankCandidates(row.char, scope, jieba.get(row.char) || [], 12);
    const overlap = row.gloss ? maxOverlap(row.gloss, match.all) : '';
    const flags = rowFlags(row, match, candidates, overlap, batchNo, false);
    const isMandatory = flags.some((f) => MANDATORY.has(f));
    if (isMandatory) {
      mandatory.push(row.char);
    }
    if (flags.includes('SAMPLE')) {
      sampled.push(row.char);
    }
    details.push({ row, flags });
  }

  const result = loadLexicon(file, {
    allowUnreviewed: true,
    allowPartial: true,
    refMap: ref
  });
  const table = (list) => {
    const lines = ['| # | 字 | 拼音 | 简释 | 组词 | 标记 |',
      '|---|---|---|---|---|---|'];
    list.forEach((d, i) => {
      const r = d.row;
      lines.push(`| ${i + 1} | ${r.char} | ${r.pinyin} | ${r.gloss || '（空）'} | ` +
        `${r.words.length > 0 ? r.words.join(' / ') : '（空）'} | ${d.flags.join(',') || '—'} |`);
    });
    return lines.join('\n');
  };

  const md = [
    `# 批次 ${pad(batchNo)} 审查表`,
    '',
    `- 草稿：\`${path.relative(ROOT, file)}\``,
    `- 共 ${rows.length} 条；必审 ${mandatory.length}；抽检 ${sampled.length}`,
    `- 必审字：${mandatory.join('') || '无'}`,
    `- 抽检字：${sampled.join('') || '无'}`,
    '',
    '## 必审',
    '',
    mandatory.length > 0 ? table(details.filter((d) => d.flags.some((f) => MANDATORY.has(f)))) : '（无）',
    '',
    '## 全表',
    '',
    table(details),
    ''
  ].join('\n');

  fs.mkdirSync(CACHE, { recursive: true });
  const reviewFile = path.join(CACHE, `batch-${pad(batchNo)}.review.md`);
  fs.writeFileSync(reviewFile, md);

  console.log(`审查表 ${path.relative(ROOT, reviewFile)}`);
  console.log(`共 ${rows.length} 条；必审 ${mandatory.length}；抽检 ${sampled.length}`);
  if (mandatory.length > 0) {
    console.log(`必审 ${mandatory.join('')}`);
  }
  if (result.errors.length > 0) {
    console.error(`校验错误 ${result.errors.length} 个：`);
    result.errors.slice(0, 20).forEach((e) => console.error(`  ${e}`));
    if (result.errors.length > 20) {
      console.error(`  ……还有 ${result.errors.length - 20} 个`);
    }
    process.exitCode = 1;
  }
  if (result.warnings.length > 0) {
    console.warn(`警告 ${result.warnings.length} 个（详见审查表/构建输出）`);
  }
}

function mergeRows(file, approve) {
  const result = loadLexicon(file, {
    allowUnreviewed: true,
    allowPartial: true,
    refMap: null
  });
  if (result.errors.length > 0) {
    console.error(`批次校验未通过，先修：`);
    result.errors.slice(0, 30).forEach((e) => console.error(`  ${e}`));
    throw new Error('未合并');
  }
  const order = new Map(readLevel1().map((c, i) => [c, i]));
  const existing = loadExisting();
  for (const e of result.entries) {
    const old = existing.get(e.char);
    existing.set(e.char, {
      char: e.char,
      pinyin: e.pinyin,
      gloss: e.gloss,
      words: e.words,
      reviewed: approve ? true : (old ? old.reviewed : e.reviewed)
    });
  }
  const rows = [...existing.values()].sort((a, b) => order.get(a.char) - order.get(b.char));
  writeTsv(TSV, rows);
  console.log(`已${approve ? '过审并' : ''}并入 ${path.relative(ROOT, TSV)}：${result.entries.length} 条`);
  showStats(existing);
}

function cmdMerge(opts) {
  if (!opts.file) {
    throw new Error('merge 需要指定 batch 文件');
  }
  mergeRows(path.resolve(opts.file), false);
}

function cmdApprove(opts) {
  if (!opts.file) {
    throw new Error('approve 需要指定 batch 文件');
  }
  mergeRows(path.resolve(opts.file), true);
}

function help() {
  console.log(`一级字简释/组词批量工具

  status                         进度总览
  next --size 100 [--batch N]    取下一批，生成草稿 + 参考表
  review <batch.tsv>             生成审查表（必审 + 抽检 + 全表）
  merge  <batch.tsv>             校验后并入 level1.tsv（保留 reviewed）
  approve <batch.tsv>            校验后并入，并把 reviewed 置 1

参考词典：--ref <json> 或环境变量 LEXICON_REF（只读，不进仓库）
词频词典：tools/.cache/py/jieba/dict.txt（MIT）`);
}

function main() {
  const opts = parseArgs(process.argv.slice(2));
  switch (opts.cmd) {
    case 'status':
      cmdStatus(opts);
      break;
    case 'next':
      cmdNext(opts);
      break;
    case 'review':
      cmdReview(opts);
      break;
    case 'merge':
      cmdMerge(opts);
      break;
    case 'approve':
      cmdApprove(opts);
      break;
    case 'help':
    default:
      help();
      break;
  }
}

try {
  main();
} catch (err) {
  console.error(`失败：${err.message}`);
  process.exit(1);
}
