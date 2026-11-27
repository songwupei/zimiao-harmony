#!/usr/bin/env node
// 从 SQLite 真源导 App 可读 JSON。
//
// 用法：
//   node tools/export-lexicon.mjs                写 tools/.cache/lexicon/export/
//   node tools/export-lexicon.mjs --write-raw    直接写 rawfile/lexicon/（all.json 在 .gitignore）
//   node tools/export-lexicon.mjs --check        只校验，不写
//
// all.json：9,574 字按 chars 对齐；gloss/words 只输出 reviewed/draft，N/A/待考为空。
// poem-lines.json：quote 表按字分组；poemId 用 db-<quote.id> 保持稳定。
// 注意：draft=true 表示还不是正式全量；发布前先人工审校。

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { DatabaseSync } from 'node:sqlite';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const DB_PATH = path.join(ROOT, 'tools/data/lexicon/lexicon.db');
const RAW = path.join(ROOT, 'entry/src/main/resources/rawfile/lexicon');
const OUT = path.join(ROOT, 'tools/.cache/lexicon/export');
const CHECK = process.argv.includes('--check');
const WRITE_RAW = process.argv.includes('--write-raw');

const db = new DatabaseSync(DB_PATH, { readOnly: true });
const entries = db.prepare('SELECT char,pinyin,tghz FROM entry ORDER BY char').all();
const statusRows = db.prepare('SELECT char,field,status FROM field_status').all();
const status = new Map();
for (const r of statusRows) status.set(r.char + '\t' + r.field, r.status);
const gloss = new Map(db.prepare('SELECT char,text FROM gloss').all().map((r) => [r.char, r.text]));
const wordRows = db.prepare('SELECT char,word FROM word ORDER BY char,rank,id').all();
const quoteRows = db.prepare('SELECT id,char,text,title,author,dynasty,tag FROM quote ORDER BY id').all();
const words = new Map();
for (const r of wordRows) {
  if (!words.has(r.char)) words.set(r.char, []);
  words.get(r.char).push(r.word);
}
const quotes = new Map();
for (const r of quoteRows) {
  if (!quotes.has(r.char)) quotes.set(r.char, []);
  const st = status.get(r.char + '\tquotes') || 'missing';
  if (st !== 'reviewed' && st !== 'draft') continue;
  quotes.get(r.char).push({
    text: r.text, title: r.title, author: r.author, dynasty: r.dynasty,
    poemId: 'db-' + r.id, tag: r.tag || ''
  });
}

const chars = [], pinyin = [], glosses = [], wordsOut = [];
let reviewed = 0;
for (const e of entries) {
  const gs = status.get(e.char + '\tgloss') || 'missing';
  const ws = status.get(e.char + '\twords') || 'missing';
  chars.push(e.char);
  pinyin.push(e.pinyin);
  glosses.push(gs === 'reviewed' || gs === 'draft' ? (gloss.get(e.char) || '') : '');
  wordsOut.push(ws === 'reviewed' || ws === 'draft' ? (words.get(e.char) || []) : []);
  if (gs === 'reviewed') reviewed++;
}

const all = {
  version: 1,
  generated: new Date().toISOString().slice(0, 10),
  count: chars.length,
  draft: reviewed < 9574,
  target: 9574,
  reviewed,
  chars, pinyin, glosses, words: wordsOut
};

const poemChars = [];
const poemLines = [];
for (const ch of chars) {
  const q = quotes.get(ch);
  if (!q || !q.length) continue;
  poemChars.push(ch);
  poemLines.push(q.slice(0, 2));
}
const poems = {
  version: 1,
  generated: new Date().toISOString().slice(0, 10),
  count: poemChars.length,
  chars: poemChars,
  lines: poemLines
};

const summary = {
  generated: new Date().toISOString(),
  entries: chars.length,
  glossReviewed: reviewed,
  glossDraft: entries.filter((e) => (status.get(e.char + '\tgloss') || '') === 'draft').length,
  wordsReviewed: entries.filter((e) => (status.get(e.char + '\twords') || '') === 'reviewed').length,
  wordsDraft: entries.filter((e) => (status.get(e.char + '\twords') || '') === 'draft').length,
  quoteChars: poemChars.length,
  quoteLines: quoteRows.length,
  allDraft: all.draft,
  poemDraft: false
};

console.log(`all.json：${all.count} 字，gloss reviewed ${reviewed}，draft=${all.draft}`);
console.log(`poem-lines.json：${poems.count} 字 / ${poemLines.reduce((n, x) => n + x.length, 0)} 句`);
console.log(`组词 reviewed ${summary.wordsReviewed} 字 / draft ${summary.wordsDraft} 字`);

if (CHECK) {
  process.exit(0);
}

const targets = WRITE_RAW ? [
  { dir: RAW, all: true, poems: true }
] : [{ dir: OUT, all: true, poems: true }];
fs.mkdirSync(OUT, { recursive: true });
for (const t of targets) {
  fs.mkdirSync(t.dir, { recursive: true });
  if (t.all) fs.writeFileSync(path.join(t.dir, 'all.json'), JSON.stringify(all) + '\n');
  if (t.poems) fs.writeFileSync(path.join(t.dir, 'poem-lines.json'), JSON.stringify(poems) + '\n');
}
fs.writeFileSync(path.join(OUT, 'summary.json'), JSON.stringify(summary, null, 2) + '\n');
console.log(`写入 ${path.relative(ROOT, WRITE_RAW ? RAW : OUT)}`);
db.close();
