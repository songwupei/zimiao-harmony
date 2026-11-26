#!/usr/bin/env node
// 全字字义工作单：可见字去掉一级字，生成 tools/data/lexicon/beyond-level1.tsv。
// Unihan kDefinition 只作英文语义参考，写到 tools/.cache/lexicon/（不进仓库、不进包）。
//
// 用法：
//   node tools/lexicon-plan.mjs            生成/合并工作单（保留已填的 gloss/reviewed）
//   node tools/lexicon-plan.mjs --check    只校验，不写文件
//
// 目标：默认档 9,574 = 一级 3,500（level1.tsv）+ 本工作单 6,074。
// Unihan 覆盖率见输出；没有 kDefinition 的字标 source=none，最终显示「暂无简释」。

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const DICT = path.join(ROOT, 'entry/src/main/resources/rawfile/strokes/dict.json');
const LEVEL1 = path.join(ROOT, 'entry/src/main/resources/rawfile/lexicon/level1.json');
const UNIHAN = path.join(ROOT, 'tools/.cache/unihan-16.0.0/Unihan_Readings.txt');
const OUT = path.join(ROOT, 'tools/data/lexicon/beyond-level1.tsv');
const REF = path.join(ROOT, 'tools/.cache/lexicon/beyond-level1-reference.tsv');
const HEADER = ['char', 'pinyin', 'gloss', 'reviewed', 'source'];
const MIN_GLOSS = 10;
const MAX_GLOSS = 30;
const TARGET = 9574;

function fail(msg) {
  console.error(`错误：${msg}`);
  process.exit(1);
}

function clean(s) {
  return String(s ?? '').replace(/[\t\r\n]+/g, ' ').trim();
}

function readUnihan() {
  if (!fs.existsSync(UNIHAN)) {
    fail(`找不到 ${path.relative(ROOT, UNIHAN)}；先跑 node tools/extract-dict.mjs 下载 Unihan`);
  }
  const map = new Map();
  for (const line of fs.readFileSync(UNIHAN, 'utf8').split(/\r?\n/)) {
    if (!line || line.startsWith('#')) {
      continue;
    }
    const cols = line.split('\t');
    if (cols.length >= 3 && cols[1] === 'kDefinition') {
      map.set(String.fromCodePoint(parseInt(cols[0].slice(2), 16)), clean(cols[2]));
    }
  }
  return map;
}

function readExisting() {
  const map = new Map();
  if (!fs.existsSync(OUT)) {
    return map;
  }
  const lines = fs.readFileSync(OUT, 'utf8').split(/\r?\n/);
  for (const line of lines) {
    if (!line.trim() || line.startsWith('#')) {
      continue;
    }
    const cols = line.split('\t');
    if (cols.join('\t') === HEADER.join('\t')) {
      continue;
    }
    if (cols.length < HEADER.length) {
      fail(`工作单列数不足：${clean(line)}`);
    }
    const [char, pinyin, gloss, reviewed, source] = cols.map((s) => s.trim());
    if (map.has(char)) {
      fail(`工作单重复的字：${char}`);
    }
    map.set(char, { pinyin, gloss, reviewed, source });
  }
  return map;
}

const dict = JSON.parse(fs.readFileSync(DICT, 'utf8'));
const level1 = JSON.parse(fs.readFileSync(LEVEL1, 'utf8'));
const level1Set = new Set(level1.chars);
const unihan = readUnihan();
const existing = readExisting();
const checkOnly = process.argv.includes('--check');

const rows = [];
const errors = [];
const seen = new Set();
let withDef = 0;
let withoutDef = 0;

for (let i = 0; i < dict.chars.length; i++) {
  if (dict.hasStrokes[i] !== 1 || level1Set.has(dict.chars[i])) {
    continue;
  }
  const char = dict.chars[i];
  if (seen.has(char)) {
    errors.push(`dict 重复的字：${char}`);
    continue;
  }
  seen.add(char);
  const pinyin = clean(String(dict.pinyin[i]).split(/\s+/)[0]);
  const old = existing.get(char);
  const gloss = old ? clean(old.gloss) : '';
  const reviewed = old ? old.reviewed : '0';
  const source = old ? old.source : (unihan.has(char) ? 'unihan' : 'none');
  if (!unihan.has(char)) {
    withoutDef++;
  } else {
    withDef++;
  }
  if (reviewed !== '0' && reviewed !== '1') {
    errors.push(`${char}: reviewed 只能是 0 或 1`);
  }
  if (gloss) {
    const len = [...gloss].length;
    if (len < MIN_GLOSS || len > MAX_GLOSS) {
      errors.push(`${char}: 简释 ${len} 字，应在 ${MIN_GLOSS}–${MAX_GLOSS} 之间`);
    }
    if (gloss.includes(char)) {
      errors.push(`${char}: 简释里用了本字`);
    }
  }
  rows.push({ char, pinyin, gloss, reviewed, source });
}

const total = level1Set.size + rows.length;
if (total !== TARGET) {
  errors.push(`可见字总数 ${total}，应为 ${TARGET}（一级 ${level1Set.size} + 工作单 ${rows.length}）`);
}
if (errors.length > 0) {
  console.error(errors.slice(0, 30).join('\n'));
  fail(`校验失败，共 ${errors.length} 条`);
}

if (!checkOnly) {
  fs.mkdirSync(path.dirname(OUT), { recursive: true });
  fs.mkdirSync(path.dirname(REF), { recursive: true });
  const outLines = ['# 字苗 · 一级字以外的字义工作单（默认档 9,574）',
    '# 列：char<TAB>pinyin<TAB>gloss<TAB>reviewed<TAB>source',
    '# 说明：gloss 为空待起草；reviewed=1 才进发布包；source=unihan/none',
    HEADER.join('\t')];
  for (const r of rows) {
    outLines.push([r.char, r.pinyin, r.gloss, r.reviewed, r.source].join('\t'));
  }
  fs.writeFileSync(OUT, outLines.join('\n') + '\n');
  const refLines = ['# Unihan kDefinition 英文参考（Unicode License；只作起草参考，不进包）',
    'char\tpinyin\tdefinition'];
  for (const r of rows) {
    refLines.push([r.char, r.pinyin, clean(unihan.get(r.char) || '')].join('\t'));
  }
  fs.writeFileSync(REF, refLines.join('\n') + '\n');
}

const filled = rows.filter((r) => r.gloss.length > 0).length;
console.log(`可见字 ${total} = 一级 ${level1Set.size} + 工作单 ${rows.length}`);
console.log(`Unihan 参考：有 ${withDef}、无 ${withoutDef}`);
console.log(`已填简释 ${filled}（reviewed=1 ${rows.filter((r) => r.reviewed === '1').length}）`);
console.log(checkOnly ? '校验通过（未写文件）' : `已写 ${path.relative(ROOT, OUT)} 和 ${path.relative(ROOT, REF)}`);
