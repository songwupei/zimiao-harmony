#!/usr/bin/env node
// 公版名句候选索引：canonical poems.jsonl → poem-candidates.db
//
// 用法：
//   node tools/build-poem-candidates.mjs
//   node tools/build-poem-candidates.mjs --check
//
// 源：/home/songwp/NutstoreFiles/8-MyData/Poems/canonical/poems.jsonl
//     （chinese-poetry，MIT；诗文本身为公版）
// 输出：tools/data/lexicon/poem-candidates.db（只读候选，不直接进入 App）
//
// 规则：每字保留最多 12 句；5–20 个汉字；优先 7 字左右、唐宋、有作者；
//       按标点归一化后的文本去重；最终由编辑在四栏工作台选用。

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { DatabaseSync } from 'node:sqlite';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const DICT = path.join(ROOT, 'entry/src/main/resources/rawfile/strokes/dict.json');
const SRC = process.env.POEMS_JSONL
  || '/home/songwp/NutstoreFiles/8-MyData/Poems/canonical/poems.jsonl';
const OUT = path.join(ROOT, 'tools/data/lexicon/poem-candidates.db');
const RANK = process.env.POEMS_RANK
  || '/home/songwp/NutstoreFiles/Knowledge/HANZI/chinese-poetry/rank';
const rankCache = new Map();
const POEM_LINES = path.join(ROOT, 'entry/src/main/resources/rawfile/lexicon/poem-lines.json');
const FAMOUS_AUTHORS = new Set([
  '李白','杜甫','白居易','王维','孟浩然','王昌龄','王之涣','杜牧','李商隐','刘禹锡',
  '韩愈','柳宗元','苏轼','辛弃疾','李清照','陆游','欧阳修','王安石','范仲淹','晏殊',
  '柳永','秦观','周邦彦','姜夔','纳兰性德','李煜','曹操','陶渊明','谢灵运','王勃',
  '陈子昂','贺知章','张若虚','崔颢','高适','岑参','韦应物','温庭筠','李贺','杜荀鹤'
]);
const norm = (s) => String(s || '').replace(/[\s，。！？、；：,.!?;:“”‘’（）()《》〈〉「」『』]/g, '');
const mustLearnLines = new Set();
const ANTHOLOGY_KEYS = new Set();
const CP = '/home/songwp/NutstoreFiles/Knowledge/HANZI/chinese-poetry';
try {
  const tang = JSON.parse(fs.readFileSync(path.join(CP, '蒙学/tangshisanbaishou.json'), 'utf8'));
  const walk = (x) => {
    if (Array.isArray(x)) { x.forEach(walk); return; }
    if (!x || typeof x !== 'object') return;
    if (x.chapter && x.author) {
      ANTHOLOGY_KEYS.add(norm(x.chapter) + '|' + norm(x.author));
    }
    for (const v of Object.values(x)) walk(v);
  };
  walk(tang);
  for (const x of JSON.parse(fs.readFileSync(path.join(CP, '宋词/宋词三百首.json'), 'utf8'))) {
    ANTHOLOGY_KEYS.add(norm(x.rhythmic) + '|' + norm(x.author));
  }
  for (const x of JSON.parse(fs.readFileSync(path.join(CP, '水墨唐诗/shuimotangshi.json'), 'utf8'))) {
    ANTHOLOGY_KEYS.add(norm(x.title) + '|' + norm(x.author));
  }
} catch (err) {
  console.log('选集加载失败：' + err.message);
}
try {
  const d = JSON.parse(fs.readFileSync(POEM_LINES, 'utf8'));
  for (const arr of d.lines || []) for (const q of arr) mustLearnLines.add(norm(q.text));
} catch {}
const CHECK = process.argv.includes('--check');
const PER_CHAR = 12;
const MAX_HAN = 20;
const MIN_HAN = 5;

if (!fs.existsSync(SRC)) {
  console.error(`找不到诗词源：${SRC}`);
  process.exit(1);
}

const dict = JSON.parse(fs.readFileSync(DICT, 'utf8'));
const visible = new Set();
for (let i = 0; i < dict.chars.length; i++) {
  if (dict.hasStrokes[i] === 1) visible.add(dict.chars[i]);
}

const HAN = /\p{Script=Han}/u;
const ALLOWED = /^[\p{Script=Han}，。！？、；：,.!?;:“”‘’（）()《》〈〉「」『』\s]+$/u;

function hanCount(s) {
  let n = 0;
  for (const ch of s) if (HAN.test(ch)) n++;
  return n;
}

function fameOf(p) {
  const file = String(p.source_file || '');
  const m = file.match(/(poet\.tang|ci\.song)\.(\d+)\.json$/);
  if (!m) return 0;
  const prefix = m[1];
  const idx = m[2];
  const key = prefix + ':' + idx;
  let arr = rankCache.get(key);
  if (!arr) {
    const dir = prefix.startsWith('poet') ? 'poet' : 'ci';
    const rankFile = path.join(RANK, dir, `${prefix}.rank.${idx}.json`);
    if (fs.existsSync(rankFile)) {
      try { arr = JSON.parse(fs.readFileSync(rankFile, 'utf8')); } catch { arr = []; }
    } else {
      arr = [];
    }
    rankCache.set(key, arr);
  }
  const r = arr[p.source_index];
  if (!r) return 0;
  const total = Number(r.baidu || 0) + Number(r.bing || 0) + Number(r.bing_en || 0) +
    Number(r.google || 0) + Number(r.so360 || 0);
  return total > 0 ? Math.log10(1 + total) : 0;
}

function score(line, p, fame) {
  const n = hanCount(line);
  const dynasty = p.dynasty || '';
  const author = p.author || '';
  let s = 1000 - Math.abs(n - 7) * 9;
  if (dynasty === '唐' || dynasty === '宋') s += 18;
  if (author) s += 6;
  if (FAMOUS_AUTHORS.has(author)) s += 70;
  if (ANTHOLOGY_KEYS.has(norm(p.title) + '|' + norm(author))) s += 280;
  if (mustLearnLines.has(norm(line))) s += 600;
  s += (Number(fame) || 0) * 22;
  return s;
}

const byChar = new Map();
let poems = 0;
let lines = 0;
let kept = 0;

function handlePoem(p) {
  poems++;
  const plines = Array.isArray(p.paragraphs) && p.paragraphs.length
    ? p.paragraphs
    : String(p.text || '').split(/\n+/);
  for (const raw of plines) {
    const s = String(raw || '').replace(/\s+/g, ' ').trim();
    if (!s || !ALLOWED.test(s)) continue;
    const n = hanCount(s);
    if (n < MIN_HAN || n > MAX_HAN) continue;
    lines++;
    const chars = new Set([...s].filter((c) => HAN.test(c) && visible.has(c)));
    const sc = score(s, p, fameOf(p));
    for (const c of chars) {
      let arr = byChar.get(c);
      if (!arr) { arr = []; byChar.set(c, arr); }
      arr.push({
        char: c, text: s, title: p.title || '', author: p.author || '',
        dynasty: p.dynasty || '', poemId: p.poem_id || '', score: sc
      });
      if (arr.length > 80) {
        arr.sort((a, b) => b.score - a.score);
        arr.length = 50;
      }
    }
    kept += chars.size;
  }
}

for (const line of fs.readFileSync(SRC, 'utf8').split(/\r?\n/)) {
  if (!line.trim()) continue;
  let p;
  try { p = JSON.parse(line); } catch { continue; }
  handlePoem(p);
}

const rows = [];
for (const [ch, arr] of byChar) {
  arr.sort((a, b) => b.score - a.score || a.text.length - b.text.length || a.text.localeCompare(b.text));
  const picked = [];
  const local = new Set();
  for (const x of arr) {
    const key = norm(x.text) + '\u0000' + norm(x.title);
    if (local.has(key)) continue;
    local.add(key);
    picked.push(x);
    if (picked.length >= PER_CHAR) break;
  }
  picked.forEach((x, i) => rows.push({ ...x, rank: i }));
}
console.log(`诗词 ${poems} 首，候选句 ${lines} 行，字-候选边 ${kept}`);
console.log(`覆盖 ${byChar.size} / ${visible.size} 字，保留 ${rows.length} 条（每字 ≤${PER_CHAR}）`);

if (CHECK) {
  process.exit(0);
}

if (fs.existsSync(OUT)) {
  const stamp = new Date().toISOString().replace(/[-:]/g, '').replace(/\..+/, '');
  const backup = `${OUT}.bak-${stamp}`;
  fs.copyFileSync(OUT, backup);
  console.log(`备份：${path.relative(ROOT, backup)}`);
  fs.rmSync(OUT);
}
const db = new DatabaseSync(OUT);
db.exec('PRAGMA journal_mode = DELETE;');
db.exec(`
  CREATE TABLE candidate (
    char TEXT NOT NULL,
    text TEXT NOT NULL,
    title TEXT NOT NULL DEFAULT '',
    author TEXT NOT NULL DEFAULT '',
    dynasty TEXT NOT NULL DEFAULT '',
    poem_id TEXT NOT NULL DEFAULT '',
    source TEXT NOT NULL DEFAULT 'chinese-poetry',
    score REAL NOT NULL DEFAULT 0,
    rank INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (char, text, title)
  );
  CREATE INDEX idx_candidate_char ON candidate(char, rank);
`);
const ins = db.prepare(
  'INSERT OR IGNORE INTO candidate(char,text,title,author,dynasty,poem_id,source,score,rank) ' +
  'VALUES (?,?,?,?,?,?,?,?,?)'
);
db.exec('BEGIN');
for (const r of rows) {
  ins.run(r.char, r.text, r.title, r.author, r.dynasty, r.poemId,
    'chinese-poetry', Math.max(0, Number(r.score) || 0), r.rank);
}
db.exec('COMMIT');

const n = db.prepare('SELECT COUNT(*) n FROM candidate').get().n;
const chars = db.prepare('SELECT COUNT(DISTINCT char) n FROM candidate').get().n;
console.log(`写库：${path.relative(ROOT, OUT)}，${n} 条，${chars} 字`);
db.close();
