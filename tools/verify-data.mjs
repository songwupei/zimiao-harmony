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

  const radicalKinds = new Set(dict.radicals).size;
  console.log(`dict.json：${dict.count} 字，分笔 ${dictStrokeSet.size}，仅元数据 ${dict.count - dictStrokeSet.size}，` +
    `部首 ${radicalKinds} 种，无拼音 ${pinyinMissing} 字，缺部首 ${radicalMissing} 字`);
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

console.log(`解析完成：${index.count} 字 / ${totalStrokes} 笔，最长路径 ${maxPath} 字符，耗时 ${((Date.now() - t0) / 1000).toFixed(1)}s`);
console.log(`分片装载规模：最少 ${minShardChars} 字 / 最多 ${maxShardChars} 字`);
console.log(failures === 0 ? '全部断言通过' : `${failures} 个断言失败`);
process.exit(failures === 0 ? 0 : 1);
