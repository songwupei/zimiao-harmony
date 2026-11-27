#!/usr/bin/env node
// 从现有 TSV/JSON 建 lexicon.db（四栏工作台的真源）。
//
// 用法：
//   node tools/build-lexicon-db.mjs            首次/覆盖（会先备份旧库）
//   node tools/build-lexicon-db.mjs --check    只校验，不写库
//
// 数据源：
//   tools/data/lexicon/level1.tsv          一级 3,500：意思 + 组词
//   tools/data/lexicon/beyond-level1.tsv   其余 6,074：意思
//   rawfile/lexicon/poem-lines.json        1,283 字 / 2,059 句，tag=必学
//   rawfile/strokes/dict.json              可见字、拼音、字级
//
// 字段状态：missing / draft / reviewed / flagged / na / pending（待考）。
// 字形只建 glyph_status：auto / reviewed / flagged，不进内容完成度。

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { DatabaseSync } from 'node:sqlite';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const DICT = path.join(ROOT, 'entry/src/main/resources/rawfile/strokes/dict.json');
const LEVEL1 = path.join(ROOT, 'tools/data/lexicon/level1.tsv');
const BEYOND = path.join(ROOT, 'tools/data/lexicon/beyond-level1.tsv');
const POEMS = path.join(ROOT, 'entry/src/main/resources/rawfile/lexicon/poem-lines.json');
const DB_PATH = path.join(ROOT, 'tools/data/lexicon/lexicon.db');
const DATA_VERSION = '2026-11-27';
const CHECK_ONLY = process.argv.includes('--check');

function fail(msg) {
  console.error(`错误：${msg}`);
  process.exit(1);
}

function readTsv(file) {
  const lines = fs.readFileSync(file, 'utf8').split(/\r?\n/);
  const rows = [];
  let header = false;
  for (const line of lines) {
    if (!line.trim() || line.startsWith('#')) continue;
    const cols = line.split('\t');
    if (!header && cols[0] === 'char') {
      header = true;
      continue;
    }
    if (header) rows.push(cols);
  }
  if (!header) fail(`${path.basename(file)} 没有表头`);
  return rows;
}

const dict = JSON.parse(fs.readFileSync(DICT, 'utf8'));
const visible = [];
const meta = new Map();
for (let i = 0; i < dict.chars.length; i++) {
  if (dict.hasStrokes[i] !== 1) continue;
  const ch = dict.chars[i];
  visible.push(ch);
  meta.set(ch, {
    pinyin: String(dict.pinyin[i] || '').split(/\s+/)[0],
    tghz: String(dict.tghz[i] || '0')
  });
}

const level1 = readTsv(LEVEL1).map((c) => ({
  char: c[0], pinyin: c[1], gloss: c[2],
  words: (c[3] || '').split('|').map((x) => x.trim()).filter(Boolean),
  reviewed: c[4] === '1'
}));
const beyond = readTsv(BEYOND).map((c) => ({
  char: c[0], pinyin: c[1], gloss: c[2],
  reviewed: c[3] === '1', source: c[4] || ''
}));

const poems = JSON.parse(fs.readFileSync(POEMS, 'utf8'));
const quotes = [];
for (let i = 0; i < poems.chars.length; i++) {
  const ch = poems.chars[i];
  for (const line of poems.lines[i] || []) {
    quotes.push({
      char: ch, text: line.text, title: line.title || '',
      author: line.author || '', dynasty: line.dynasty || '',
      tag: '必学', source: 'textbook'
    });
  }
}

const errors = [];
if (level1.length !== 3500) errors.push(`level1 ${level1.length} 条，应为 3500`);
if (beyond.length !== 6074) errors.push(`beyond ${beyond.length} 条，应为 6074`);
const seen = new Set();
for (const r of level1.concat(beyond)) {
  if (seen.has(r.char)) errors.push(`重复字：${r.char}`);
  seen.add(r.char);
  if (!meta.has(r.char)) errors.push(`${r.char} 不在可见字表`);
}
const missing = visible.filter((c) => !seen.has(c));
if (missing.length) errors.push(`可见字缺条目：${missing.slice(0, 20).join('')}`);
if (errors.length) {
  errors.slice(0, 20).forEach((e) => console.error(`错误：${e}`));
  fail(`校验失败，共 ${errors.length} 条`);
}

const glossReviewed = level1.filter((r) => r.reviewed).length +
  beyond.filter((r) => r.reviewed).length;
const wordReviewed = level1.filter((r) => r.words.length > 0).length;
const quoteChars = new Set(quotes.map((q) => q.char));
console.log(`可见字 ${visible.length}`);
console.log(`意思 reviewed ${glossReviewed}；组词 reviewed ${wordReviewed} 字；` +
  `名句 ${quoteChars.size} 字 / ${quotes.length} 句（tag=必学）`);

if (CHECK_ONLY) {
  console.log('校验通过（未写库）');
  process.exit(0);
}

const schema = `
PRAGMA journal_mode = DELETE;
PRAGMA foreign_keys = ON;
CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
CREATE TABLE entry (
  char TEXT PRIMARY KEY,
  pinyin TEXT NOT NULL DEFAULT '',
  tghz TEXT NOT NULL DEFAULT '0',
  data_version TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE TABLE field_status (
  char TEXT NOT NULL REFERENCES entry(char) ON DELETE CASCADE,
  field TEXT NOT NULL,
  status TEXT NOT NULL CHECK (status IN ('missing','draft','reviewed','flagged','na','pending')),
  na_reason TEXT NOT NULL DEFAULT '',
  pending_reason TEXT NOT NULL DEFAULT '',
  note TEXT NOT NULL DEFAULT '',
  reviewer TEXT NOT NULL DEFAULT '',
  updated_at TEXT NOT NULL,
  PRIMARY KEY (char, field)
);
CREATE TABLE gloss (
  char TEXT PRIMARY KEY REFERENCES entry(char) ON DELETE CASCADE,
  text TEXT NOT NULL DEFAULT '',
  source TEXT NOT NULL DEFAULT '',
  risk TEXT NOT NULL DEFAULT '',
  note TEXT NOT NULL DEFAULT ''
);
CREATE TABLE word (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  char TEXT NOT NULL REFERENCES entry(char) ON DELETE CASCADE,
  word TEXT NOT NULL,
  rank INTEGER NOT NULL DEFAULT 0,
  source TEXT NOT NULL DEFAULT '',
  risk TEXT NOT NULL DEFAULT '',
  note TEXT NOT NULL DEFAULT '',
  UNIQUE (char, word)
);
CREATE TABLE quote (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  char TEXT NOT NULL REFERENCES entry(char) ON DELETE CASCADE,
  text TEXT NOT NULL,
  title TEXT NOT NULL DEFAULT '',
  author TEXT NOT NULL DEFAULT '',
  dynasty TEXT NOT NULL DEFAULT '',
  tag TEXT NOT NULL DEFAULT '',
  source TEXT NOT NULL DEFAULT '',
  risk TEXT NOT NULL DEFAULT '',
  note TEXT NOT NULL DEFAULT '',
  UNIQUE (char, text, title)
);
CREATE TABLE glyph_status (
  char TEXT PRIMARY KEY REFERENCES entry(char) ON DELETE CASCADE,
  status TEXT NOT NULL CHECK (status IN ('auto','reviewed','flagged')),
  note TEXT NOT NULL DEFAULT '',
  reviewer TEXT NOT NULL DEFAULT '',
  updated_at TEXT NOT NULL
);
CREATE TABLE risk (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  char TEXT NOT NULL,
  field TEXT NOT NULL,
  reason TEXT NOT NULL,
  severity TEXT NOT NULL DEFAULT 'medium',
  opened_version TEXT NOT NULL DEFAULT '',
  target_version TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'open',
  note TEXT NOT NULL DEFAULT '',
  signed_off_by TEXT NOT NULL DEFAULT '',
  updated_at TEXT NOT NULL
);
CREATE TABLE audit (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  char TEXT NOT NULL,
  field TEXT NOT NULL,
  action TEXT NOT NULL,
  old_value TEXT NOT NULL DEFAULT '',
  new_value TEXT NOT NULL DEFAULT '',
  at TEXT NOT NULL
);
CREATE TABLE release_signoff (
  version TEXT PRIMARY KEY,
  signed_off_by TEXT NOT NULL,
  signed_at TEXT NOT NULL,
  note TEXT NOT NULL,
  high_content INTEGER NOT NULL DEFAULT 0,
  high_glyph INTEGER NOT NULL DEFAULT 0,
  medium_open INTEGER NOT NULL DEFAULT 0,
  drafts INTEGER NOT NULL DEFAULT 0,
  hap_sha256 TEXT NOT NULL DEFAULT '',
  app_sha256 TEXT NOT NULL DEFAULT '',
  apk_sha256 TEXT NOT NULL DEFAULT '',
  build_commit TEXT NOT NULL DEFAULT ''
);
CREATE INDEX idx_field_status ON field_status(field, status);
CREATE INDEX idx_word_char ON word(char);
CREATE INDEX idx_quote_char ON quote(char);
`;

if (fs.existsSync(DB_PATH)) {
  const stamp = new Date().toISOString().replace(/[-:]/g, '').replace(/\..+/, '');
  const backup = `${DB_PATH}.bak-${stamp}`;
  fs.copyFileSync(DB_PATH, backup);
  console.log(`备份：${path.relative(ROOT, backup)}`);
  fs.rmSync(DB_PATH);
  fs.rmSync(`${DB_PATH}-wal`, { force: true });
  fs.rmSync(`${DB_PATH}-shm`, { force: true });
}

const db = new DatabaseSync(DB_PATH);
db.exec(schema);
const now = new Date().toISOString();
const insMeta = db.prepare('INSERT INTO meta(key,value) VALUES (?,?)');
const insEntry = db.prepare(
  'INSERT INTO entry(char,pinyin,tghz,data_version,updated_at) VALUES (?,?,?,?,?)'
);
const insField = db.prepare(
  'INSERT INTO field_status(char,field,status,na_reason,pending_reason,note,reviewer,updated_at) ' +
  'VALUES (?,?,?,\'\',\'\',\'\',\'\',?)'
);
const insGloss = db.prepare(
  'INSERT INTO gloss(char,text,source,risk,note) VALUES (?,?,?,?,\'\')'
);
const insWord = db.prepare(
  'INSERT INTO word(char,word,rank,source,risk,note) VALUES (?,?,?,?,?,\'\')'
);
const insQuote = db.prepare(
  'INSERT INTO quote(char,text,title,author,dynasty,tag,source,risk,note) ' +
  'VALUES (?,?,?,?,?,?,?,\'\',\'\')'
);
const insGlyph = db.prepare(
  'INSERT INTO glyph_status(char,status,note,reviewer,updated_at) VALUES (?,?,?,?,?)'
);

const glossMap = new Map();
for (const r of level1) glossMap.set(r.char, r);
for (const r of beyond) glossMap.set(r.char, r);

db.exec('BEGIN');
try {
  insMeta.run('schema_version', '1');
  insMeta.run('data_version', DATA_VERSION);
  insMeta.run('built_at', now);
  insMeta.run('source', 'level1.tsv + beyond-level1.tsv + poem-lines.json + dict.json');

  for (const ch of visible) {
    const m = meta.get(ch);
    insEntry.run(ch, m.pinyin, m.tghz, DATA_VERSION, now);

    const g = glossMap.get(ch);
    const glossText = g ? g.gloss : '';
    const glossStatus = g && g.reviewed ? 'reviewed' : (glossText ? 'draft' : 'missing');
    insGloss.run(ch, glossText, g ? (g.source || 'legacy') : '', '');
    insField.run(ch, 'gloss', glossStatus, now);

    const words = (g && g.words) ? g.words : [];
    const wordStatus = words.length > 0 ? (g.reviewed ? 'reviewed' : 'draft') : 'missing';
    words.forEach((w, i) => insWord.run(ch, w, i, 'legacy-level1', ''));
    insField.run(ch, 'words', wordStatus, now);

    const qs = quotes.filter((q) => q.char === ch);
    for (const q of qs) {
      insQuote.run(ch, q.text, q.title, q.author, q.dynasty, q.tag, q.source);
    }
    insField.run(ch, 'quotes', qs.length > 0 ? 'reviewed' : 'missing', now);

    insGlyph.run(ch, 'auto', '', '', now);
  }

  // field_status 只放意思/组词/名句三个内容字段；
  // 字形单独在 glyph_status，auto/reviewed/flagged，不计内容完成度。
  db.exec('COMMIT');
} catch (err) {
  db.exec('ROLLBACK');
  db.close();
  fail(err.message);
}

const count = (sql) => db.prepare(sql).get().n;
console.log('库：' + path.relative(ROOT, DB_PATH));
console.log(`entry ${count('SELECT COUNT(*) n FROM entry')}`);
console.log(`gloss ${count('SELECT COUNT(*) n FROM gloss')}`);
console.log(`word ${count('SELECT COUNT(*) n FROM word')}`);
console.log(`quote ${count('SELECT COUNT(*) n FROM quote')}`);
for (const row of db.prepare(
  "SELECT field, status, COUNT(*) n FROM field_status GROUP BY field,status ORDER BY field,status"
).all()) {
  console.log(`  ${row.field} ${row.status}: ${row.n}`);
}
db.close();
