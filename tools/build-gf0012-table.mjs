#!/usr/bin/env node
// GF 0012 附录 A 原始 OCR → tools/data/radicals/gf0012.tsv
//
// 输入：
//   tools/.cache/gf0012/raw/cells.jsonl     逐格 OCR（tools/ocr/gf0012_extract.py 产出）
//   tools/data/radicals/gf0011-groups.json  201 主部首 + 附形归一化
//   字库里的字（entry/src/main/resources/rawfile/strokes/dict.json /
//   meta.json）用于确定基本区字表、旧部首和规范级别
//
// 输出（全部在 tools/data/radicals/）：
//   gf0012.tsv             最终归部表（基础区 20,902 字）
//   gf0012-ocr.tsv         归一化后的逐格 OCR 中间数据（保留，方便复核/重跑）
//   gf0012-diff.md         与旧康熙部的差异报告
//   gf0012-form-review.tsv 归部变化、需要人工确认「显示附形」的字
//   gf0012-provenance.json 来源、校验和、统计
//
// 用法：
//   node tools/build-gf0012-table.mjs
//   node tools/build-gf0012-table.mjs --allow-partial   # OCR 还没跑完时先看统计

import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const CACHE = path.join(ROOT, 'tools/.cache/gf0012');
const RAW = path.join(CACHE, 'raw/cells.jsonl');
const OUT_DIR = path.join(ROOT, 'tools/data/radicals');
const DICT = path.join(ROOT, 'entry/src/main/resources/rawfile/strokes/dict.json');
const META = path.join(ROOT, 'entry/src/main/resources/rawfile/strokes/meta.json');
const GROUPS = path.join(OUT_DIR, 'gf0011-groups.json');
const PDF = path.join(CACHE, 'source/gf0012.pdf');
const G11JSON = path.join(ROOT, 'tools/.cache/gf0011/source/radicals.json');
const FORM_OVERRIDES = path.join(OUT_DIR, 'gf0012-form-overrides.tsv');
const MANUAL = path.join(OUT_DIR, 'gf0012-manual.tsv');
const MAIN_TABLE = path.join(OUT_DIR, 'gf0012-main.tsv');
const VL_PROPOSAL = path.join(OUT_DIR, 'gf0012-vl-proposal.tsv');
const VL_APPROVED = path.join(OUT_DIR, 'gf0012-vl-approved.tsv');
const PROXY = path.join(CACHE, 'proxy-votes.json');
const log = (m) => console.log(`[gf0012] ${m}`);

const args = process.argv.slice(2);
const allowPartial = args.includes('--allow-partial');
const allowMissingDefault = args.includes('--allow-missing-default');

function sha256(file) {
  if (!fs.existsSync(file)) return '';
  return crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');
}

function isBasic(ch) {
  if (!ch) return false;
  const cp = ch.codePointAt(0);
  return cp >= 0x4e00 && cp <= 0x9fa5;
}

const groups = JSON.parse(fs.readFileSync(GROUPS, 'utf8'));
const formToMain = new Map(Object.entries(groups.formToMain));
const mainSet = new Set(groups.main.map((x) => x.radical));

// OCR 里清楚、但不在 GF 0011 对照表里的误识。只收「看到这个基本可以确定」的，
// 模糊的（月/肉、阝/阜邑、口/囗）不猜，留给人工复核。
const OCR_FIX = {
  E: '匚', e: '匚', 二: '一', 亅: '丨', 丷: '八', 乙: '乛', 乚: '乛',
  幺: '么', 匸: '匚', 夊: '夂', 孑: '子', 川: '巛', 炏: '火',
  訁: '言', 釒: '金', 靑: '青', 黃: '黄', 龶: '青', 系: '糸', 糹: '糸',
  运: '辶', 达: '辶', 连: '辶', 迪: '辶', 速: '辶', 通: '辶', 还: '辶',
  进: '辶', 过: '辶', 道: '辶', 边: '辶', 这: '辶', 之: '辶', 廷: '廴', 建: '廴',
  欠: '车', 尤: '尢', 网: '罒', 罓: '罒', 西: '覀', 襾: '覀', 玉: '王',
  士: '土', 亻: '人', 氵: '水', 扌: '手', 忄: '心', 灬: '火', 礻: '示',
  衤: '衣', 牜: '牛', 犭: '犬', 耂: '老', 罒: '罒', 钅: '金', 讠: '言',
  饣: '食', 飠: '食', 纟: '糸', 糹: '糸', 镸: '长', 長: '长',
  // 附录 A 里字形相近、OCR 经常读错的部首
  '#': '艹', 廿: '艹', 行: '彳', 勺: '勹', 疗: '疒', 乡: '彡',
  公: '八', 岳: '山', 灭: '火', 开: '廾', 印: '卩', 卅: '十',
  采: '釆', 卫: '卩', 没: '水', m: '门', 草: '艹', 正: '止',
  六: '亠', 岁: '山', 中: '丨', 三: '一', 下: '一', J: '丨', I: '丨',
};
const OCR_MULTI = {
  田: '田', 由: '田', 甲: '田', 申: '田',
};

function normalizeRadical(raw) {
  let s = (raw || '').replace(/[\s（）()〈〉【】〔〕]/g, '');
  if (!s) return { form: '', main: '', why: 'empty' };
  if (s.length > 1) s = s[0]; // 部首只取第一个字
  let cur = s;
  for (let i = 0; i < 3; i++) {
    if (formToMain.has(cur)) return { form: cur, main: formToMain.get(cur), why: 'form' };
    if (mainSet.has(cur)) return { form: cur, main: cur, why: 'main' };
    const fix = OCR_FIX[cur];
    if (fix === undefined) break;
    cur = fix;
  }
  if (formToMain.has(cur)) return { form: cur, main: formToMain.get(cur), why: 'fixed' };
  if (mainSet.has(cur)) return { form: cur, main: cur, why: 'fixed-main' };
  return { form: s, main: '', why: 'unknown' };
}

const dict = JSON.parse(fs.readFileSync(DICT, 'utf8'));
const meta = JSON.parse(fs.readFileSync(META, 'utf8'));
const metaRadical = new Map();
for (let i = 0; i < meta.chars.length; i++) metaRadical.set(meta.chars[i], meta.radicals[i]);
const oldRadical = new Map();
const tghzLevel = new Map();
const basicChars = [];
for (let i = 0; i < dict.chars.length; i++) {
  const ch = dict.chars[i];
  if (!isBasic(ch)) continue;
  basicChars.push(ch);
  oldRadical.set(ch, metaRadical.get(ch) ?? dict.radicals[i]);
  const lv = dict.tghz && i < dict.tghz.length ? dict.tghz[i] : '0';
  tghzLevel.set(ch, lv);
}
const basicSet = new Set(basicChars);
const strokeCount = new Map();
for (let i = 0; i < dict.chars.length; i++) {
  strokeCount.set(dict.chars[i], dict.strokeCounts[i]);
}
log(`基本区 ${basicChars.length} 字，旧部首 ${new Set(oldRadical.values()).size} 种`);

let cells = [];
if (fs.existsSync(RAW)) {
  cells = fs.readFileSync(RAW, 'utf8').trim().split('\n').filter(Boolean).map(JSON.parse);
} else {
  // OCR 被中断时也能先看统计：直接拼 raw/pages/*.jsonl
  const dir = path.join(CACHE, 'raw/pages');
  if (!fs.existsSync(dir)) {
    console.error(`找不到 ${path.relative(ROOT, RAW)}；先运行 tools/ocr/gf0012_extract.py`);
    process.exit(1);
  }
  for (const f of fs.readdirSync(dir).filter((x) => x.endsWith('.jsonl')).sort()) {
    const lines = fs.readFileSync(path.join(dir, f), 'utf8').trim().split('\n').filter(Boolean);
    for (const line of lines) cells.push(JSON.parse(line));
  }
  log(`没有合并文件，先读 ${fs.readdirSync(dir).filter((x) => x.endsWith('.jsonl')).length} 个分页 JSONL`);
}
log(`原始格子 ${cells.length} 个`);

/** 中文数字 → 笔画数（一…十、十一、二十、二十以上） */
function cnStroke(s) {
  const m = /^([一二三四五六七八九十]+)画/.exec(s || '');
  if (!m) return 0;
  const t = m[1];
  if (t === '十') return 10;
  if (t.includes('十')) {
    const [a, b] = t.split('十');
    return (a ? '一二三四五六七八九'.indexOf(a) + 1 : 1) * 10 +
      (b ? '一二三四五六七八九'.indexOf(b) + 1 : 0);
  }
  const i = '一二三四五六七八九'.indexOf(t);
  return i >= 0 ? i + 1 : 0;
}

// 每页可接受的笔画范围：附录 A 的页内笔画标题可能只标第一段，
// 所以用 min/max 再放宽 2 画；只用来抓「4 画页里冒出 7 画字」这类硬错误。
const byPage = new Map();
for (const c of cells) {
  if (!byPage.has(c.page)) byPage.set(c.page, []);
  byPage.get(c.page).push(c);
}
const pageStrokeRange = new Map();
let lastRange = null;
for (const page of [...byPage.keys()].sort((a, b) => a - b)) {
  const nums = byPage.get(page)
    .filter((c) => c.kind === 'heading')
    .map((c) => cnStroke(c.text))
    .filter((n) => n > 0);
  let range = nums.length > 0 ? { min: Math.min(...nums), max: Math.max(...nums) } : lastRange;
  pageStrokeRange.set(page, range);
  if (range) lastRange = range;
}

// 逐格归一化
const normalized = [];
let badChar = 0;
let unknownRad = 0;
let noRad = 0;
for (const c of cells) {
  if (c.kind !== 'entry' && c.kind !== 'partial') continue;
  if (!isBasic(c.char)) { badChar++; continue; }
  const rad = normalizeRadical(c.radical);
  const range = pageStrokeRange.get(c.page);
  const sc = strokeCount.get(c.char) ?? 0;
  const strokeOk = !range || sc <= 0 ? true : (sc >= range.min - 2 && sc <= range.max + 2);
  if (!rad.main) {
    if (rad.why === 'empty') noRad++; else unknownRad++;
    normalized.push({
      char: c.char, rawRadical: c.radical ?? '', main: '', form: rad.form,
      page: c.page, row: c.row, col: c.col, score: c.score ?? 0,
      recovered: c.recovered ? 1 : 0, why: rad.why, strokeOk,
    });
    continue;
  }
  normalized.push({
    char: c.char, rawRadical: c.radical ?? '', main: rad.main, form: rad.form,
    page: c.page, row: c.row, col: c.col, score: c.score ?? 0,
    recovered: c.recovered ? 1 : 0, why: rad.why, strokeOk,
  });
}

// 第二遍补救：整格没配成对，但逐格 OCR 至少认出了左边的字或右边的部首。
// 只认 charText，不拿 c.text 猜——否则「（老）」会把部首当成字。
let recovered2 = 0;
for (const c of cells) {
  if (c.kind === 'entry' || c.kind === 'partial') continue;
  const charText = c.charText ?? '';
  let ch = '';
  for (const x of charText) {
    const cp = x.codePointAt(0);
    if (cp >= 0x4e00 && cp <= 0x9fa5) {
      ch = x;
      break;
    }
  }
  if (!ch || !basicSet.has(ch)) continue;
  const rad = normalizeRadical(c.radicalText ?? '');
  if (!rad.main) continue;
  const range = pageStrokeRange.get(c.page);
  const sc = strokeCount.get(ch) ?? 0;
  const strokeOk = !range || sc <= 0 ? true : (sc >= range.min - 2 && sc <= range.max + 2);
  normalized.push({
    char: ch, rawRadical: c.radicalText ?? '', main: rad.main, form: rad.form,
    page: c.page, row: c.row, col: c.col, score: c.score ?? 0,
    recovered: 1, why: 'recover2', strokeOk,
  });
  recovered2++;
}
if (recovered2 > 0) log(`第二遍补救 ${recovered2} 格`);

// 同一个字可能出现多格（OCR 误识、跨页重复）。按可信度选一个：
// 有部首 > 无部首；未恢复 > 恢复；score 高 > 低。
const rank = (e) => (e.main ? 4 : 0) + (e.recovered ? 0 : 2) + (e.score || 0);

// 可选交叉校验：汉典系 / cnchar 两个现代数据源。只用来给复核排优先级，
// 不参与最终归部（它们的彬=彡、赣=贝，与 GF 0012 的彬=木、赣=音相反）。
let proxy = {};
if (fs.existsSync(PROXY)) {
  proxy = JSON.parse(fs.readFileSync(PROXY, 'utf8'));
  log(`代理交叉校验 ${Object.keys(proxy).length} 字`);
}
const allByChar = new Map();
for (const e of normalized) {
  const list = allByChar.get(e.char);
  if (list === undefined) allByChar.set(e.char, [e]);
  else list.push(e);
}
const byChar = new Map();
for (const [ch, list] of allByChar) {
  // 同一个字在附录里只应出现一次；多出来的格子是 OCR 误识。
  // 先按「主部首票数」选，票数相同再按单格可信度 rank。
  const valid = list.filter((e) => e.main && e.strokeOk !== false);
  const votes = new Map();
  for (const e of valid) votes.set(e.main, (votes.get(e.main) ?? 0) + 1);
  let best = null;
  if (valid.length > 0) {
    let bestMain = '';
    let bestVotes = -1;
    for (const [main, n] of votes) {
      if (n > bestVotes) {
        bestMain = main;
        bestVotes = n;
      }
    }
    for (const e of valid) {
      if (e.main === bestMain && (best === null || rank(e) > rank(best))) best = e;
    }
    best.voteCount = bestVotes;
  } else {
    for (const e of list) if (best === null || rank(e) > rank(best)) best = e;
  }
  const mains = [...new Set(list.filter((e) => e.main).map((e) => e.main))];
  best.conflict = mains.length > 1;
  best.variantCount = list.length;
  const pv = proxy[ch];
  best.proxyMain = pv?.agreed ?? '';
  best.proxyMismatch = best.proxyMain !== '' && best.main !== best.proxyMain;
  byChar.set(ch, best);
}
// 正文归部表（PDF 6–126）按版面归部，比附录 A 的单格 OCR 可靠得多。
// 只吸收 high/medium；low 的格子退回附录/旧部首，不写进发布数据。
let mainTable = new Map();
if (fs.existsSync(MAIN_TABLE)) {
  for (const line of fs.readFileSync(MAIN_TABLE, 'utf8').split('\n')) {
    if (!line || line.startsWith('char\t')) continue;
    const p = line.split('\t');
    if (p.length < 7 || !p[0] || !p[1]) continue;
    if (!['high', 'medium'].includes(p[6])) continue;
    if (!basicSet.has(p[0])) continue;
    mainTable.set(p[0], { main: p[1], page: p[2], score: p[4], margin: p[5], confidence: p[6] });
  }
  log(`正文归部表高/中置信 ${mainTable.size} 字`);
}
let mainVsAppendix = 0;
for (const [ch, mt] of mainTable) {
  const e = byChar.get(ch);
  if (e) {
    if (e.main && e.main !== mt.main) mainVsAppendix++;
    e.main = mt.main;
    e.page = mt.page;
    e.mainSource = 'main';
    e.mainConfidence = mt.confidence;
    e.mainScore = mt.score;
    e.mainMargin = mt.margin;
    e.proxyMismatch = false;
  } else {
    byChar.set(ch, {
      char: ch, rawRadical: mt.main, main: mt.main, form: mt.main,
      page: mt.page, row: '', col: '', score: Number(mt.score) || 0,
      recovered: 0, why: 'main-table', strokeOk: true,
      conflict: false, variantCount: 1, proxyMain: '', proxyMismatch: false,
      mainSource: 'main', mainConfidence: mt.confidence,
      mainScore: mt.score, mainMargin: mt.margin,
    });
  }
}

const selected = [...byChar.values()];
const conflicts = [];
for (const [ch, list] of allByChar) {
  const mains = [...new Set(list.filter((e) => e.main).map((e) => e.main))];
  if (mains.length > 1) conflicts.push({ char: ch, mains, variants: list });
}

// 输出最终表。form 先取旧写法（如果能归到新主部首），否则退回主部首；
// 归部变化的字单独出一张 form-review 表，人工确认 兔→⺈ 这类附形。
function oldMainOf(ch) {
  const old = oldRadical.get(ch) || '';
  const r = normalizeRadical(old);
  return { oldForm: old, oldMain: r.main || old, r };
}

/** 人工确认的显示附形：归部变了、但字里实际出现的不是主部首本身（兔→⺈） */
const formOverrides = new Map();
if (fs.existsSync(FORM_OVERRIDES)) {
  for (const line of fs.readFileSync(FORM_OVERRIDES, 'utf8').split('\n')) {
    if (!line || line.startsWith('#')) continue;
    const [ch, form] = line.split('\t');
    if (ch && form && ch !== 'char') formOverrides.set(ch, form);
  }
  log(`显示附形人工覆盖 ${formOverrides.size} 条`);
}

/** 人工核定的整条记录：char<TAB>main<TAB>form<TAB>note；优先级最高 */
const manual = new Map();
if (fs.existsSync(MANUAL)) {
  for (const line of fs.readFileSync(MANUAL, 'utf8').split('\n')) {
    if (!line || line.startsWith('#')) continue;
    const cols = line.split('\t');
    if (cols[0] === 'char' || cols.length < 3 || !cols[0] || !cols[1] || !cols[2]) continue;
    manual.set(cols[0], { main: cols[1], form: cols[2], note: cols[3] ?? '' });
  }
  log(`人工核定记录 ${manual.size} 条`);
}

/** Qwen-VL 附录定位 + 小候选提案：优先级仅次于人工，覆盖正文表/附录结论 */
const vlProposal = new Map();
if (fs.existsSync(VL_PROPOSAL)) {
  for (const line of fs.readFileSync(VL_PROPOSAL, 'utf8').split('\n')) {
    if (!line || line.startsWith('char\t') || line.startsWith('#')) continue;
    const p = line.split('\t');
    if (p.length < 18 || !p[0] || !p[1] || !p[2]) continue;
    if (!['vl-high', 'vl-medium'].includes(p[17])) continue;
    if (!mainSet.has(p[1])) continue;
    const fm = formToMain.get(p[2]);
    if (fm !== p[1] && p[2] !== p[1]) continue;
    vlProposal.set(p[0], {
      main: p[1], form: p[2], page: p[3], confidence: p[17],
    });
  }
  log(`VL 提案 ${vlProposal.size} 条（vl-high/vl-medium）`);
}
/** 复核图人工同意的条目：char main form page row col oldMain reason note */
let approvedCount = 0;
if (fs.existsSync(VL_APPROVED)) {
  for (const line of fs.readFileSync(VL_APPROVED, 'utf8').split('\n')) {
    if (!line || line.startsWith('char\t')) continue;
    const p = line.split('\t');
    if (p.length < 4 || !p[0] || !p[1] || !p[2]) continue;
    if (!mainSet.has(p[1])) continue;
    const fm = formToMain.get(p[2]);
    if (fm !== p[1] && p[2] !== p[1]) continue;
    vlProposal.set(p[0], {
      main: p[1], form: p[2], page: p[3], confidence: 'vl-high',
    });
    approvedCount++;
  }
  log(`复核图批准 ${approvedCount} 条（vl-high）`);
}
for (const [ch, v] of vlProposal) {
  byChar.set(ch, {
    char: ch, rawRadical: v.form, main: v.main, form: v.form,
    page: v.page, row: '', col: '', score: 0, recovered: 0,
    why: 'vl-proposal', strokeOk: true, conflict: false,
    variantCount: 1, proxyMain: '', proxyMismatch: false,
    mainSource: 'vl', vlConfidence: v.confidence,
  });
}

const covered = basicChars.filter((ch) => manual.has(ch) || (byChar.get(ch)?.main ?? '') !== '');
const missing = basicChars.filter((ch) => !byChar.has(ch) && !manual.has(ch));
const missingMain = basicChars.filter((ch) => {
  const e = byChar.get(ch);
  return !manual.has(ch) && (!e || !e.main);
});
// 默认字库（有分笔的 9,574 字）是这次必须校验到底的范围；扩展基本区允许先缺。
const defaultSet = new Set(meta.chars);
// 默认字库里所有「还没有主部首」的字：包括完全没抓到的，也包括只抓到字/部一边的
const missingDefault = basicChars.filter((ch) =>
  defaultSet.has(ch) && !manual.has(ch) && (byChar.get(ch)?.main ?? '') === '');
log(`归部成功 ${covered.length} / ${basicChars.length}；缺字 ${missing.length}；` +
  `有字无部 ${missingMain.length}；默认 9,574 字缺 ${missingDefault.length}；` +
  `无法归一部首 ${unknownRad}；空格/无部首 ${noRad}；` +
  `非基本区字 ${badChar}；同字多部冲突 ${conflicts.length}`);

const rows = [];
const formReview = [];
for (const ch of basicChars) {
  const e = byChar.get(ch);
  const m = manual.get(ch);
  const v = vlProposal.get(ch);
  const { oldForm, oldMain } = oldMainOf(ch);
  const newMain = m?.main || v?.main || e?.main || '';
  let newForm = m?.form || v?.form ||
    ((e?.main && formToMain.get(oldForm) === e.main) ? oldForm : (newMain || oldForm));
  // 肉月旁：附录 A 印「月」，字里实际是 ⺼；保留 ⺼ 做显示附形。
  if (m === undefined && v === undefined && oldForm === '⺼' && newMain === '月') {
    newForm = '⺼';
  }
  // 左/右耳旁：附录 A 分「阜/邑」，字里都是 阝。
  if (m === undefined && v === undefined && oldForm === '阝' &&
      (newMain === '邑' || newMain === '阜')) {
    newForm = '阝';
  }
  if (m !== undefined && formToMain.get(m.form) !== m.main) {
    log(`人工记录附形与归部不符：「${ch}」${m.form} 不属 ${m.main}`);
  }
  const override = formOverrides.get(ch);
  if (m === undefined && v === undefined && override !== undefined && e?.main) {
    if (formToMain.get(override) !== e.main) {
      log(`附形覆盖与归部不符：「${ch}」${override} 不属 ${e.main}，忽略`);
    } else {
      newForm = override;
    }
  }
  // 肉月旁是系统性的 肉→月，附录 A 印「月」；不按单字 conflict 处理。
  const meatMoon = e !== undefined && newMain === '月' && oldForm === '⺼' &&
    (e.rawRadical === '月' || e.rawRadical === '⺼');
  // 左/右耳旁：旧数据统一是 阝，附录 A 分「阜/邑」；这是系统性归部，不是 OCR 噪声。
  const earRadical = e !== undefined && oldForm === '阝' &&
    (newMain === '邑' || newMain === '阜') &&
    (e.rawRadical === '邑' || e.rawRadical === '阜');
  const changed = oldMain !== newMain;
  rows.push({
    char: ch,
    main: newMain,
    form: newForm,
    page: v?.page || e?.page || '',
    confidence: m !== undefined
      ? 'verified'
      : (v !== undefined
          ? v.confidence
          : (e?.mainSource === 'main'
              ? `main-${e.mainConfidence}`
              : ((meatMoon || earRadical)
                  ? 'high'
                  : (e
                      ? (e.proxyMismatch
                          ? 'proxymismatch'
                          : (e.conflict
                              ? 'conflict'
                              : (!e.strokeOk
                                  ? 'strokemismatch'
                                  : ((e.recovered || (e.score || 0) < 0.8) ? 'medium' : 'high'))))
                      : 'missing')))),
    oldRadical: oldForm,
    oldMain,
    changed: changed ? 1 : 0,
    tghz: tghzLevel.get(ch) || '0',
    proxyMain: e?.proxyMain ?? '',
  });
  if (changed) {
    formReview.push({
      char: ch, oldForm, oldMain, newMain,
      suggestedForm: newForm,
      page: e?.page ?? '',
      note: m !== undefined ? '人工' : (e ? '' : 'OCR 缺字'),
    });
  }
}

// 排序：Unicode 码点
rows.sort((a, b) => a.char.codePointAt(0) - b.char.codePointAt(0));
formReview.sort((a, b) => a.char.codePointAt(0) - b.char.codePointAt(0));

const tsv = (arr) => arr.map((r) => Object.values(r).join('\t')).join('\n') + '\n';
fs.mkdirSync(OUT_DIR, { recursive: true });
fs.writeFileSync(path.join(OUT_DIR, 'gf0012.tsv'),
  'char\tmain\tform\tpage\tconfidence\toldRadical\toldMain\tchanged\tproxyMain\n' +
  tsv(rows.map((r) => ({
    char: r.char, main: r.main, form: r.form, page: r.page,
    confidence: r.confidence, oldRadical: r.oldRadical, oldMain: r.oldMain,
    changed: r.changed, proxyMain: r.proxyMain,
  }))));
fs.writeFileSync(path.join(OUT_DIR, 'gf0012-form-review.tsv'),
  'char\toldForm\toldMain\tnewMain\tsuggestedForm\tpage\tnote\n' + tsv(formReview));

// 默认 9,574 字里需要人眼看的：归部变了，或 OCR 不是 high
const defaultReview = rows
  .filter((r) => defaultSet.has(r.char) && r.main !== '' &&
    (r.confidence !== 'high' || r.changed === 1))
  .map((r) => {
    const e = byChar.get(r.char);
    return {
      char: r.char,
      oldRadical: r.oldRadical,
      oldMain: r.oldMain,
      newMain: r.main,
      newForm: r.form,
      confidence: r.confidence,
      page: r.page,
      row: e?.row ?? '',
      col: e?.col ?? '',
      raw: e?.rawRadical ?? '',
      score: e?.score ?? '',
      recovered: e?.recovered ? 1 : 0,
      tghz: r.tghz,
      proxyMain: r.proxyMain,
    };
  });
fs.writeFileSync(path.join(OUT_DIR, 'gf0012-default-review.tsv'),
  'char\toldRadical\toldMain\tnewMain\tnewForm\tconfidence\tpage\trow\tcol\traw\tscore\trecovered\ttghz\tproxyMain\n' +
  tsv(defaultReview));

// OCR 没抓到的默认字：按旧部和笔画列出来，人工核对 PDF 后填 gf0012-manual.tsv
const missingDefaultRows = missingDefault.map((ch) => {
  const { oldForm, oldMain } = oldMainOf(ch);
  const e = byChar.get(ch);
  return {
    char: ch,
    oldRadical: oldForm,
    oldMain,
    strokeCount: strokeCount.get(ch) ?? 0,
    tghz: tghzLevel.get(ch) || '0',
    page: e?.page ?? '',
    row: e?.row ?? '',
    col: e?.col ?? '',
    raw: e?.rawRadical ?? '',
    score: e?.score ?? '',
  };
});
fs.writeFileSync(path.join(OUT_DIR, 'gf0012-missing-default.tsv'),
  'char\toldRadical\toldMain\tstrokeCount\ttghz\tpage\trow\tcol\traw\tscore\n' +
  tsv(missingDefaultRows));
fs.writeFileSync(path.join(OUT_DIR, 'gf0012-ocr.tsv'),
  'char\tmain\tform\trawRadical\tpage\trow\tcol\tscore\trecovered\twhy\tstrokeOk\n' +
  tsv(normalized.map((e) => ({
    char: e.char, main: e.main, form: e.form, rawRadical: e.rawRadical,
    page: e.page, row: e.row, col: e.col, score: e.score,
    recovered: e.recovered, why: e.why, strokeOk: e.strokeOk ? 1 : 0,
  }))));

// 差异报告
const diffByPair = new Map();
for (const r of formReview) {
  const key = `${r.oldMain || '?'}→${r.newMain || '?'}`;
  if (!diffByPair.has(key)) diffByPair.set(key, []);
  diffByPair.get(key).push(r);
}
const diffLines = [
  '# GF 0012 归部差异（旧康熙部 → 规范主部首）',
  '',
  `生成日期：${new Date().toISOString().slice(0, 10)}`,
  `基本区字表：${basicChars.length} 字；归部变化：${formReview.length} 字。`,
  '',
  '> 这份表是**自动初筛**：`main` 来自附录 A 的 OCR + 闭集归一化，`confidence=medium`',
  '> 的字（第二遍补识别）和 `?` 需要人工按 PDF 复核。复核后把 `gf0012.tsv` 里对应行',
  '> 的 confidence 改成 `verified`。',
  '',
  '| 旧→新 | 字数 | 一级 | 二级 | 三级 | 未收入 | 例字 |',
  '|---|---:|---:|---:|---:|---:|---|',
];
const lvCount = (list, lv) => list.filter((r) => r.tghz === lv).length;
for (const [pair, list] of [...diffByPair.entries()].sort((a, b) => b[1].length - a[1].length)) {
  diffLines.push(`| ${pair} | ${list.length} | ${lvCount(list, '1')} | ${lvCount(list, '2')} | ` +
    `${lvCount(list, '3')} | ${lvCount(list, '0')} | ${list.slice(0, 20).map((r) => r.char).join('')} |`);
}
diffLines.push('', '## 逐字清单', '');
for (const [pair, list] of [...diffByPair.entries()].sort((a, b) => b[1].length - a[1].length)) {
  diffLines.push(`### ${pair}（${list.length} 字）`, '');
  diffLines.push(list.map((r) => `${r.char}(${r.tghz})`).join(' '), '');
}
fs.writeFileSync(path.join(OUT_DIR, 'gf0012-diff.md'), diffLines.join('\n'));

// 来源与统计
const provenance = {
  generated: new Date().toISOString().slice(0, 10),
  standard: 'GF 0012-2009《GB13000.1字符集汉字部首归部规范》',
  appendixPages: 'PDF 127–236',
  sources: {
    pdf: { path: 'tools/.cache/gf0012/source/gf0012.pdf', sha256: sha256(PDF) },
    gf0011Json: { path: 'tools/.cache/gf0011/source/radicals.json', sha256: sha256(G11JSON) },
  },
  ocr: { tool: 'rapidocr-onnxruntime', dpi: 300, columns: 6 },
  counts: {
    basicChars: basicChars.length,
    rawCells: cells.length,
    normalizedCells: normalized.length,
    covered: covered.length,
    missing: missing.length,
    missingDefault: missingDefault.length,
    missingMain: missingMain.length,
    unknownRadical: unknownRad,
    noRadical: noRad,
    conflicts: conflicts.length,
    mainTableChars: mainTable.size,
    mainVsAppendix,
    changed: formReview.length,
    changedByConfidence: rows.filter((r) => r.changed === 1 && defaultSet.has(r.char))
      .reduce((acc, r) => {
        acc[r.confidence] = (acc[r.confidence] ?? 0) + 1;
        return acc;
      }, {}),
  },
  missingChars: missing.slice(0, 500),
  missingDefaultChars: missingDefault,
  conflicts: conflicts.slice(0, 100).map((c) => ({
    char: c.char,
    mains: c.mains,
    cells: c.variants.map((v) => ({ page: v.page, row: v.row, col: v.col, raw: v.rawRadical, score: v.score })),
  })),
};
fs.writeFileSync(path.join(OUT_DIR, 'gf0012-provenance.json'), JSON.stringify(provenance, null, 2) + '\n');

log(`写出 gf0012.tsv / gf0012-ocr.tsv / gf0012-diff.md / gf0012-form-review.tsv / gf0012-provenance.json`);
if (!allowPartial) {
  const coverage = covered.length / basicChars.length;
  if (missingDefault.length > 0 && !allowMissingDefault) {
    console.error(`[gf0012] 默认 9,574 字还缺 ${missingDefault.length} 个：` +
      `${missingDefault.slice(0, 80).join('')}；先按 PDF 补上再接入 app。` +
      `（确认要用康熙回退出包时加 --allow-missing-default）`);
    process.exit(1);
  }
  if (coverage < 0.90) {
    const msg = `[gf0012] 基本区覆盖率 ${(coverage * 100).toFixed(1)}%，缺字 ${missing.length}；` +
      `扩展区可先留空，但基本区覆盖率太低，检查 OCR。`;
    if (allowMissingDefault) {
      log(`${msg}（--allow-missing-default：继续，未覆盖的字回退康熙）`);
    } else {
      console.error(msg);
      process.exit(1);
    }
  }
}
log('完成');
