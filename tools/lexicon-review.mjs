#!/usr/bin/env node
// 字苗 · 简释审核本地服务
//
// 用法：
//   node tools/lexicon-review.mjs
//   打开终端打印的 http://127.0.0.1:8787
//
// 行为：
//   - 读取 tools/data/lexicon/beyond-level1.tsv（可用 LEXICON_REVIEW_TSV 覆盖）
//   - 页面点「确认」→ reviewed=1；「改正」→ 改 gloss；「存疑」→ 单独备注
//   - 每次保存原子写回 TSV，并在同目录留一份 .bak-时间戳 备份
//   - 备注存 tools/.cache/lexicon/review-notes.json（不进仓库、不进包）
//
// 仅绑定 127.0.0.1，不对外网开放。

import fs from 'node:fs';
import path from 'node:path';
import http from 'node:http';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const TSV = process.env.LEXICON_REVIEW_TSV
  ? path.resolve(process.env.LEXICON_REVIEW_TSV)
  : path.join(ROOT, 'tools/data/lexicon/beyond-level1.tsv');
const REF = path.join(ROOT, 'tools/.cache/lexicon/beyond-level1-reference.tsv');
const NOTES = process.env.LEXICON_REVIEW_NOTES
  ? path.resolve(process.env.LEXICON_REVIEW_NOTES)
  : path.join(ROOT, 'tools/.cache/lexicon/review-notes.json');
const HTML = path.join(ROOT, 'tools/lexicon-review.html');
const REF_WORD = process.env.LEXICON_REF_WORD
  || '/home/songwp/NutstoreFiles/8-MyData/ChineseToken/chinese-xinhua/data/word.json';
const REF_MINI = process.env.LEXICON_REF_MINI
  || '/home/songwp/NutstoreFiles/8-MyData/ChineseToken/dict_mini_20260929/dict_mini_2019_20260929_simplified_pinyin_readable.json';
const DICTS_DB = process.env.LEXICON_DICTS_DB
  || '/home/songwp/NutstoreFiles/Knowledge/HANZI/10-dicts/02-db/dicts.db';
const PORT = Number(process.env.PORT || 8787);
const MIN_GLOSS = 10;
const MAX_GLOSS = 30;

if (!fs.existsSync(TSV)) {
  console.error(`找不到审核表：${TSV}`);
  process.exit(1);
}
if (!fs.existsSync(HTML)) {
  console.error(`找不到页面：${HTML}`);
  process.exit(1);
}

function readUnihan() {
  const map = new Map();
  if (!fs.existsSync(REF)) {
    return map;
  }
  for (const line of fs.readFileSync(REF, 'utf8').split(/\r?\n/)) {
    if (!line || line.startsWith('#')) continue;
    const cols = line.split('\t');
    if (cols.length >= 3) map.set(cols[0], cols[2]);
  }
  return map;
}

function readNotes() {
  try {
    return JSON.parse(fs.readFileSync(NOTES, 'utf8'));
  } catch {
    return {};
  }
}

function truncateRef(text, n = 700) {
  const s = String(text || '').replace(/\r/g, '').trim();
  return [...s].slice(0, n).join('');
}

// 从参考释义里抽 1–3 条短建议，只用于头脑风暴；不是发布文案。
function suggestFromRef(text, char) {
  const raw = String(text || '').replace(/\r/g, '').replace(/\u3000/g, ' ');
  const bad = /--|《|》|郑码|U\+|五笔/;
  const lines = raw.split('\n').map((x) => x.trim()).filter(Boolean).filter((x) => !bad.test(x));
  const escaped = String(char || '').replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  const head = new RegExp('^' + escaped + '\\s*[a-zA-Zāáǎàēéěèīíǐìōóǒòūúǔùǖǘǚǜüɡńňǹ]*\\s*');
  const number = /(?:^|[。；\s])(?:[⒈⒉⒊⒋⒌⒍⒎⒏⒐⒑]|[①②③④⑤⑥⑦⑧⑨⑩]|\d+[.、])\s*/;
  const clean = (s) => {
    let x = String(s || '')
      .replace(number, '')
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
  // 先找形如「⒈…」「1.…」的义项段
  for (const line of lines) {
    const body = line.replace(head, '').trim();
    if (!number.test(body) && !/^[⒈⒉⒊⒋⒌⒍⒎⒏⒐⒑①②③④⑤⑥⑦⑧⑨⑩]/.test(body)) continue;
    const parts = body.split(/(?=[⒈⒉⒊⒋⒌⒍⒎⒏⒐⒑①②③④⑤⑥⑦⑧⑨⑩]|(?:^|\s)\d+[.、])/);
    for (const p of parts) push(clean(p));
    if (out.length >= 3) break;
  }
  if (out.length === 0) {
    for (const line of lines) {
      const body = line.replace(head, '').trim();
      if (!body || /^[（(]|本义|象形|会意|形声|假借/.test(body)) continue;
      push(clean(body));
      if (out.length >= 3) break;
    }
  }
  return out.slice(0, 3);
}

function readWordRef() {
  const map = new Map();
  if (!fs.existsSync(REF_WORD)) {
    console.log(`参考词典未找到（跳过）：${REF_WORD}`);
    return map;
  }
  try {
    const data = JSON.parse(fs.readFileSync(REF_WORD, 'utf8'));
    for (const x of data) {
      if (x && x.word) {
        map.set(x.word, {
          pinyin: x.pinyin || '',
          full: String(x.explanation || ''),
          text: truncateRef(x.explanation || ''),
          source: '新华字典数据库（参考，不进包）'
        });
      }
    }
    console.log(`参考词典：${map.size} 字（${path.basename(REF_WORD)}，仅本地核对）`);
  } catch (err) {
    console.log(`参考词典读取失败（跳过）：${err.message}`);
  }
  return map;
}

function readMiniRef() {
  const map = new Map();
  if (!fs.existsSync(REF_MINI)) {
    return map;
  }
  try {
    const data = JSON.parse(fs.readFileSync(REF_MINI, 'utf8'));
    for (const x of data) {
      if (x && x['单字']) {
        map.set(x['单字'], {
          pinyin: x['拼音'] || '',
          full: String(x['解释'] || ''),
          text: truncateRef(x['解释'] || ''),
          source: 'dict_mini（参考，不进包）'
        });
      }
    }
    console.log(`参考词典：${map.size} 字（${path.basename(REF_MINI)}，仅本地核对）`);
  } catch (err) {
    console.log(`dict_mini 读取失败（跳过）：${err.message}`);
  }
  return map;
}

const unihan = readUnihan();
const wordRef = readWordRef();
const miniRef = readMiniRef();

// 10-dicts 多源库（只读，按字实时查；不进仓库/包）
let dictsDb = null;
let dictStmt = null;
let dictCharSet = new Set();
const dictCache = new Map();
const DICT_LABELS = {
  'moe-concised': '教育部·簡編本',
  'moe-revised': '教育部·重編本',
  'moe-mini': '教育部·小字典',
  'xinhua-zi': '新华字典·汉字',
  'cedict': 'CC-CEDICT（英文）'
};
const DICT_PRIORITY = { 'moe-concised': 0, 'moe-revised': 1, 'xinhua-zi': 2, 'moe-mini': 3, 'cedict': 4 };

async function openDictsDb() {
  if (!fs.existsSync(DICTS_DB)) {
    console.log(`10-dicts 未找到（跳过）：${DICTS_DB}`);
    return;
  }
  try {
    const { DatabaseSync } = await import('node:sqlite');
    dictsDb = new DatabaseSync(DICTS_DB, { readOnly: true });
    dictStmt = dictsDb.prepare(
      "SELECT source, pinyin, definition, quality FROM entry " +
      "WHERE headword = ? AND kind = 'char' AND definition <> ''"
    );
    const all = dictsDb.prepare(
      "SELECT DISTINCT headword FROM entry WHERE kind = 'char' AND definition <> ''"
    ).all();
    dictCharSet = new Set(all.map((x) => x.headword));
    console.log(`10-dicts：${DICTS_DB}（只读，多源核对）`);
  } catch (err) {
    console.log(`10-dicts 打开失败（跳过）：${err.message}`);
    dictsDb = null;
  }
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

function dictRefs(ch) {
  if (!dictsDb || !dictStmt) return [];
  if (dictCache.has(ch)) return dictCache.get(ch);
  const rows = dictStmt.all(ch);
  const seen = new Set();
  const refs = [];
  for (const r of rows) {
    const text = truncateRef(r.definition, 800);
    const key = r.source + '\u0000' + text;
    if (!text || seen.has(key)) continue;
    seen.add(key);
    refs.push({
      source: r.source,
      label: DICT_LABELS[r.source] || r.source,
      pinyin: r.pinyin || '',
      text,
      quality: r.quality || ''
    });
  }
  refs.sort((a, b) =>
    (DICT_PRIORITY[a.source] ?? 99) - (DICT_PRIORITY[b.source] ?? 99));
  dictCache.set(ch, refs);
  return refs;
}

await openDictsDb();
let notes = readNotes();
let prefix = [];
let rows = [];
let backupPath = '';

function parseTsv() {
  const text = fs.readFileSync(TSV, 'utf8');
  const lines = text.split(/\r?\n/);
  prefix = [];
  rows = [];
  let headerSeen = false;
  let lineNo = 0;
  for (const line of lines) {
    lineNo++;
    if (line.startsWith('#')) {
      prefix.push(line);
      continue;
    }
    if (!headerSeen) {
      if (line.startsWith('char\t')) {
        prefix.push(line);
        headerSeen = true;
        continue;
      }
      if (line.trim()) {
        throw new Error(`表头前出现内容（第 ${lineNo} 行）：${line.slice(0, 40)}`);
      }
      continue;
    }
    if (!line.trim()) {
      continue;
    }
    const cols = line.split('\t');
    if (cols.length !== 5) {
      throw new Error(`第 ${lineNo} 行列数 ${cols.length}，应为 5`);
    }
    const [char, pinyin, gloss, reviewedRaw, source] = cols;
    if ([...char].length !== 1) {
      throw new Error(`第 ${lineNo} 行不是单字：${char}`);
    }
    rows.push({
      char, pinyin, gloss,
      reviewed: reviewedRaw === '1',
      source,
      line: lineNo
    });
  }
  if (!headerSeen) {
    throw new Error('找不到 char<TAB>pinyin<TAB>gloss<TAB>reviewed<TAB>source 表头');
  }
}

function rowKey(row) {
  return row.char;
}

function compute() {
  const dup = new Map();
  for (const r of rows) dup.set(r.gloss, (dup.get(r.gloss) || 0) + 1);
  for (const r of rows) {
    const reasons = [];
    if (r.source === 'none' || r.gloss.includes('暂时没有简释')) reasons.push('NO_SOURCE');
    if (r.gloss.includes('繁体') || r.gloss.includes('异体')) reasons.push('TRAD_CLAIM');
    if (/姓氏用字|地名用字|音译用字/.test(r.gloss)) reasons.push('GENERIC');
    if (dup.get(r.gloss) > 1) reasons.push('DUP_GLOSS');
    r.reasons = reasons;
    r.priority = reasons.reduce((sum, x) =>
      sum + ({NO_SOURCE: 5, TRAD_CLAIM: 4, GENERIC: 3, DUP_GLOSS: 2}[x] || 0), 0);
    const n = notes[r.char];
    r.note = n && n.note ? n.note : '';
    r.flagged = !!(n && n.flagged);
    r.unihan = unihan.get(r.char) || '';
    const ref = wordRef.get(r.char) || miniRef.get(r.char);
    r.refPinyin = ref ? ref.pinyin : '';
    r.refText = ref ? ref.text : '';
    r.refSource = ref ? ref.source : '';
    r.refSuggestions = ref ? suggestFromRef(ref.full, r.char) : [];
    r.refSuggest = r.refSuggestions[0] || '';
  }
}

function stats() {
  return {
    total: rows.length,
    reviewed: rows.filter((r) => r.reviewed).length,
    unreviewed: rows.filter((r) => !r.reviewed).length,
    highRisk: rows.filter((r) => r.reasons.length > 0).length,
    noSource: rows.filter((r) => r.reasons.includes('NO_SOURCE')).length,
    trad: rows.filter((r) => r.reasons.includes('TRAD_CLAIM')).length,
    generic: rows.filter((r) => r.reasons.includes('GENERIC')).length,
    dup: rows.filter((r) => r.reasons.includes('DUP_GLOSS')).length,
    flagged: rows.filter((r) => r.flagged).length,
    withRef: rows.filter((r) => r.refText).length,
    withSuggest: rows.filter((r) => r.refSuggest).length,
    withDicts: rows.filter((r) => dictCharSet.has(r.char)).length,
    refCount: rows.filter((r) => r.source === 'ref').length
  };
}

function backupOnce() {
  if (backupPath) return;
  const stamp = new Date().toISOString().replace(/[-:]/g, '').replace(/\..+/, '');
  const backupDir = path.join(ROOT, 'tools/.cache/lexicon');
  fs.mkdirSync(backupDir, { recursive: true });
  backupPath = path.join(backupDir, `${path.basename(TSV)}.bak-${stamp}`);
  fs.copyFileSync(TSV, backupPath);
  console.log(`备份：${backupPath}`);
}

function writeTsv() {
  backupOnce();
  const lines = prefix.slice();
  for (const r of rows) {
    lines.push([r.char, r.pinyin, r.gloss, r.reviewed ? '1' : '0', r.source].join('\t'));
  }
  const tmp = `${TSV}.tmp-${process.pid}`;
  fs.writeFileSync(tmp, lines.join('\n') + '\n');
  fs.renameSync(tmp, TSV);
}

function writeNotes() {
  fs.mkdirSync(path.dirname(NOTES), { recursive: true });
  const tmp = `${NOTES}.tmp-${process.pid}`;
  fs.writeFileSync(tmp, JSON.stringify(notes, null, 2) + '\n');
  fs.renameSync(tmp, NOTES);
}

function json(res, code, data) {
  const body = JSON.stringify(data);
  res.writeHead(code, {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
    'Content-Length': Buffer.byteLength(body)
  });
  res.end(body);
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    let data = '';
    req.on('data', (chunk) => {
      data += chunk;
      if (data.length > 1_000_000) {
        reject(new Error('请求太大'));
        req.destroy();
      }
    });
    req.on('end', () => resolve(data));
    req.on('error', reject);
  });
}

function normalizeGloss(raw) {
  return String(raw ?? '').replace(/[\t\r\n]+/g, ' ').replace(/\s+/g, ' ').trim();
}

function validateUpdate(body) {
  const row = rows.find((r) => r.char === body.char);
  if (!row) return { error: `找不到字：${body.char}` };
  const gloss = normalizeGloss(body.gloss ?? row.gloss);
  const len = [...gloss].length;
  if (len < MIN_GLOSS || len > MAX_GLOSS) {
    return { error: `简释 ${len} 字，应在 ${MIN_GLOSS}–${MAX_GLOSS} 字之间` };
  }
  if (gloss.includes(row.char)) {
    return { error: `简释里不能出现本字「${row.char}」` };
  }
  if (body.reviewed !== undefined && typeof body.reviewed !== 'boolean') {
    return { error: 'reviewed 必须是布尔值' };
  }
  const note = String(body.note ?? '').trim();
  if ([...note].length > 500) {
    return { error: '备注最多 500 字' };
  }
  // 防止直接使用参考原文（可以看、可以当草稿，但必须改写）
  if ((row.refSuggestions || []).includes(gloss)) {
    return { error: '这是参考摘录，请改写成自己的话再保存' };
  }
  const normalize = (x) => String(x || '').replace(/[\s，。；、,.;:：!?！？"'“”‘’（）()【】\[\]]/g, '');
  if ([...gloss].length >= 15 && row.refText && normalize(row.refText).includes(normalize(gloss))) {
    return { error: '简释直接用了参考原文，请改写成自己的话' };
  }
  return { row, gloss, note };
}

parseTsv();
compute();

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
      json(res, 200, { rows, stats: stats() });
      return;
    }
    if (req.method === 'GET' && url.pathname === '/api/ref') {
      const ch = url.searchParams.get('char') || '';
      if ([...ch].length !== 1) {
        json(res, 400, { error: 'char 必须是单个字' });
        return;
      }
      const py = url.searchParams.get('pinyin') || '';
      const all = dictRefs(ch).slice();
      // 同音条目优先，避免多音字把「亨」解释成「煮」
      all.sort((a, b) => {
        const pa = pyMatch(a, py) ? 1 : 0;
        const pb = pyMatch(b, py) ? 1 : 0;
        if (pa !== pb) return pb - pa;
        return (DICT_PRIORITY[a.source] ?? 99) - (DICT_PRIORITY[b.source] ?? 99);
      });
      const refs = all.slice(0, 5);
      let suggestions = [];
      for (const src of ['moe-concised', 'moe-revised', 'xinhua-zi', 'moe-mini']) {
        const item = refs.find((r) => r.source === src && pyMatch(r, py));
        if (item) {
          suggestions = suggestFromRef(item.text, ch);
          if (suggestions.length > 0) break;
        }
      }
      if (suggestions.length === 0) {
        for (const src of ['moe-concised', 'moe-revised', 'xinhua-zi', 'moe-mini']) {
          const item = refs.find((r) => r.source === src);
          if (item) {
            suggestions = suggestFromRef(item.text, ch);
            if (suggestions.length > 0) break;
          }
        }
      }
      json(res, 200, { refs, suggestions });
      return;
    }
    if (req.method === 'GET' && url.pathname === '/api/export') {
      const lines = prefix.slice();
      for (const r of rows) {
        lines.push([r.char, r.pinyin, r.gloss, r.reviewed ? '1' : '0', r.source].join('\t'));
      }
      const body = Buffer.from(lines.join('\n') + '\n', 'utf8');
      res.writeHead(200, {
        'Content-Type': 'text/tab-separated-values; charset=utf-8',
        'Content-Disposition': 'attachment; filename="beyond-level1.tsv"',
        'Content-Length': body.length
      });
      res.end(body);
      return;
    }
    if (req.method === 'POST' && url.pathname === '/api/update') {
      const raw = await readBody(req);
      let body;
      try {
        body = JSON.parse(raw);
      } catch {
        json(res, 400, { error: 'JSON 解析失败' });
        return;
      }
      const result = validateUpdate(body);
      if (result.error) {
        json(res, 400, { error: result.error });
        return;
      }
      const { row, gloss, note } = result;
      const flag = body.flag === true;
      const reviewed = flag ? false : body.reviewed === true;
      row.gloss = gloss;
      row.reviewed = reviewed;
      if (flag || note) {
        notes[row.char] = { note: note || '存疑，待复核。', flagged: flag, updatedAt: new Date().toISOString() };
      } else {
        delete notes[row.char];
      }
      writeTsv();
      writeNotes();
      compute();
      console.log(`${row.char} gloss=${gloss.length}字 reviewed=${reviewed} flag=${flag}`);
      json(res, 200, { ok: true, row, stats: stats() });
      return;
    }
    json(res, 404, { error: 'not found' });
  } catch (err) {
    console.error(err);
    json(res, 500, { error: err.message || '服务器错误' });
  }
});

server.on('error', (err) => {
  if (err.code === 'EADDRINUSE') {
    console.error(`端口 ${PORT} 已被占用；换一个：PORT=8788 node tools/lexicon-review.mjs`);
  } else {
    console.error(err);
  }
  process.exit(1);
});

process.on('SIGINT', () => {
  try { if (dictsDb) dictsDb.close(); } catch {}
  process.exit(0);
});

server.listen(PORT, '127.0.0.1', () => {
  console.log('');
  console.log('字苗 · 简释审核');
  console.log(`  审核表：${path.relative(ROOT, TSV)}`);
  console.log(`  备注：  ${path.relative(ROOT, NOTES)}`);
  console.log(`  打开：  http://127.0.0.1:${PORT}`);
  console.log('');
  console.log(`  共 ${rows.length} 条；已审 ${rows.filter((r) => r.reviewed).length} 条。按 Ctrl+C 停止。`);
});
