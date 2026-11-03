#!/usr/bin/env node
// 把 gf0012-vl-proposal.tsv 的 vl-high / vl-medium 提案并入 gf0012.tsv。
//
// 只改提案里的字；其余行原样保留。这样不用等原始 OCR 重抽完成，也不会
// 因为重抽的随机差异改动已有归部。build-gf0012-table.mjs 也已接入同一份
// proposal，未来全量重建会得到同样结果。
//
// 用法：
//   node tools/apply-vl-proposals.mjs [--dry-run]
//
// 输出：
//   tools/data/radicals/gf0012.tsv（备份在 tools/.cache/gf0012/gf0012.tsv.before-vl）

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const FINAL = path.join(ROOT, 'tools/data/radicals/gf0012.tsv');
const PROPOSAL = path.join(ROOT, 'tools/data/radicals/gf0012-vl-proposal.tsv');
const APPROVED = path.join(ROOT, 'tools/data/radicals/gf0012-vl-approved.tsv');
const BACKUP = path.join(ROOT, 'tools/.cache/gf0012/gf0012.tsv.before-vl');
const META = path.join(ROOT, 'entry/src/main/resources/rawfile/strokes/meta.json');
const log = (m) => console.log(`[vl-apply] ${m}`);

const dry = process.argv.includes('--dry-run');
const HEAD = 'char\tmain\tform\tpage\tconfidence\toldRadical\toldMain\tchanged\tproxyMain';

const lines = fs.readFileSync(FINAL, 'utf8').split('\n');
while (lines.length > 0 && lines[lines.length - 1] === '') lines.pop();
if (lines[0] !== HEAD) {
  console.error(`gf0012.tsv 表头不符：${lines[0]}`);
  process.exit(1);
}
const rows = new Map();
for (const line of lines.slice(1)) {
  const p = line.split('\t');
  if (p.length < 9) continue;
  rows.set(p[0], p);
}

const proposals = [];
for (const line of fs.readFileSync(PROPOSAL, 'utf8').split('\n')) {
  if (!line || line.startsWith('char\t')) continue;
  const p = line.split('\t');
  if (p.length < 18) continue;
  if (!['vl-high', 'vl-medium'].includes(p[17])) continue;
  if (!p[0] || !p[1] || !p[2]) continue;
  if (!rows.has(p[0])) {
    log(`跳过不在 gf0012.tsv 的字：${p[0]}`);
    continue;
  }
  proposals.push(p);
}

let changed = 0;
for (const p of proposals) {
  const [ch, main, form, page] = p;
  const confidence = p[17];
  const row = rows.get(ch);
  const oldMain = row[6];
  row[1] = main;
  row[2] = form;
  row[3] = page;
  row[4] = confidence;
  row[7] = main && oldMain && main !== oldMain ? '1' : '0';
  changed++;
}

// 复核图人工同意的条目：格式 char main form page row col oldMain reason note
const approved = [];
if (fs.existsSync(APPROVED)) {
  for (const line of fs.readFileSync(APPROVED, 'utf8').split('\n')) {
    if (!line || line.startsWith('char\t')) continue;
    const p = line.split('\t');
    if (p.length < 4 || !p[0] || !p[1] || !p[2] || !p[3]) continue;
    if (!rows.has(p[0])) {
      log(`跳过批准条目的未知字：${p[0]}`);
      continue;
    }
    approved.push(p);
  }
}
for (const p of approved) {
  const [ch, main, form, page] = p;
  const row = rows.get(ch);
  const oldMain = row[6];
  row[1] = main;
  row[2] = form;
  row[3] = page;
  row[4] = 'vl-high';
  row[7] = main && oldMain && main !== oldMain ? '1' : '0';
  changed++;
}

if (!dry) {
  fs.mkdirSync(path.dirname(BACKUP), { recursive: true });
  fs.copyFileSync(FINAL, BACKUP);
  fs.writeFileSync(FINAL, HEAD + '\n' +
    [...rows.values()].map((r) => r.join('\t')).join('\n') + '\n');
}
const meta = JSON.parse(fs.readFileSync(META, 'utf8'));
const defaultSet = new Set(meta.chars);
const fallback = new Set(['missing', 'conflict', 'proxymismatch', 'strokemismatch']);
let covered = 0;
for (const ch of defaultSet) {
  const r = rows.get(ch);
  if (!r) continue;
  if (!fallback.has(r[4]) && !(r[4] === 'medium' && r[7] === '1')) covered++;
}
const high = proposals.filter((p) => p[17] === 'vl-high').length + approved.length;
const medium = proposals.filter((p) => p[17] === 'vl-medium').length;
log(`${dry ? '[dry-run] ' : ''}并入 ${changed} 条（vl-high ${high} / vl-medium ${medium}；` +
    `复核图批准 ${approved.length} 条）`);
log(`默认 9,574 覆盖 ${covered}（${(covered / defaultSet.size * 100).toFixed(1)}%）；` +
    `备份 ${dry ? '未写' : path.relative(ROOT, BACKUP)}`);
