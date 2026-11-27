#!/usr/bin/env node
// 字苗 · 四栏字条工作台（SQLite 真源）
//
// 用法：node tools/lexicon-workbench.mjs
// 打开：http://127.0.0.1:8787
//
// 数据：tools/data/lexicon/lexicon.db
// 内容字段：意思 / 组词 / 名句；字形是独立质量状态（auto/reviewed/flagged）。
// N/A 与「待考」都不算完成；高风险按版本另表。

import fs from 'node:fs';
import path from 'node:path';
import http from 'node:http';
import { fileURLToPath } from 'node:url';
import { DatabaseSync } from 'node:sqlite';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const DB_PATH = process.env.LEXICON_DB
  ? path.resolve(process.env.LEXICON_DB)
  : path.join(ROOT, 'tools/data/lexicon/lexicon.db');
const HTML = path.join(ROOT, 'tools/lexicon-workbench.html');
const VARIANTS = path.join(ROOT, 'entry/src/main/resources/rawfile/strokes/variants-region.json');
const TRADITIONAL = path.join(ROOT, 'entry/src/main/resources/rawfile/strokes/traditional-library.json');
const REF = path.join(ROOT, 'tools/.cache/lexicon/beyond-level1-reference.tsv');
const DICTS_DB = process.env.LEXICON_DICTS_DB
  || '/home/songwp/NutstoreFiles/Knowledge/HANZI/10-dicts/02-db/dicts.db';
const POEMS_DB = process.env.LEXICON_POEMS_DB
  || path.join(ROOT, 'tools/data/lexicon/poem-candidates.db');
const PORT = Number(process.env.PORT || 8787);
const VERSION = 'v1.4.3';
const MIN_GLOSS = 10;
const MAX_GLOSS = 30;
const NA_REASONS = new Set(['虚词', '联绵词', '专名', '生僻无常用词', '部件字', '待考', '其他']);
const STATUSES = new Set(['missing', 'draft', 'reviewed', 'flagged', 'na', 'pending']);

if (!fs.existsSync(DB_PATH)) {
  console.error(`找不到 ${DB_PATH}；先跑 node tools/build-lexicon-db.mjs`);
  process.exit(1);
}
if (!fs.existsSync(HTML)) {
  console.error(`找不到页面 ${HTML}`);
  process.exit(1);
}

const db = new DatabaseSync(DB_PATH);
db.exec('PRAGMA foreign_keys = ON');
db.exec('PRAGMA journal_mode = DELETE');

const nowIso = () => new Date().toISOString();
const json = (res, code, data) => {
  const body = JSON.stringify(data);
  res.writeHead(code, {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
    'Content-Length': Buffer.byteLength(body)
  });
  res.end(body);
};

const variantData = JSON.parse(fs.readFileSync(VARIANTS, 'utf8'));
const tradData = JSON.parse(fs.readFileSync(TRADITIONAL, 'utf8'));
const variantByStandard = new Map();
const variantByRelated = new Map();
for (const e of variantData.entries) {
  variantByStandard.set(e.standard, e);
  for (const key of ['cnTrad', 'cnVariants', 'cnAliases', 'twStandard']) {
    for (const x of e[key] || []) {
      if (!variantByRelated.has(x.char)) variantByRelated.set(x.char, []);
      variantByRelated.get(x.char).push(e);
    }
  }
}
const tradByChar = new Map();
for (const row of tradData.chars) {
  tradByChar.set(row[0], {
    cnRoles: row[1], twRoles: row[2], twVariant: row[3] === 1,
    simplifiedCn: row[5], simplifiedTw: row[6],
    hasGloss: row[7] === 1
  });
}

function readJieba() {
  if (jiebaFreq) return jiebaFreq;
  jiebaFreq = new Map();
  const file = path.join(ROOT, 'tools/.cache/py/jieba/dict.txt');
  if (!fs.existsSync(file)) return jiebaFreq;
  try {
    for (const line of fs.readFileSync(file, 'utf8').split(/\r?\n/)) {
      const c = line.split(' ');
      if (c.length >= 2) {
        const n = Number(c[1]);
        if (Number.isFinite(n)) jiebaFreq.set(c[0], n);
      }
    }
  } catch {}
  return jiebaFreq;
}

function isProperNounWord(word, definition) {
  const w = String(word || '');
  const d = String(definition || '');
  if (/(县|市|区|镇|省|州|国|河|山|湖|港|岛|街|路|村)$/.test(w)) return true;
  if (/\b(name|surname)\b/i.test(d)) return true;
  if (/人名|地名|姓氏|县名|市名|国名|译名/.test(d)) return true;
  if (/\b(composer|emperor|king|queen|dynasty|county|city|province|river|mountain)\b/i.test(d)) return true;
  return false;
}

function wordTarget(tghz, candidates) {
  if (tghz === '1' || tghz === '2') {
    return { min: 3, max: 4, label: '3–4 个', reason: '一/二级常用字' };
  }
  if (tghz === '3') {
    return { min: 0, max: 2, label: '0–2 个', reason: '三级生僻字' };
  }
  const max = candidates.length ? Number(candidates[0].freq || 0) : 0;
  const top3 = candidates.slice(0, 3).reduce((sum, x) => sum + Number(x.freq || 0), 0);
  if (max >= 1000 || top3 >= 1500) {
    return { min: 2, max: 4, label: '2–4 个', reason: '表外但词频较高' };
  }
  return { min: 0, max: 2, label: '0–2 个', reason: '表外低频' };
}

function wordCandidates(ch) {
  if (!dictsDb || !candStmt) return [];
  if (wordCache.has(ch)) return wordCache.get(ch);
  const freq = readJieba();
  const seen = new Set();
  const out = [];
  for (const r of candStmt.all(ch)) {
    const w = String(r.word || '').trim();
    if (seen.has(w) || !w.includes(ch)) continue;
    if (!/^[\u3400-\u9fff]+$/.test(w)) continue;
    if (isProperNounWord(w, r.definition)) continue;
    seen.add(w);
    out.push({ word: w, source: r.source, freq: freq.get(w) || 0 });
  }
  out.sort((a, b) => (b.freq - a.freq) || (a.word.length - b.word.length) || a.word.localeCompare(b.word));
  const top = out.slice(0, 24);
  wordCache.set(ch, top);
  return top;
}

function glyphView(ch) {
  const out = [];
  const e = variantByStandard.get(ch);
  if (e) {
    out.push(e);
  }
  for (const x of variantByRelated.get(ch) || []) {
    if (!out.includes(x)) out.push(x);
  }
  return {
    entries: out.slice(0, 3),
    roles: tradByChar.get(ch) || null,
    twOnly: (variantData.twOnly || []).includes(ch)
  };
}

function readUnihan() {
  const map = new Map();
  if (!fs.existsSync(REF)) return map;
  for (const line of fs.readFileSync(REF, 'utf8').split(/\r?\n/)) {
    if (!line || line.startsWith('#')) continue;
    const c = line.split('\t');
    if (c.length >= 3) map.set(c[0], c[2]);
  }
  return map;
}
const unihan = readUnihan();

let dictsDb = null;
let poemDb = null;
let poemStmt = null;
const poemCache = new Map();
let dictStmt = null;
let candStmt = null;
const dictCache = new Map();
const wordCache = new Map();
let jiebaFreq = null;
const DICT_LABELS = {
  'moe-concised': '教育部·簡編本',
  'moe-revised': '教育部·重編本',
  'moe-mini': '教育部·小字典',
  'xinhua-zi': '新华字典·汉字',
  'cedict': 'CC-CEDICT（英文）'
};
const DICT_PRIORITY = { 'moe-concised': 0, 'moe-revised': 1, 'xinhua-zi': 2, 'moe-mini': 3, 'cedict': 4 };
if (fs.existsSync(DICTS_DB)) {
  try {
    dictsDb = new DatabaseSync(DICTS_DB, { readOnly: true });
    dictStmt = dictsDb.prepare(
      "SELECT source, pinyin, definition, quality FROM entry " +
      "WHERE headword = ? AND kind = 'char' AND definition <> ''"
    );
    candStmt = dictsDb.prepare(
      "SELECT e.headword word, e.source source, e.definition definition FROM entry_char ec " +
      "JOIN entry e ON e.id = ec.entry_id " +
      "WHERE ec.ch = ? AND e.kind = 'word' AND e.source IN ('xinhua-ci','cedict') " +
      "AND length(e.headword) BETWEEN 2 AND 4"
    );
  } catch (err) {
    console.log(`10-dicts 打开失败：${err.message}`);
  }
}

if (fs.existsSync(POEMS_DB)) {
  try {
    poemDb = new DatabaseSync(POEMS_DB, { readOnly: true });
    poemStmt = poemDb.prepare(
      'SELECT text,title,author,dynasty,poem_id,source,rank FROM candidate ' +
      'WHERE char = ? ORDER BY rank LIMIT 20'
    );
    console.log(`公版名句：${POEMS_DB}`);
  } catch (err) {
    console.log(`公版名句库打开失败：${err.message}`);
    poemDb = null;
  }
}

function quoteCandidates(ch) {
  if (!poemDb || !poemStmt) return [];
  if (poemCache.has(ch)) return poemCache.get(ch);
  const existing = new Set();
  for (const q of quoteStmt.all(ch)) existing.add(q.text);
  const out = [];
  for (const r of poemStmt.all(ch)) {
    out.push({
      text: r.text, title: r.title, author: r.author, dynasty: r.dynasty,
      poemId: r.poem_id, source: r.source,
      mustLearn: existing.has(r.text)
    });
  }
  poemCache.set(ch, out);
  return out;
}

function normalizePy(x) {
  return String(x || '').replace(/ɡ/g, 'g').replace(/\s+/g, '').toLowerCase();
}
function pyMatch(item, py) {
  const want = normalizePy(py);
  if (!want) return true;
  const have = normalizePy(item.pinyin);
  return !!have && (have.includes(want) || want.includes(have));
}
function dictRefs(ch, py) {
  if (!dictsDb || !dictStmt) return { refs: [], suggestions: [] };
  let refs = dictCache.get(ch);
  if (!refs) {
    refs = [];
    const seen = new Set();
    for (const r of dictStmt.all(ch)) {
      const text = String(r.definition || '').replace(/\r/g, '').trim().slice(0, 800);
      const key = r.source + '\u0000' + text;
      if (!text || seen.has(key)) continue;
      seen.add(key);
      refs.push({
        source: r.source, label: DICT_LABELS[r.source] || r.source,
        pinyin: r.pinyin || '', text
      });
    }
    refs.sort((a, b) => (DICT_PRIORITY[a.source] ?? 99) - (DICT_PRIORITY[b.source] ?? 99));
    dictCache.set(ch, refs);
  }
  const all = refs.slice().sort((a, b) => {
    const pa = pyMatch(a, py) ? 1 : 0;
    const pb = pyMatch(b, py) ? 1 : 0;
    return (pb - pa) || ((DICT_PRIORITY[a.source] ?? 99) - (DICT_PRIORITY[b.source] ?? 99));
  });
  const suggestions = [];
  for (const src of ['moe-concised', 'moe-revised', 'xinhua-zi', 'moe-mini']) {
    const item = all.find((r) => r.source === src && pyMatch(r, py));
    if (item) {
      const parts = suggest(item.text, ch);
      if (parts.length) { suggestions.push(...parts); break; }
    }
  }
  return { refs: all.slice(0, 5), suggestions: suggestions.slice(0, 3) };
}

function suggest(text, ch) {
  const raw = String(text || '').replace(/\r/g, '').replace(/\u3000/g, ' ');
  const bad = /--|《|》|郑码|U\+|五笔/;
  const lines = raw.split('\n').map((x) => x.trim()).filter(Boolean).filter((x) => !bad.test(x));
  const esc = String(ch || '').replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  const head = new RegExp('^' + esc + '\\s*[a-zA-Zāáǎàēéěèīíǐìōóǒòūúǔùǖǘǚǜüɡńňǹ]*\\s*');
  const num = /(?:^|[。；\s])(?:[⒈⒉⒊⒋⒌⒍⒎⒏⒐⒑]|[①②③④⑤⑥⑦⑧⑨⑩]|\d+[.、])\s*/;
  const clean = (s) => {
    let x = String(s || '')
      .replace(num, '')
      .replace(/^\[[^\]]+\]\s*/, '')
      .replace(/^[〈<][^〉>]*[〉>]\s*/, '')
      .replace(/（[^）]*）|\([^)]*\)/g, '')
      .replace(/[～~].*$/, '')
      .split('。')[0]
      .replace(/\s+/g, ' ')
      .replace(/^[；;，,、\s]+|[；;，,、\s]+$/g, '')
      .trim();
    return [...x].slice(0, 34).join('');
  };
  const out = [];
  const push = (x) => {
    if (x && !/^(如|例|见|又|另见|同[「"])/.test(x) && !out.includes(x)) out.push(x);
  };
  for (const line of lines) {
    const body = line.replace(head, '').trim();
    if (!num.test(body) && !/^[⒈⒉⒊⒋⒌⒍⒎⒏⒐⒑①②③④⑤⑥⑦⑧⑨⑩]/.test(body)) continue;
    for (const p of body.split(/(?=[⒈⒉⒊⒋⒌⒍⒎⒏⒐⒑①②③④⑤⑥⑦⑧⑨⑩]|(?:^|\s)\d+[.、])/)) push(clean(p));
    if (out.length >= 3) break;
  }
  if (!out.length) {
    for (const line of lines) {
      const body = line.replace(head, '').trim();
      if (!body || /^[（(]|本义|象形|会意|形声|假借/.test(body)) continue;
      push(clean(body));
      if (out.length >= 3) break;
    }
  }
  return out;
}

const fieldStmt = db.prepare('SELECT field,status,na_reason,pending_reason,note FROM field_status WHERE char=?');
const glossStmt = db.prepare('SELECT text,source,risk,note FROM gloss WHERE char=?');
const wordStmt = db.prepare('SELECT word,rank,source,risk,note FROM word WHERE char=? ORDER BY rank,id');
const quoteStmt = db.prepare('SELECT text,title,author,dynasty,tag,source,risk,note FROM quote WHERE char=? ORDER BY id');
const glyphStmt = db.prepare('SELECT status,note FROM glyph_status WHERE char=?');

function statusMap(ch) {
  const m = { gloss: 'missing', words: 'missing', quotes: 'missing' };
  const extra = {};
  for (const r of fieldStmt.all(ch)) {
    m[r.field] = r.status;
    extra[r.field] = { na_reason: r.na_reason, pending_reason: r.pending_reason, note: r.note };
  }
  return { statuses: m, extra };
}

function entryPayload(ch) {
  const e = db.prepare('SELECT char,pinyin,tghz,data_version FROM entry WHERE char=?').get(ch);
  if (!e) return null;
  const { statuses, extra } = statusMap(ch);
  const gloss = glossStmt.get(ch) || { text: '', source: '', risk: '', note: '' };
  const words = wordStmt.all(ch);
  const quotes = quoteStmt.all(ch);
  const glyph = glyphStmt.get(ch) || { status: 'auto', note: '' };
  return {
    ...e,
    statuses,
    extra,
    gloss,
    words,
    quotes,
    glyph,
    glyphView: glyphView(ch),
    unihan: unihan.get(ch) || ''
  };
}

function listRows() {
  const entries = db.prepare(
    'SELECT e.char,e.pinyin,e.tghz,g.text gloss FROM entry e LEFT JOIN gloss g ON g.char=e.char ORDER BY e.char'
  ).all();
  const fsMap = new Map();
  for (const r of db.prepare('SELECT char,field,status,na_reason,pending_reason FROM field_status').all()) {
    if (!fsMap.has(r.char)) fsMap.set(r.char, {});
    fsMap.get(r.char)[r.field] = { status: r.status, na_reason: r.na_reason, pending_reason: r.pending_reason };
  }
  const gsMap = new Map();
  for (const r of db.prepare('SELECT char,status FROM glyph_status').all()) gsMap.set(r.char, r.status);
  return entries.map((e) => {
    const s = fsMap.get(e.char) || {};
    return {
      char: e.char, pinyin: e.pinyin, tghz: e.tghz,
      glossPreview: String(e.gloss || '').slice(0, 56),
      statuses: {
        gloss: (s.gloss && s.gloss.status) || 'missing',
        words: (s.words && s.words.status) || 'missing',
        quotes: (s.quotes && s.quotes.status) || 'missing'
      },
      na: {
        gloss: (s.gloss && s.gloss.na_reason) || '',
        words: (s.words && s.words.na_reason) || '',
        quotes: (s.quotes && s.quotes.na_reason) || ''
      },
      pending: {
        gloss: (s.gloss && s.gloss.pending_reason) || '',
        words: (s.words && s.words.pending_reason) || '',
        quotes: (s.quotes && s.quotes.pending_reason) || ''
      },
      glyph: gsMap.get(e.char) || 'auto'
    };
  });
}

let allRows = listRows();

function stats() {
  const fields = { gloss: {}, words: {}, quotes: {} };
  let contentReviewed = 0;
  for (const r of allRows) {
    for (const f of ['gloss', 'words', 'quotes']) {
      fields[f][r.statuses[f]] = (fields[f][r.statuses[f]] || 0) + 1;
    }
    if (r.statuses.gloss === 'reviewed' &&
        r.statuses.words === 'reviewed' &&
        r.statuses.quotes === 'reviewed') {
      contentReviewed++;
    }
  }
  const glyph = {};
  for (const r of allRows) glyph[r.glyph] = (glyph[r.glyph] || 0) + 1;
  const na = allRows.filter((r) => Object.values(r.statuses).includes('na')).length;
  const pending = allRows.filter((r) => Object.values(r.statuses).includes('pending')).length;
  return {
    total: allRows.length,
    contentReviewed,
    fields, glyph, na, pending,
    risks: riskSummary(),
    signoff: latestSignoff(),
    version: VERSION
  };
}

function latestSignoff() {
  try {
    return db.prepare(
      'SELECT version,signed_off_by,signed_at,note,high_content,high_glyph,' +
      'medium_open,drafts,hap_sha256,app_sha256,apk_sha256,build_commit ' +
      'FROM release_signoff ORDER BY signed_at DESC LIMIT 1'
    ).get() || null;
  } catch {
    return null;
  }
}

function riskSummary() {
  const out = {
    open: 0, acknowledged: 0, highOpen: 0, mediumOpen: 0,
    byField: {}, byReason: {}, version: VERSION
  };
  for (const r of db.prepare(
    'SELECT severity,status,field,reason,COUNT(*) n FROM risk WHERE opened_version=? ' +
    'GROUP BY severity,status,field,reason'
  ).all(VERSION)) {
    if (r.status === 'acknowledged') out.acknowledged += r.n;
    else {
      out.open += r.n;
      if (r.severity === 'high') out.highOpen += r.n;
      if (r.severity === 'medium') out.mediumOpen += r.n;
    }
    out.byField[r.field] = (out.byField[r.field] || 0) + r.n;
    out.byReason[r.reason] = (out.byReason[r.reason] || 0) + r.n;
  }
  return out;
}

function riskList(status, severity, field, limit) {
  let sql = 'SELECT r.id,r.char,e.pinyin,r.field,r.reason,r.severity,r.status,' +
    'r.opened_version,r.target_version,r.note,r.signed_off_by,r.updated_at ' +
    'FROM risk r LEFT JOIN entry e ON e.char=r.char WHERE r.opened_version=?';
  const args = [VERSION];
  if (status && status !== 'all') { sql += ' AND r.status=?'; args.push(status); }
  if (severity) { sql += ' AND r.severity=?'; args.push(severity); }
  if (field) { sql += ' AND r.field=?'; args.push(field); }
  sql += " ORDER BY CASE r.severity WHEN 'high' THEN 0 ELSE 1 END, r.id DESC LIMIT ?";
  args.push(Math.min(1000, Math.max(1, Number(limit) || 500)));
  return db.prepare(sql).all(...args);
}

function signOffRisk(body) {
  const id = Number(body.id);
  const who = String(body.signed_off_by || '').trim();
  const note = String(body.note || '').trim().slice(0, 500);
  if (!Number.isInteger(id) || id <= 0) throw new Error('risk id 不合法');
  if (!who) throw new Error('签字人不能为空');
  const row = db.prepare('SELECT * FROM risk WHERE id=?').get(id);
  if (!row) throw new Error('风险记录不存在');
  if (row.status === 'acknowledged' && row.signed_off_by === who) {
    return { id, already: true };
  }
  db.prepare('UPDATE risk SET status=?,signed_off_by=?,note=?,updated_at=? WHERE id=?')
    .run('acknowledged', who, note || row.note, nowIso(), id);
  audit(row.char, row.field, 'risk-signoff',
    { status: row.status, signed_off_by: row.signed_off_by },
    { status: 'acknowledged', signed_off_by: who, note: note || row.note });
  return { id, already: false };
}

function refresh() {
  allRows = listRows();
}

function audit(ch, field, action, oldValue, newValue) {
  db.prepare('INSERT INTO audit(char,field,action,old_value,new_value,at) VALUES (?,?,?,?,?,?)')
    .run(ch, field, action, JSON.stringify(oldValue), JSON.stringify(newValue), nowIso());
}

function saveField(body) {
  const ch = String(body.char || '');
  const field = String(body.field || '');
  const status = String(body.status || '');
  if (!['gloss', 'words', 'quotes', 'glyph'].includes(field)) throw new Error('field 不合法');
  if (field === 'glyph') {
    if (!['auto', 'reviewed', 'flagged'].includes(status)) throw new Error('字形 status 不合法');
  } else if (!STATUSES.has(status)) {
    throw new Error('status 不合法');
  }
  const entry = db.prepare('SELECT char FROM entry WHERE char=?').get(ch);
  if (!entry) throw new Error(`找不到字：${ch}`);
  const old = entryPayload(ch);
  const naReason = String(body.na_reason || '').trim();
  const pendingReason = String(body.pending_reason || '').trim();
  const note = String(body.note || '').trim().slice(0, 500);
  if (status === 'na' && !NA_REASONS.has(naReason)) throw new Error('N/A 必须选理由');
  if (status === 'pending' && !pendingReason) throw new Error('待考必须写原因');

  let finalStatus = status;
  if (field === 'gloss') {
    const t = String(body.text || '').trim();
    if (t && finalStatus === 'missing') finalStatus = 'draft';
  } else if (field === 'words') {
    const w = Array.isArray(body.words) ? body.words.filter(Boolean) : [];
    if (w.length && finalStatus === 'missing') finalStatus = 'draft';
  } else if (field === 'quotes') {
    const q = Array.isArray(body.quotes) ? body.quotes : [];
    if (q.length && finalStatus === 'missing') finalStatus = 'draft';
  }

  const tx = db.prepare('BEGIN');
  tx.run();
  try {
    if (field === 'glyph') {
      db.prepare('UPDATE glyph_status SET status=?,note=?,updated_at=? WHERE char=?')
        .run(status, note, nowIso(), ch);
      audit(ch, field, 'glyph', { status: old.glyph.status }, { status, note });
    } else if (field === 'gloss') {
      const text = String(body.text || '').replace(/[\t\r\n]+/g, ' ').replace(/\s+/g, ' ').trim();
      if (status === 'reviewed' || status === 'draft') {
        const len = [...text].length;
        if (len < MIN_GLOSS || len > MAX_GLOSS) throw new Error(`简释 ${len} 字，应为 ${MIN_GLOSS}–${MAX_GLOSS}`);
        if (text.includes(ch)) throw new Error('简释不能含本字');
      }
      db.prepare('UPDATE gloss SET text=?,note=? WHERE char=?').run(text, note, ch);
      db.prepare('UPDATE field_status SET status=?,na_reason=?,pending_reason=?,note=?,updated_at=? WHERE char=? AND field=?')
        .run(finalStatus, naReason, pendingReason, note, nowIso(), ch, field);
      audit(ch, field, 'gloss', old.gloss, { text, status: finalStatus, naReason, pendingReason });
    } else if (field === 'words') {
      const words = Array.isArray(body.words) ? body.words.map((x) => String(x).trim()).filter(Boolean) : [];
      if (words.length > 4) throw new Error('组词最多 4 个');
      for (const w of words) {
        const len = [...w].length;
        if (len < 2 || len > 4) throw new Error(`组词「${w}」应为 2–4 字`);
        if (!w.includes(ch)) throw new Error(`组词「${w}」不含本字`);
      }
      if (status === 'reviewed' && words.length === 0) throw new Error('已审组词至少要有 1 个');
      db.prepare('DELETE FROM word WHERE char=?').run(ch);
      const ins = db.prepare('INSERT INTO word(char,word,rank,source,risk,note) VALUES (?,?,?,?,?,\'\')');
      words.forEach((w, i) => ins.run(ch, w, i, 'manual', ''));
      db.prepare('UPDATE field_status SET status=?,na_reason=?,pending_reason=?,note=?,updated_at=? WHERE char=? AND field=?')
        .run(finalStatus, naReason, pendingReason, note, nowIso(), ch, field);
      audit(ch, field, 'words', old.words.map((x) => x.word), words);
    } else {
      const quotes = Array.isArray(body.quotes) ? body.quotes : [];
      if (quotes.length > 2) throw new Error('名句最多 2 句');
      for (const q of quotes) {
        const text = String(q.text || '').trim();
        if (!text.includes(ch)) throw new Error('名句必须含本字');
        const tag = String(q.tag || '').trim();
        if (tag && tag !== '必学') throw new Error('名句标签只能是「必学」');
      }
      if (status === 'reviewed' && quotes.length === 0) throw new Error('已审名句至少要有 1 句');
      db.prepare('DELETE FROM quote WHERE char=?').run(ch);
      const ins = db.prepare(
        'INSERT INTO quote(char,text,title,author,dynasty,tag,source,risk,note) VALUES (?,?,?,?,?,?,?,\'\',\'\')'
      );
      for (const q of quotes) {
        ins.run(ch, String(q.text || '').trim(), String(q.title || '').trim(),
          String(q.author || '').trim(), String(q.dynasty || '').trim(),
          String(q.tag || '').trim(), 'manual');
      }
      db.prepare('UPDATE field_status SET status=?,na_reason=?,pending_reason=?,note=?,updated_at=? WHERE char=? AND field=?')
        .run(finalStatus, naReason, pendingReason, note, nowIso(), ch, field);
      audit(ch, field, 'quotes', old.quotes, quotes);
    }
    db.prepare('COMMIT').run();
    refresh();
    return entryPayload(ch);
  } catch (err) {
    db.prepare('ROLLBACK').run();
    throw err;
  }
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    let s = '';
    req.on('data', (c) => {
      s += c;
      if (s.length > 1_000_000) { reject(new Error('请求太大')); req.destroy(); }
    });
    req.on('end', () => resolve(s));
    req.on('error', reject);
  });
}

function glyphPayload(ch) {
  const v = glyphView(ch);
  return {
    entries: v.entries.map((e) => ({
      standard: e.standard, conflict: e.conflict || '', status: e.status || '',
      cnTrad: e.cnTrad || [], cnVariants: e.cnVariants || [],
      cnAliases: e.cnAliases || [], twStandard: e.twStandard || [],
      twShared: !!e.twShared
    })),
    roles: v.roles,
    twOnly: v.twOnly
  };
}

const server = http.createServer(async (req, res) => {
  try {
    const url = new URL(req.url, `http://${req.headers.host || '127.0.0.1'}`);
    if (req.method === 'GET' && (url.pathname === '/' || url.pathname === '/index.html')) {
      const html = fs.readFileSync(HTML);
      res.writeHead(200, {
        'Content-Type': 'text/html; charset=utf-8',
        'Cache-Control': 'no-store',
        'Content-Length': html.length
      });
      res.end(html);
      return;
    }
    if (req.method === 'GET' && url.pathname === '/api/rows') {
      json(res, 200, { rows: allRows, stats: stats() });
      return;
    }
    if (req.method === 'GET' && url.pathname === '/api/entry') {
      const ch = url.searchParams.get('char') || '';
      const data = entryPayload(ch);
      if (!data) return json(res, 404, { error: 'not found' });
      data.glyphView = glyphPayload(ch);
      json(res, 200, data);
      return;
    }
    if (req.method === 'GET' && url.pathname === '/api/ref') {
      const ch = url.searchParams.get('char') || '';
      const py = url.searchParams.get('pinyin') || '';
      json(res, 200, dictRefs(ch, py));
      return;
    }
    if (req.method === 'GET' && url.pathname === '/api/quote-candidates') {
      const ch = url.searchParams.get('char') || '';
      if ([...ch].length !== 1) return json(res, 400, { error: 'char 必须是单个字' });
      json(res, 200, { candidates: quoteCandidates(ch) });
      return;
    }
    if (req.method === 'GET' && url.pathname === '/api/word-candidates') {
      const ch = url.searchParams.get('char') || '';
      if ([...ch].length !== 1) return json(res, 400, { error: 'char 必须是单个字' });
      const entry = db.prepare('SELECT tghz FROM entry WHERE char=?').get(ch);
      const candidates = wordCandidates(ch);
      json(res, 200, { candidates, target: wordTarget(entry ? entry.tghz : '0', candidates) });
      return;
    }
    if (req.method === 'GET' && url.pathname === '/api/release-signoff') {
      json(res, 200, { signoff: latestSignoff() });
      return;
    }
    if (req.method === 'GET' && url.pathname === '/api/risks') {
      const status = url.searchParams.get('status') || 'open';
      const severity = url.searchParams.get('severity') || '';
      const field = url.searchParams.get('field') || '';
      const limit = url.searchParams.get('limit') || '500';
      json(res, 200, {
        risks: riskList(status, severity, field, limit),
        summary: riskSummary(),
        version: VERSION
      });
      return;
    }
    if (req.method === 'POST' && url.pathname === '/api/risk/signoff') {
      const raw = await readBody(req);
      let body;
      try { body = JSON.parse(raw); } catch { return json(res, 400, { error: 'JSON 解析失败' }); }
      try {
        const out = signOffRisk(body);
        json(res, 200, { ok: true, ...out, summary: riskSummary() });
      } catch (err) {
        json(res, 400, { error: err.message });
      }
      return;
    }
    if (req.method === 'POST' && url.pathname === '/api/update') {
      const raw = await readBody(req);
      let body;
      try { body = JSON.parse(raw); } catch { return json(res, 400, { error: 'JSON 解析失败' }); }
      try {
        const entry = saveField(body);
        json(res, 200, { ok: true, entry, stats: stats() });
      } catch (err) {
        json(res, 400, { error: err.message });
      }
      return;
    }
    json(res, 404, { error: 'not found' });
  } catch (err) {
    console.error(err);
    json(res, 500, { error: err.message || 'server error' });
  }
});

process.on('SIGINT', () => {
  try { db.close(); } catch {}
  process.exit(0);
});

server.listen(PORT, '127.0.0.1', () => {
  console.log('字苗 · 四栏工作台');
  console.log(`  库：${path.relative(ROOT, DB_PATH)}`);
  console.log(`  打开：http://127.0.0.1:${PORT}`);
  console.log(`  条目：${allRows.length}；内容三栏全审：${stats().contentReviewed}`);
});
