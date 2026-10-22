// 简释/组词组批时的参考词典工具。
//
// 参考词典（dict_mini，台湾教育部辞典系）按 CC BY-ND 处理：
//   - 只放在 tools/.cache 或用户指定的仓库外路径，不进仓库、不进安装包；
//   - 只用于核对读音/义项、提取候选词，不复制或改写它的句子；
//   - 简释必须是原创，build-lexicon 会用最长公共子串做重合检查。
//
// jieba 词频词典（MIT）同理，只放在 tools/.cache/py/jieba/dict.txt。
import fs from 'node:fs';

const HAN_RE = /^[㐀-鿿豈-﫿]+$/;
const TONE_MAP = {
  'ā': 'a', 'á': 'a', 'ǎ': 'a', 'à': 'a',
  'ē': 'e', 'é': 'e', 'ě': 'e', 'è': 'e',
  'ī': 'i', 'í': 'i', 'ǐ': 'i', 'ì': 'i',
  'ō': 'o', 'ó': 'o', 'ǒ': 'o', 'ò': 'o',
  'ū': 'u', 'ú': 'u', 'ǔ': 'u', 'ù': 'u',
  'ǖ': 'v', 'ǘ': 'v', 'ǚ': 'v', 'ǜ': 'v', 'ü': 'v',
  'ń': 'n', 'ň': 'n', 'ǹ': 'n', 'ḿ': 'm'
};

/** 去声调，ü/ǖ 等统一记作 v（lǜ 与 lù 不能混） */
export function stripTone(pinyin) {
  let out = '';
  for (const ch of pinyin || '') {
    out += TONE_MAP[ch] || ch;
  }
  return out;
}

/** 读参考词典，返回 char → [{pinyin, gloss, radical}] */
export function loadReference(file) {
  const raw = JSON.parse(fs.readFileSync(file, 'utf8'));
  if (!Array.isArray(raw)) {
    throw new Error(`参考词典不是数组：${file}`);
  }
  const map = new Map();
  for (const e of raw) {
    const char = e['单字'];
    if (!char) {
      continue;
    }
    if (!map.has(char)) {
      map.set(char, []);
    }
    map.get(char).push({
      pinyin: e['拼音'] || '',
      gloss: e['解释'] || '',
      radical: e['部首'] || ''
    });
  }
  return map;
}

/**
 * 找到与 meta 首读音对应的参考义项。
 * exact=true 表示读音完全一致；toneOnly=true 表示只差声调。
 */
export function matchReference(map, char, pinyin) {
  const all = map.get(char) || [];
  const exact = all.filter((e) => e.pinyin === pinyin);
  if (exact.length > 0) {
    return { all, selected: exact, exact: true, toneOnly: false };
  }
  const base = stripTone(pinyin);
  const tone = all.filter((e) => stripTone(e.pinyin) === base);
  if (tone.length > 0) {
    return { all, selected: tone, exact: false, toneOnly: true };
  }
  return { all, selected: [], exact: false, toneOnly: false };
}

/** 参考释义里的例句词，如「漂浮」 */
export function exampleWords(gloss) {
  const words = [];
  const re = /「([^」]+)」/g;
  let m;
  while ((m = re.exec(gloss)) !== null) {
    const w = m[1].trim();
    if (w.length >= 2 && w.length <= 4 && HAN_RE.test(w)) {
      words.push(w);
    }
  }
  return words;
}

/** 两个字符串的最长公共子串（只比较汉字） */
export function longestCommonSubstring(a, b) {
  const x = [...(a || '').replace(/[^㐀-鿿]/g, '')];
  const y = [...(b || '').replace(/[^㐀-鿿]/g, '')];
  if (x.length === 0 || y.length === 0) {
    return '';
  }
  let prev = new Int32Array(y.length + 1);
  let curr = new Int32Array(y.length + 1);
  let max = 0;
  let end = 0;
  for (let i = 1; i <= x.length; i++) {
    for (let j = 1; j <= y.length; j++) {
      if (x[i - 1] === y[j - 1]) {
        curr[j] = prev[j - 1] + 1;
        if (curr[j] > max) {
          max = curr[j];
          end = i;
        }
      } else {
        curr[j] = 0;
      }
    }
    const tmp = prev;
    prev = curr;
    curr = tmp;
    curr.fill(0);
  }
  return x.slice(end - max, end).join('');
}

/** 与任一条参考释义的最大重合 */
export function maxOverlap(gloss, refEntries) {
  let best = '';
  for (const e of refEntries) {
    const s = longestCommonSubstring(gloss, e.gloss);
    if (s.length > best.length) {
      best = s;
    }
  }
  return best;
}

const EXCLUDE_TAGS = new Set(['nr', 'ns', 'nt', 'nz', 'PER', 'LOC', 'ORG', 'x', 'eng']);

/**
 * 从 jieba 词频词典里取出包含这些字的 2–4 字词，按字分组。
 * 4 字词只保留非成语/非惯用语（i/l 标签）。
 */
export function loadJiebaCandidates(chars, file) {
  const want = new Set(chars);
  const out = new Map();
  if (!fs.existsSync(file)) {
    return out;
  }
  const text = fs.readFileSync(file, 'utf8');
  for (const line of text.split('\n')) {
    const cols = line.trim().split(/\s+/);
    if (cols.length < 2) {
      continue;
    }
    const word = cols[0];
    const freq = Number(cols[1]) || 0;
    const tag = cols[2] || '';
    const len = [...word].length;
    if (len < 2 || len > 4 || !HAN_RE.test(word) || EXCLUDE_TAGS.has(tag)) {
      continue;
    }
    if (len === 4 && (tag === 'i' || tag === 'l')) {
      continue;
    }
    const seen = new Set();
    for (const c of word) {
      if (!want.has(c) || seen.has(c)) {
        continue;
      }
      seen.add(c);
      if (!out.has(c)) {
        out.set(c, []);
      }
      out.get(c).push({ word, freq, tag });
    }
  }
  for (const list of out.values()) {
    list.sort((a, b) => b.freq - a.freq);
  }
  return out;
}

/**
 * 候选词排序：参考例句里出现过的词加权；2–3 字优先，不够再补 4 字。
 * 返回 [{word, freq, refCount, score}]
 */
export function rankCandidates(char, refEntries, jiebaList, limit = 12) {
  const map = new Map();
  const add = (word, refCount, freq) => {
    const len = [...word].length;
    if (len < 2 || len > 4 || !word.includes(char)) {
      return;
    }
    const cur = map.get(word) || { word, freq: 0, refCount: 0 };
    cur.refCount += refCount;
    cur.freq = Math.max(cur.freq, freq);
    map.set(word, cur);
  };
  for (const e of refEntries) {
    for (const w of exampleWords(e.gloss)) {
      add(w, 1, 0);
    }
  }
  for (const e of jiebaList || []) {
    add(e.word, 0, e.freq);
  }
  const rows = [...map.values()].map((r) => ({
    ...r,
    score: r.freq * (r.refCount > 0 ? 2 : 1)
  }));
  rows.sort((a, b) => b.score - a.score || b.refCount - a.refCount || a.word.localeCompare(b.word));
  const short = rows.filter((r) => [...r.word].length <= 3);
  const long = rows.filter((r) => [...r.word].length === 4);
  return (short.length >= limit ? short : short.concat(long)).slice(0, limit);
}

/** 稳定哈希，用来做每批固定 20% 抽检 */
export function stableHash(text) {
  let h = 0x811c9dc5;
  for (const ch of text) {
    h ^= ch.codePointAt(0);
    h = Math.imul(h, 0x01000193) >>> 0;
  }
  return h;
}

/** 把参考释义压成一行，便于放进 TSV */
export function oneLine(gloss, max = 260) {
  const s = (gloss || '').replace(/\s+/g, ' ').trim();
  return s.length > max ? `${s.slice(0, max)}…` : s;
}
