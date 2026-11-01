#!/usr/bin/env node
// GF 0011-2009《汉字部首表》→ tools/data/radicals/gf0011-groups.json
//
// 输入：tools/.cache/gf0011/source/radicals.json
//   （leonsilicon/table-of-indexing-chinese-character-components，MIT；
//    由 GF 0011 原文转成 JSON，201 主部首 + 83 个常见附形 + 69 组对照）
//
// 输出在源数据上补两样东西：
//   unicodeForms  CJK 部首补充区 / 康熙部首区里那些「长得像」的写法 → 主部首
//   formToMain    最终归一化表：任意常见写法 → 201 主部首
//   mainToForms   主部首 → 该部下的附形列表（筛选标签用）
//
// 注意：这里只解决「写法归一」，不决定某个字归哪一部。字→部由 GF 0012
// 归部表（tools/data/radicals/gf0012.tsv）决定。
//
// 用法：node tools/build-gf0011-groups.mjs

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const SRC = path.join(ROOT, 'tools/.cache/gf0011/source/radicals.json');
const OUT = path.join(ROOT, 'tools/data/radicals/gf0011-groups.json');
const log = (m) => console.log(`[gf0011] ${m}`);

// CJK 部首补充区（U+2E80–2EFF）和康熙部首区（U+2F00–2FDF）的常见写法。
// 这些写法在 OCR、旧字典、输入法里都会出现，统一归到 GF 0011 的主部首。
const UNICODE_FORMS = {
  '⺈': '刀', '⺉': '刀', '⺊': '卜', '⺋': '卩', '⺌': '小', '⺍': '小',
  '⺎': '尢', '⺏': '尢', '⺐': '尢', '⺑': '尢', '⺒': '己', '⺓': '么',
  '⺔': '彐', '⺕': '彐', '⺖': '心', '⺗': '心', '⺘': '手', '⺙': '攴',
  '⺚': '攴', '⺛': '无', '⺜': '日', '⺝': '月', '⺞': '歹', '⺟': '毋',
  '⺠': '氏', '⺡': '水', '⺢': '水', '⺣': '火', '⺤': '爪', '⺥': '爪',
  '⺦': '丬', '⺧': '牛', '⺨': '犬', '⺩': '王', '⺪': '疋', '⺫': '目',
  '⺬': '示', '⺭': '示', '⺮': '竹', '⺯': '糸', '⺰': '糸', '⺱': '罒',
  '⺲': '罒', '⺳': '冖', '⺴': '缶', '⺵': '罒', '⺶': '羊', '⺷': '羊',
  '⺸': '羊', '⺹': '老', '⺺': '聿', '⺻': '聿', '⺼': '肉', '⺽': '臼',
  '⺾': '艹', '⺿': '艹', '⻀': '艹', '⻁': '虍', '⻂': '衣', '⻃': '覀',
  '⻄': '覀', '⻅': '见', '⻆': '角', '⻇': '角', '⻈': '言', '⻉': '贝',
  '⻊': '足', '⻋': '车', '⻌': '辶', '⻍': '辶', '⻎': '辶', '⻏': '邑',
  '⻐': '金', '⻑': '长', '⻒': '长', '⻓': '长', '⻔': '门', '⻕': '阜',
  '⻖': '阜', '⻗': '雨', '⻘': '青', '⻙': '韦', '⻚': '页', '⻛': '风',
  '⻜': '飞', '⻝': '食', '⻞': '食', '⻟': '食', '⻠': '食', '⻡': '首',
  '⻢': '马', '⻣': '骨', '⻤': '鬼', '⻥': '鱼', '⻦': '鸟', '⻧': '卤',
  '⻨': '麦', '⻩': '黄', '⻪': '黾', '⻫': '齐', '⻬': '齐', '⻭': '齿',
  '⻮': '齿', '⻯': '龙', '⻰': '龙', '⻳': '龟',
  // 没有「补充区写法」、但常见于旧字典/OCR 的字形
  '网': '罒', '罓': '罒', '冂': '冂', '囗': '囗',
  '丷': '八', '亅': '丨', '乙': '乛', '乚': '乛', '刁': '刀', '灬': '火',
  '爫': '爪', '龵': '手', '牜': '牛', '耂': '老', '衤': '衣',
  '礻': '示', '罒': '罒', '西': '覀', '襾': '覀', '玉': '王',
  // 旧字典/MMAH 里出现、但 GF 0011 已并入主部首的写法
  '⺅': '人', '⺀': '冫', '幺': '么', '匸': '匚', '夊': '夂',
  '孑': '子', '川': '巛', '炏': '火', '訁': '言', '釒': '金',
  '靑': '青', '黃': '黄', '龶': '青',
};

const src = JSON.parse(fs.readFileSync(SRC, 'utf8'));
if (src.main.length !== 201) {
  throw new Error(`GF 0011 主部首应为 201 个，实际 ${src.main.length}`);
}

const mains = new Set(src.main.map((x) => x.radical));
const formToMain = new Map();
for (const r of src.main) formToMain.set(r.radical, r.radical);
for (const r of src.reference) {
  if (!mains.has(r.radical)) throw new Error(`附形组主部首不在 201 部里：${r.radical}`);
  for (const v of r.variants) formToMain.set(v, r.radical);
}
for (const [form, main] of Object.entries(UNICODE_FORMS)) {
  if (!mains.has(main)) throw new Error(`UNICODE_FORMS 指向不存在的主部首：${form}→${main}`);
  // 已有 GF 0011 对照的写法以 GF 0011 为准；这里只补缺
  if (!formToMain.has(form)) formToMain.set(form, main);
}

const mainToForms = {};
for (const m of mains) mainToForms[m] = [m];
for (const [form, main] of formToMain) {
  if (form !== main && !mainToForms[main].includes(form)) mainToForms[main].push(form);
}
for (const m of Object.keys(mainToForms)) {
  mainToForms[m].sort((a, b) => a.codePointAt(0) - b.codePointAt(0));
}

const out = {
  source: 'GF 0011-2009《汉字部首表》',
  upstream: 'github.com/leonsilicon/table-of-indexing-chinese-character-components (MIT)',
  note: '201 主部首 + 附形；unicodeForms 为补录的 CJK 部首补充区/康熙部首区写法。',
  generated: new Date().toISOString().slice(0, 10),
  main: src.main,
  variant: src.variant,
  reference: src.reference,
  unicodeForms: UNICODE_FORMS,
  formToMain: Object.fromEntries([...formToMain].sort()),
  mainToForms,
};
fs.mkdirSync(path.dirname(OUT), { recursive: true });
fs.writeFileSync(OUT, JSON.stringify(out, null, 2) + '\n');
log(`写出 ${path.relative(ROOT, OUT)}：${src.main.length} 主部首，` +
  `${formToMain.size} 种写法，${Object.keys(mainToForms).length} 组`);
