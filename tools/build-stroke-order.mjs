#!/usr/bin/env node
// cnchar-order（MIT）的笔画名称序列 → tools/data/radicals/cnchar-stroke-order.tsv
//
// cnchar-order 的数据是每个字的具体笔画名称字母（横 j、竖 f、撇 s、捺 l、
// 点 k、竖钩 g、竖弯钩 u、横撇 e……），比从 hanzi-writer 中轴几何猜类型
// 准得多。这里把具体的 25 种笔画按 GF 0012 笔画序的五类（横 1、竖 2、撇 3、
// 点/捺 4、折/钩 5）归一化，输出 `char count types`。
//
// 数据来源：npm cnchar-order 3.2.6 的 cnchar.order.min.js（MIT，作者 theajack）。
// 运行前把包解到 tools/.cache/cnchar-order/（见 README）。
//
// 用法：node tools/build-stroke-order.mjs

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const SRC = path.join(ROOT, 'tools/.cache/cnchar-order/cnchar.order.min.js');
const OUT = path.join(ROOT, 'tools/data/radicals/cnchar-stroke-order.tsv');

// 具体笔画 → 五类：横 1、竖 2、撇 3、点/捺 4、折/钩 5。
// 提(i)归横；竖钩(g)归竖（丁 jg 与十 jf 同为 12 画组）；其余带转折的归折。
const LETTER = {
  j: 1, i: 1, d: 1, // 横、提、点2(㇀ 提形)
  f: 2, g: 2,       // 竖、竖钩
  s: 3,             // 撇
  k: 4, l: 4,       // 点、捺
  // 折/钩类
  a: 5, b: 5, c: 5, e: 5, h: 5, m: 5, n: 5, o: 5, p: 5,
  q: 5, r: 5, t: 5, u: 5, v: 5, w: 5, x: 5, y: 5, z: 5,
};

if (!fs.existsSync(SRC)) {
  console.error(`找不到 ${SRC}；先 npm pack cnchar-order 并解压到 tools/.cache/cnchar-order/`);
  process.exit(1);
}
const js = fs.readFileSync(SRC, 'utf8');
const start = js.indexOf("JSON.parse('");
const end = js.indexOf("')", start);
if (start < 0 || end < 0) {
  console.error('找不到 cnchar-order 的内嵌 JSON');
  process.exit(1);
}
const raw = js.slice(start + "JSON.parse('".length, end).replace(/\\'/g, "'");
const data = JSON.parse(raw);
const rows = [];
for (const [ch, letters] of Object.entries(data)) {
  if (ch.codePointAt(0) < 0x4e00 || ch.codePointAt(0) > 0x9fa5) continue;
  const types = [...letters].map((x) => LETTER[x] ?? 5).join('');
  rows.push({ ch, count: types.length, types });
}
rows.sort((a, b) => a.ch.codePointAt(0) - b.ch.codePointAt(0));
fs.writeFileSync(OUT,
  'char\tcount\ttypes\n' + rows.map((r) => `${r.ch}\t${r.count}\t${r.types}`).join('\n') + '\n');
console.log(`[stroke-order] cnchar ${rows.length} 字 → ${OUT}`);
for (const ch of '一丨丿丶乙二丁十七人入八大天木水金') {
  const r = rows.find((x) => x.ch === ch);
  console.log(ch, r ? `${r.count} ${r.types}` : '-');
}
