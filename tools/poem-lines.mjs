#!/usr/bin/env node
// 一级字诗句关联：从一年级诵读本 book.json 提取诗句，按字选最多 N 句，
// 生成 rawfile/lexicon/poem-lines.json。
//
// 用法：
//   node tools/poem-lines.mjs --book /path/to/book.json
//   node tools/poem-lines.mjs --book /path/to/book.json --check
//   node tools/poem-lines.mjs --book /path/to/book.json --per-char 2 --out ...
//
// 只取诗句、篇名、作者、朝代；不取校名、卷首语、注释、插图。
// 诗句正文来自一年级诵读目录，以古典诗词为主，也包含教材中的毛泽东诗词。

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const LEVEL1 = path.join(ROOT, 'tools/data/tghz-level-1.txt');
const DEFAULT_OUT = path.join(ROOT, 'entry/src/main/resources/rawfile/lexicon/poem-lines.json');
const TODAY = new Date().toISOString().slice(0, 10);
const MAX_PER_CHAR = 2;
const MIN_CLAUSE_HAN = 3;
const MAX_CLAUSE_HAN = 9;
const MAX_FULL_HAN = 16;
const HAN = /\p{Script=Han}/u;
const LEVEL1_SET = new Set(readLevel1());
// 这两字的简释讲的是轻声/后缀用法，诗句里多是另一读音，先不关联。
const RISK_CHARS = new Set(['了', '子']);
// 保留通行作者/朝代校订，防止旧版 book.json 的上游数据回退。
const AUTHOR_FIXES = new Map([
  ['观沧海', { author: '曹操', dynasty: '汉' }]
]);
const DYNASTY_FIXES = new Map([
  ['木兰诗', '北朝'],
  ['秋浦歌（其十五）', '唐'],
  ['竹里馆', '唐']
]);
// 保留《元日》通行文本校订，防止旧版 book.json 回退到误配篇目。
const POEM_FIXES = new Map([
  ['元日', {
    lines: ['爆竹声中一岁除，春风送暖入屠苏。', '千门万户曈曈日，总把新桃换旧符。']
  }]
]);
// 《画鸭》和毛泽东诗词均正常收录；源数据问题已在 book.json 中修正。

function parseArgs(argv) {
  const opts = {
    book: '',
    out: DEFAULT_OUT,
    tsv: '',
    perChar: MAX_PER_CHAR,
    check: false,
    includeRisk: false
  };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--book') {
      opts.book = path.resolve(argv[++i] || '');
    } else if (a === '--out') {
      opts.out = path.resolve(argv[++i] || '');
    } else if (a === '--tsv') {
      opts.tsv = path.resolve(argv[++i] || '');
    } else if (a === '--per-char') {
      opts.perChar = Number(argv[++i]);
    } else if (a === '--check') {
      opts.check = true;
    } else if (a === '--include-risk') {
      opts.includeRisk = true;
    } else if (a === '--help' || a === '-h') {
      console.log(fs.readFileSync(fileURLToPath(import.meta.url), 'utf8').split('\n')
        .filter((l) => l.startsWith('//')).map((l) => l.replace(/^\/\/ ?/, '')).join('\n'));
      process.exit(0);
    } else {
      throw new Error(`不认识的参数：${a}`);
    }
  }
  if (!opts.book) {
    throw new Error('缺少 --book <一年级诵读本 book.json>');
  }
  if (!Number.isInteger(opts.perChar) || opts.perChar < 1 || opts.perChar > 4) {
    throw new Error('--per-char 必须是 1–4 的整数');
  }
  return opts;
}

function readLevel1() {
  return fs.readFileSync(LEVEL1, 'utf8').split(/\r?\n/)
    .map((s) => s.trim()).filter(Boolean);
}

function hanChars(s) {
  return [...s].filter((c) => HAN.test(c));
}

function hanLength(s) {
  return hanChars(s).length;
}

function normalize(s) {
  return hanChars(s).join('');
}

/** 统一标点：全角化并去掉「？。」这类重复句末标点 */
function cleanText(raw) {
  let s = String(raw || '').trim().replace(/\s+/g, '');
  s = s.replace(/,/g, '，').replace(/;/g, '；').replace(/!/g, '！').replace(/\?/g, '？');
  s = s.replace(/([？！])(?:[。.])+/g, '$1');
  s = s.replace(/。{2,}/g, '。').replace(/，{2,}/g, '，').replace(/；{2,}/g, '；');
  return s;
}

function cleanAuthor(raw, dynasty) {
  const m = /^[（(]([^）)]+)[）)]\s*(.*)$/.exec((raw || '').trim());
  if (m) {
    return { dynasty: m[1].trim(), author: m[2].trim() || '佚名' };
  }
  return { dynasty: (dynasty || '').trim(), author: (raw || '').trim() || '佚名' };
}

function loadBook(file) {
  const book = JSON.parse(fs.readFileSync(file, 'utf8'));
  const chapters = Array.isArray(book.chapters) ? book.chapters : [];
  if (chapters.length === 0) {
    throw new Error('book.json 里没有 chapters');
  }
  const famous = new Set();
  for (const item of book.appendix?.famous_lines || []) {
    if (item && item.quote) {
      famous.add(normalize(item.quote));
    }
  }
  const poems = [];
  const skipped = [];
  chapters.forEach((chapter, chapterIndex) => {
    for (const poem of chapter.poems || []) {
      if (!Array.isArray(poem.lines) || poem.lines.length === 0) {
        continue;
      }
      const ca = cleanAuthor(poem.author, poem.dynasty);
      const title = poem.title || poem.source_title || '';
      const fix = AUTHOR_FIXES.get(title);
      const dynasty = fix ? fix.dynasty
        : (ca.dynasty || poem.dynasty || DYNASTY_FIXES.get(title) || '');
      const poemFix = POEM_FIXES.get(title);
      poems.push({
        poemId: poem.poem_id || '',
        title,
        author: fix ? fix.author : ca.author,
        dynasty,
        chapter: chapter.name || '',
        chapterIndex,
        number: Number(poem.number) || 0,
        lines: (poemFix ? poemFix.lines : poem.lines).map(cleanText)
      });
    }
  });
  if (poems.length === 0) {
    throw new Error('book.json 里没有可用的诗');
  }
  return { famous, poems, skipped };
}

/** 一句诗拆成候选：短句整句用，长句拆成 3–9 字的小句 */
function poemCandidates(poem, famous) {
  const out = [];
  for (const rawLine of poem.lines) {
    const line = String(rawLine || '').trim();
    const lineHan = hanLength(line);
    if (lineHan === 0) {
      continue;
    }
    const famousLine = famous.has(normalize(line));
    const add = (text, textHan, maxHan) => {
      if (textHan < MIN_CLAUSE_HAN || textHan > maxHan) {
        return;
      }
      out.push({
        text,
        textHan,
        line,
        lineHan,
        famous: famousLine || famous.has(normalize(text)),
        poem
      });
    };
    if (lineHan >= 4 && lineHan <= MAX_FULL_HAN) {
      add(line, lineHan, MAX_FULL_HAN);
    } else {
      for (const part of line.split(/[，。；！？、：]/)) {
        const clause = part.trim();
        const h = hanLength(clause);
        if (h > 0) {
          add(clause, h, MAX_CLAUSE_HAN);
        }
      }
    }
  }
  return out;
}

function score(candidate, char) {
  const c = candidate;
  let s = 0;
  if (c.famous) {
    s += 100;
  }
  s += c.poem.chapterIndex === 0 ? 20 : 5;
  s += Math.max(0, 20 - c.poem.number / 10);
  if (c.textHan === 5 || c.textHan === 7) {
    s += 10;
  } else if (c.textHan >= 4 && c.textHan <= 9) {
    s += 5;
  } else {
    s += 2;
  }
  const occurrences = hanChars(c.text).filter((ch) => ch === char).length;
  if (occurrences === 1) {
    s += 5;
  } else if (occurrences === 2) {
    s += 2;
  }
  // 「二月」是月份，不是月亮；字义讲月亮时优先选真正写月的句子
  if (char === '月' && /[一二三四五六七八九十百千万两\d]月/u.test(c.text)) {
    s -= 30;
  }
  if (hanChars(c.text).every((ch) => LEVEL1_SET.has(ch))) {
    s += 8;
  }
  return s;
}

function pickForChar(char, candidates, perChar) {
  const byText = new Map();
  for (const c of candidates) {
    const key = normalize(c.text);
    const old = byText.get(key);
    if (!old || score(c, char) > score(old, char)) {
      byText.set(key, c);
    }
  }
  const sorted = [...byText.values()].sort((a, b) =>
    score(b, char) - score(a, char) ||
    a.poem.number - b.poem.number ||
    a.textHan - b.textHan ||
    a.text.localeCompare(b.text, 'zh'));

  const picked = [];
  const usedPoems = new Set();
  for (const c of sorted) {
    if (picked.length >= perChar) {
      break;
    }
    if (usedPoems.has(c.poem.poemId)) {
      continue;
    }
    usedPoems.add(c.poem.poemId);
    picked.push(c);
  }
  // 只有一首诗可选时，允许再取同一首的另一句
  if (picked.length < perChar) {
    for (const c of sorted) {
      if (picked.length >= perChar) {
        break;
      }
      if (picked.includes(c)) {
        continue;
      }
      picked.push(c);
    }
  }
  return picked;
}

function build(opts) {
  const level1 = readLevel1();
  const { famous, poems, skipped } = loadBook(opts.book);
  const byChar = new Map();
  let rawLines = 0;
  let candidates = 0;
  for (const poem of poems) {
    rawLines += poem.lines.length;
    for (const c of poemCandidates(poem, famous)) {
      candidates++;
      const chars = new Set(hanChars(c.text));
      for (const ch of chars) {
        if (!byChar.has(ch)) {
          byChar.set(ch, []);
        }
        byChar.get(ch).push(c);
      }
    }
  }

  const entries = [];
  for (const char of level1) {
    if (!opts.includeRisk && RISK_CHARS.has(char)) {
      continue;
    }
    const picked = pickForChar(char, byChar.get(char) || [], opts.perChar);
    if (picked.length === 0) {
      continue;
    }
    entries.push({
      char,
      lines: picked.map((c) => ({
        text: c.text,
        title: c.poem.title,
        author: c.poem.author,
        dynasty: c.poem.dynasty,
        poemId: c.poem.poemId
      }))
    });
  }

  const errors = [];
  const seen = new Set();
  for (const e of entries) {
    for (const line of e.lines) {
      if (!normalize(line.text).includes(e.char)) {
        errors.push(`「${e.char}」的诗句不含本字：${line.text}`);
      }
      if (!line.title || !line.author) {
        errors.push(`「${e.char}」的诗句缺篇名或作者：${line.text}`);
      }
      const key = `${e.char}\t${normalize(line.text)}`;
      if (seen.has(key)) {
        errors.push(`「${e.char}」重复诗句：${line.text}`);
      }
      seen.add(key);
    }
  }

  const dist = { 0: 0, 1: 0, '2+': 0 };
  for (const char of level1) {
    const e = entries.find((x) => x.char === char);
    if (!e) {
      dist[0]++;
    } else if (e.lines.length === 1) {
      dist[1]++;
    } else {
      dist['2+']++;
    }
  }
  const first100 = level1.slice(0, 100);
  const missingFirst100 = first100.filter((c) => !entries.some((e) => e.char === c));

  return {
    poems: poems.length,
    rawLines,
    candidates,
    entries,
    errors,
    skipped,
    stats: {
      covered: entries.length,
      total: level1.length,
      first100Covered: first100.length - missingFirst100.length,
      missingFirst100,
      dist
    }
  };
}

function writeOutputs(opts, result) {
  const payload = {
    version: 1,
    generated: TODAY,
    count: result.entries.length,
    chars: result.entries.map((e) => e.char),
    lines: result.entries.map((e) => e.lines)
  };
  fs.mkdirSync(path.dirname(opts.out), { recursive: true });
  fs.writeFileSync(opts.out, `${JSON.stringify(payload)}\n`);

  if (opts.tsv) {
    const lines = ['char\ttext\ttitle\tauthor\tdynasty\tpoemId\treviewed'];
    for (const e of result.entries) {
      for (const line of e.lines) {
        lines.push([e.char, line.text, line.title, line.author, line.dynasty,
          line.poemId, '0'].join('\t'));
      }
    }
    fs.mkdirSync(path.dirname(opts.tsv), { recursive: true });
    fs.writeFileSync(opts.tsv, `${lines.join('\n')}\n`);
  }
}

function main() {
  const opts = parseArgs(process.argv.slice(2));
  if (!fs.existsSync(opts.book)) {
    throw new Error(`找不到 book.json：${opts.book}`);
  }
  const result = build(opts);
  const s = result.stats;
  console.log(`诗 ${result.poems} 首；原句 ${result.rawLines}；候选 ${result.candidates}`);
  if (result.skipped.length > 0) {
    console.log(`排除 ${result.skipped.join('、')}`);
  }
  console.log(`覆盖一级字 ${s.covered}/${s.total}（${(s.covered / s.total * 100).toFixed(1)}%）`);
  console.log(`每字句数：0=${s.dist[0]} 1=${s.dist[1]} 2+=${s.dist['2+']}`);
  console.log(`首批 100 字覆盖 ${s.first100Covered}/100` +
    `${s.missingFirst100.length ? `；缺 ${s.missingFirst100.join('')}` : ''}`);
  if (!opts.includeRisk) {
    console.log(`跳过 ${[...RISK_CHARS].join('')}（诗句读音与简释不一致）`);
  }
  if (result.errors.length > 0) {
    result.errors.slice(0, 20).forEach((e) => console.error(`错误 ${e}`));
    if (result.errors.length > 20) {
      console.error(`……还有 ${result.errors.length - 20} 个错误`);
    }
    throw new Error('诗句校验未通过');
  }
  if (opts.check) {
    console.log('检查通过，未写文件。');
    return;
  }
  writeOutputs(opts, result);
  console.log(`写入 ${path.relative(ROOT, opts.out)}：${result.entries.length} 字`);
  if (opts.tsv) {
    console.log(`写入 ${path.relative(ROOT, opts.tsv)}`);
  }
}

try {
  main();
} catch (err) {
  console.error(`失败：${err.message}`);
  process.exit(1);
}
