#!/usr/bin/env node
// 一级字简释与组词：tools/data/lexicon/level1.tsv → rawfile/lexicon/level1.json
//
// 用法：
//   node tools/build-lexicon.mjs                      正式构建：只收 reviewed=1，必须 3,500 条
//   node tools/build-lexicon.mjs --check              只检查，不写文件
//   node tools/build-lexicon.mjs --allow-unreviewed   预览：未审也收
//   node tools/build-lexicon.mjs --allow-partial      预览：允许不足 3,500 条
//   node tools/build-lexicon.mjs --in ... --out ...   指定输入输出
//   node tools/build-lexicon.mjs --ref <dict.json>    与参考词典做长公共子串检查
//   node tools/build-lexicon.mjs --strict-overlap      连续 8 字以上重合算错误（发布前用）
//
// 产出（数组与 chars 按下标对齐，和 strokes/dict.json 同一套读法）：
//   { version, generated, count, draft, chars, pinyin, glosses, words }
//
// TSV 列：char<TAB>pinyin<TAB>gloss<TAB>words<TAB>reviewed
// 以 # 开头的行是注释；第一行非注释必须是表头。

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { loadReference, matchReference, maxOverlap } from './lib/lexicon-ref.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const DEFAULT_IN = path.join(ROOT, 'tools/data/lexicon/level1.tsv');
const DEFAULT_OUT = path.join(ROOT, 'entry/src/main/resources/rawfile/lexicon/level1.json');
const LEVEL1 = path.join(ROOT, 'tools/data/tghz-level-1.txt');
const META = path.join(ROOT, 'entry/src/main/resources/rawfile/strokes/meta.json');
const TODAY = new Date().toISOString().slice(0, 10);
const HEADER = ['char', 'pinyin', 'gloss', 'words', 'reviewed'];
const MIN_GLOSS = 10;
const MAX_GLOSS = 30;
const MIN_WORDS = 3;
const MAX_WORDS = 4;

function parseArgs(argv) {
  const opts = {
    input: DEFAULT_IN,
    output: DEFAULT_OUT,
    check: false,
    allowUnreviewed: false,
    allowPartial: false,
    ref: process.env.LEXICON_REF || '',
    strictOverlap: false
  };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--check') {
      opts.check = true;
    } else if (a === '--allow-unreviewed') {
      opts.allowUnreviewed = true;
    } else if (a === '--allow-partial') {
      opts.allowPartial = true;
    } else if (a === '--strict-overlap') {
      opts.strictOverlap = true;
    } else if (a === '--ref') {
      const v = argv[++i];
      if (!v) {
        throw new Error('--ref 后面要跟参考词典路径');
      }
      opts.ref = path.resolve(v);
    } else if (a === '--in' || a === '--out') {
      const v = argv[++i];
      if (!v) {
        throw new Error(`${a} 后面要跟路径`);
      }
      if (a === '--in') {
        opts.input = path.resolve(v);
      } else {
        opts.output = path.resolve(v);
      }
    } else if (a === '--help' || a === '-h') {
      console.log(fs.readFileSync(fileURLToPath(import.meta.url), 'utf8').split('\n')
        .filter((l) => l.startsWith('//')).map((l) => l.replace(/^\/\/ ?/, '')).join('\n'));
      process.exit(0);
    } else {
      throw new Error(`不认识的参数：${a}`);
    }
  }
  return opts;
}

function readLevel1() {
  const chars = fs.readFileSync(LEVEL1, 'utf8').split(/\r?\n/).filter(Boolean);
  return new Map(chars.map((c, i) => [c, i]));
}

function readMetaPinyin() {
  const meta = JSON.parse(fs.readFileSync(META, 'utf8'));
  const map = new Map();
  for (let i = 0; i < meta.chars.length; i++) {
    map.set(meta.chars[i], meta.pinyin[i]);
  }
  return map;
}

/**
 * 读并校验 TSV。
 * @returns {{entries: object[], errors: string[], warnings: string[], stats: object}}
 */
export function loadLexicon(input, opts = {}) {
  const level1 = readLevel1();
  const metaPinyin = readMetaPinyin();
  const errors = [];
  const warnings = [];
  const entries = [];
  const seen = new Set();
  let total = 0;
  let reviewed = 0;
  let draft = 0;

  if (!fs.existsSync(input)) {
    return {
      entries: [], errors: [`找不到输入文件：${input}`], warnings: [],
      stats: { total: 0, reviewed: 0, included: 0, draft: 0 }
    };
  }

  const lines = fs.readFileSync(input, 'utf8').split(/\r?\n/);
  let headerSeen = false;

  lines.forEach((line, n) => {
    if (!line.trim() || line.startsWith('#')) {
      return;
    }
    const where = `${path.basename(input)}:${n + 1}`;
    const cols = line.split('\t');
    if (!headerSeen) {
      headerSeen = true;
      if (cols.join('\t') !== HEADER.join('\t')) {
        errors.push(`${where} 表头不对，应为：${HEADER.join('\\t')}`);
      }
      return;
    }
    total++;
    if (cols.length !== HEADER.length) {
      errors.push(`${where} 列数 ${cols.length}，应为 ${HEADER.length}`);
      return;
    }
    const [char, pinyin, gloss, wordsRaw, reviewedRaw] = cols.map((s) => s.trim());

    if ([...char].length !== 1) {
      errors.push(`${where} char 不是单个汉字：${char}`);
      return;
    }
    if (seen.has(char)) {
      errors.push(`${where} 重复的字：${char}`);
      return;
    }
    seen.add(char);
    if (!level1.has(char)) {
      errors.push(`${where} 「${char}」不在一级字表里`);
    }

    const meta = metaPinyin.get(char) || '';
    const metaFirst = meta.split(/\s+/)[0];
    if (metaFirst !== pinyin) {
      errors.push(`${where} 「${char}」读音 ${pinyin} 与字库常用读音 ${meta || '(空)'} 不一致`);
    }

    const glossLen = [...gloss].length;
    if (glossLen < MIN_GLOSS || glossLen > MAX_GLOSS) {
      errors.push(`${where} 「${char}」简释 ${glossLen} 字，应在 ${MIN_GLOSS}–${MAX_GLOSS} 之间`);
    }
    if (gloss.includes(char)) {
      warnings.push(`${where} 「${char}」简释里用了本字：${gloss}`);
    }

    const words = wordsRaw.split('|').map((s) => s.trim()).filter(Boolean);
    if (words.length < MIN_WORDS || words.length > MAX_WORDS) {
      errors.push(`${where} 「${char}」组词 ${words.length} 个，应为 ${MIN_WORDS}–${MAX_WORDS} 个`);
    }
    if (new Set(words).size !== words.length) {
      errors.push(`${where} 「${char}」组词有重复`);
    }
    words.forEach((w) => {
      if (!w.includes(char)) {
        errors.push(`${where} 「${char}」组词「${w}」不含本字`);
      }
      const len = [...w].length;
      if (len < 2 || len > 4) {
        errors.push(`${where} 「${char}」组词「${w}」长度 ${len}，应为 2–4 字`);
      }
    });

    if (reviewedRaw !== '0' && reviewedRaw !== '1') {
      errors.push(`${where} 「${char}」reviewed 只能是 0 或 1`);
      return;
    }
    const isReviewed = reviewedRaw === '1';
    if (isReviewed) {
      reviewed++;
    } else {
      draft++;
      if (!opts.allowUnreviewed) {
        return;
      }
    }
    entries.push({
      char, pinyin, gloss, words,
      reviewed: isReviewed,
      order: level1.has(char) ? level1.get(char) : Number.MAX_SAFE_INTEGER
    });
  });

  if (!headerSeen) {
    errors.push(`${path.basename(input)} 没有表头`);
  }

  // 按一级字表顺序输出；TSV 里写乱了也不影响结果
  entries.sort((a, b) => a.order - b.order);

  // 与参考词典做长公共子串检查：参考数据是 CC BY-ND，只许核对事实，不许改写。
  if (opts.refMap) {
    for (const e of entries) {
      const match = matchReference(opts.refMap, e.char, e.pinyin);
      if (match.all.length === 0) {
        continue;
      }
      const overlap = maxOverlap(e.gloss, match.all);
      const len = [...overlap].length;
      if (len >= 8) {
        const msg = `${path.basename(input)} 「${e.char}」简释与参考释义连续 ${len} 字重合：${overlap}`;
        (opts.strictOverlap ? errors : warnings).push(msg);
      }
    }
  }

  const complete = entries.length === level1.size && entries.every((e) => e.reviewed);
  if (!opts.allowPartial && entries.length !== level1.size) {
    errors.push(`只收到 ${entries.length} 条，一级字表是 ${level1.size} 条（预览请加 --allow-partial）`);
  }
  if (!opts.allowUnreviewed && reviewed !== entries.length) {
    errors.push(`有 ${entries.length - reviewed} 条未审（预览请加 --allow-unreviewed）`);
  }

  return {
    entries,
    errors,
    warnings,
    stats: { total, reviewed, included: entries.length, draft, complete }
  };
}

/** 把条目写成 rawfile 里的 JSON */
export function buildLexicon(entries, output, draft) {
  const payload = {
    version: 1,
    generated: TODAY,
    count: entries.length,
    draft,
    chars: entries.map((e) => e.char),
    pinyin: entries.map((e) => e.pinyin),
    glosses: entries.map((e) => e.gloss),
    words: entries.map((e) => e.words)
  };
  fs.mkdirSync(path.dirname(output), { recursive: true });
  fs.writeFileSync(output, JSON.stringify(payload) + '\n');
  return payload;
}

function main() {
  const opts = parseArgs(process.argv.slice(2));
  if (opts.ref) {
    if (!fs.existsSync(opts.ref)) {
      throw new Error(`找不到参考词典：${opts.ref}`);
    }
    opts.refMap = loadReference(opts.ref);
    console.log(`参考词典：${path.basename(opts.ref)}（长公共子串检查` +
      `${opts.strictOverlap ? '，严格模式' : ''}）`);
  }
  const result = loadLexicon(opts.input, opts);
  const { entries, errors, warnings, stats } = result;

  warnings.forEach((w) => console.warn(`警告 ${w}`));
  if (errors.length > 0) {
    errors.slice(0, 50).forEach((e) => console.error(`错误 ${e}`));
    if (errors.length > 50) {
      console.error(`……还有 ${errors.length - 50} 条错误`);
    }
    console.error(`\n检查未通过：${errors.length} 个错误，${warnings.length} 个警告`);
    process.exit(1);
  }

  const draft = !stats.complete;
  if (opts.check) {
    console.log(`检查通过：${stats.included} 条（已审 ${stats.reviewed}，待审 ${stats.draft}）` +
      `${draft ? '，当前是预览数据' : ''}`);
    return;
  }

  const payload = buildLexicon(entries, opts.output, draft);
  console.log(`写入 ${path.relative(ROOT, opts.output)}：${payload.count} 条` +
    `（已审 ${stats.reviewed}，待审 ${stats.draft}${draft ? '，draft=true' : ''}）`);
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  try {
    main();
  } catch (err) {
    console.error(`构建失败：${err.message}`);
    process.exit(1);
  }
}
