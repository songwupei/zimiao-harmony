#!/usr/bin/env node
// 全字字义构建：一级 3,500（level1.tsv）+ 工作单已审条目 → rawfile/lexicon/all.json
//
// 用法：
//   node tools/build-lexicon-all.mjs                 只收 reviewed=1，正式构建
//   node tools/build-lexicon-all.mjs --allow-unreviewed  预览：草稿也收（draft=true）
//   node tools/build-lexicon-all.mjs --check         只校验，不写文件
//
// 输出结构沿用 level1.json（数组与 chars 对齐），words 对新字为空数组。
// draft=true 表示还没覆盖满 9,574，不能当正式全量数据发布。

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { loadLexicon } from './build-lexicon.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const LEVEL1_TSV = path.join(ROOT, 'tools/data/lexicon/level1.tsv');
const EXTRA_TSV = path.join(ROOT, 'tools/data/lexicon/beyond-level1.tsv');
const DICT = path.join(ROOT, 'entry/src/main/resources/rawfile/strokes/dict.json');
const OUT = path.join(ROOT, 'entry/src/main/resources/rawfile/lexicon/all.json');
const TARGET = 9574;
const MIN_GLOSS = 10;
const MAX_GLOSS = 30;

const checkOnly = process.argv.includes('--check');
const allowUnreviewed = process.argv.includes('--allow-unreviewed');

function fail(msg) {
  console.error(`错误：${msg}`);
  process.exit(1);
}

const dict = JSON.parse(fs.readFileSync(DICT, 'utf8'));
const metaPinyin = new Map();
const visible = new Set();
for (let i = 0; i < dict.chars.length; i++) {
  metaPinyin.set(dict.chars[i], String(dict.pinyin[i]).split(/\s+/)[0]);
  if (dict.hasStrokes[i] === 1) {
    visible.add(dict.chars[i]);
  }
}

const base = loadLexicon(LEVEL1_TSV, {});
if (base.errors.length > 0) {
  base.errors.slice(0, 20).forEach((e) => console.error(`一级字错误：${e}`));
  fail(`一级字表有 ${base.errors.length} 个错误`);
}
const entries = base.entries.slice();
const seen = new Set(entries.map((e) => e.char));

const lines = fs.readFileSync(EXTRA_TSV, 'utf8').split(/\r?\n/);
const errors = [];
let total = 0;
let reviewed = 0;
let included = 0;
let draft = 0;
let headerSeen = false;

for (const line of lines) {
  if (!line.trim() || line.startsWith('#')) {
    continue;
  }
  const cols = line.split('\t').map((s) => s.trim());
  if (!headerSeen) {
    headerSeen = true;
    if (cols.join('\t') !== 'char\tpinyin\tgloss\treviewed\tsource') {
      errors.push('beyond-level1.tsv 表头不对');
    }
    continue;
  }
  total++;
  if (cols.length !== 5) {
    errors.push(`列数 ${cols.length}：${line.slice(0, 40)}`);
    continue;
  }
  const [char, pinyin, gloss, reviewedRaw, source] = cols;
  if ([...char].length !== 1) {
    errors.push(`char 不是单字：${char}`);
    continue;
  }
  if (seen.has(char)) {
    errors.push(`重复的字：${char}`);
    continue;
  }
  if (!visible.has(char)) {
    errors.push(`${char} 不在默认可见字表`);
    continue;
  }
  if (metaPinyin.get(char) !== pinyin) {
    errors.push(`${char} 读音 ${pinyin} 与字库 ${metaPinyin.get(char)} 不一致`);
  }
  if (reviewedRaw !== '0' && reviewedRaw !== '1') {
    errors.push(`${char} reviewed 只能是 0/1`);
    continue;
  }
  if (source !== 'unihan' && source !== 'none' && source !== 'ref') {
    errors.push(`${char} source 只能是 unihan/none/ref`);
  }
  if (reviewedRaw === '1') {
    reviewed++;
  } else {
    draft++;
    if (!allowUnreviewed) {
      continue;
    }
  }
  if (gloss.length === 0) {
    // 空行只是工作单占位；已审却为空才是错误
    if (reviewedRaw === '1') {
      errors.push(`${char} 已审但简释为空`);
    }
    continue;
  }
  const len = [...gloss].length;
  if (len < MIN_GLOSS || len > MAX_GLOSS) {
    errors.push(`${char} 简释 ${len} 字，应在 ${MIN_GLOSS}–${MAX_GLOSS}`);
  }
  if (gloss.includes(char)) {
    errors.push(`${char} 简释里用了本字`);
  }
  entries.push({
    char, pinyin, gloss, words: [], reviewed: reviewedRaw === '1', source
  });
  seen.add(char);
  included++;
}

if (!headerSeen) {
  errors.push('beyond-level1.tsv 没有表头');
}
if (errors.length > 0) {
  errors.slice(0, 30).forEach((e) => console.error(`错误：${e}`));
  fail(`共 ${errors.length} 个错误`);
}

const reviewedTotal = entries.filter((e) => e.reviewed).length;
const isDraft = reviewedTotal < TARGET;
const payload = {
  version: 1,
  generated: new Date().toISOString().slice(0, 10),
  count: entries.length,
  draft: isDraft,
  target: TARGET,
  reviewed: reviewedTotal,
  chars: entries.map((e) => e.char),
  pinyin: entries.map((e) => e.pinyin),
  glosses: entries.map((e) => e.gloss),
  words: entries.map((e) => e.words)
};

console.log(`一级 ${base.entries.length} + 工作单收录 ${included}（已审 ${reviewed}，草稿 ${draft}）`);
console.log(`all.json ${entries.length} 条；已审合计 ${reviewedTotal}/${TARGET}；draft=${isDraft}`);

if (checkOnly) {
  console.log('校验通过（未写文件）');
} else {
  fs.writeFileSync(OUT, JSON.stringify(payload) + '\n');
  console.log(`写入 ${path.relative(ROOT, OUT)}`);
}
