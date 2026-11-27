#!/usr/bin/env node
// 把内容/字形的高风险落进 risk 表（按版本 v1.4.3，目标 v1.4.4）。
//
// 用法：
//   node tools/seed-risks.mjs --check    只统计
//   node tools/seed-risks.mjs            幂等写入（同 char/field/reason 不重复）
//
// 高风险可在版本发布时逐条签字（status=acknowledged），不会被 reviewed/N/A 自动关闭。

import fs from 'node:fs';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const DB_PATH = path.join(ROOT, 'tools/data/lexicon/lexicon.db');
const VARIANTS = path.join(ROOT, 'entry/src/main/resources/rawfile/strokes/variants-region.json');
const VERSION = 'v1.4.3';
const TARGET = 'v1.4.4';
const CHECK = process.argv.includes('--check');

const db = new DatabaseSync(DB_PATH);
db.exec('PRAGMA journal_mode = DELETE');
const chars = new Set(db.prepare('SELECT char FROM entry').all().map((r) => r.char));
const gl = db.prepare('SELECT char,text,source FROM gloss').all();
const dup = new Map();
for (const r of gl) dup.set(r.text, (dup.get(r.text) || 0) + 1);

const rows = [];
const seen = new Set();
function add(char, field, reason, severity, note = '') {
  if (!chars.has(char)) return;
  const key = `${char}\t${field}\t${reason}`;
  if (seen.has(key)) return;
  seen.add(key);
  rows.push({ char, field, reason, severity, note });
}

for (const r of gl) {
  const t = r.text || '';
  if (r.source === 'none' || t.includes('暂时没有简释')) add(r.char, 'gloss', 'NO_SOURCE', 'high');
  if (t.includes('繁体') || t.includes('异体')) add(r.char, 'gloss', 'TRAD_CLAIM', 'high');
  if (/姓氏用字|地名用字|音译用字/.test(t)) add(r.char, 'gloss', 'GENERIC', 'medium');
  if (dup.get(t) > 1) add(r.char, 'gloss', 'DUP_GLOSS', 'medium');
}

const v = JSON.parse(fs.readFileSync(VARIANTS, 'utf8'));
const MAP = {
  classification_diff: ['REGION_CLASS', 'high'],
  glyph_diff: ['REGION_GLYPH', 'high'],
  tw_only: ['TW_ONLY', 'high'],
  trad_variant_diff: ['TRAD_VARIANT', 'medium'],
  partial: ['REGION_PARTIAL', 'medium'],
  cn_only: ['CN_ONLY', 'medium']
};
for (const e of v.entries) {
  const m = MAP[e.conflict];
  if (!m) continue;
  add(e.standard, 'glyph', m[0], m[1], e.conflict);
}

const byReason = {};
for (const r of rows) byReason[r.reason] = (byReason[r.reason] || 0) + 1;

if (CHECK) {
  console.log(`风险候选 ${rows.length}`);
  console.log(byReason);
  process.exit(0);
}

const ins = db.prepare(
  'INSERT INTO risk(char,field,reason,severity,opened_version,target_version,status,note,signed_off_by,updated_at) ' +
  "VALUES (?,?,?,?,?,?,'open',?,'',?)"
);
const exists = db.prepare(
  'SELECT id FROM risk WHERE char=? AND field=? AND reason=? AND opened_version=?'
);
let added = 0;
db.exec('BEGIN');
try {
  for (const r of rows) {
    if (exists.get(r.char, r.field, r.reason, VERSION)) continue;
    ins.run(r.char, r.field, r.reason, r.severity, VERSION, TARGET, r.note, new Date().toISOString());
    added++;
  }
  db.exec('COMMIT');
} catch (err) {
  db.exec('ROLLBACK');
  console.error(err.message);
  process.exit(1);
}
console.log(`写入 ${added} 条风险（已有跳过）`);
for (const row of db.prepare(
  'SELECT severity,status,COUNT(*) n FROM risk GROUP BY severity,status ORDER BY severity,status'
).all()) console.log(` ${row.severity} ${row.status}: ${row.n}`);

const no = db.prepare("SELECT COUNT(*) n FROM risk WHERE opened_version=? AND status='open'").get(VERSION);
console.log(`v1.4.3 open: ${no.n}`);
db.close();
