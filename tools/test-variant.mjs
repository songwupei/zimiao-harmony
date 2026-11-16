#!/usr/bin/env node
// 简繁分层 / 繁体字库索引断言（复用真实实现，读真实 rawfile JSON）。
//
// 用法：node tools/test-variant.mjs

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { syncSources } from './lib/sync-sources.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
syncSources(['VariantIndex', 'TraditionalIndex']);
const { VariantIndex } = await import('./.cache/VariantIndex.ts');
const { TraditionalIndex } = await import('./.cache/TraditionalIndex.ts');

const raw = path.join(here, '..', 'entry/src/main/resources/rawfile/strokes');
const region = JSON.parse(fs.readFileSync(path.join(raw, 'variants-region.json'), 'utf8'));
const library = JSON.parse(fs.readFileSync(path.join(raw, 'traditional-library.json'), 'utf8'));
const idx = new VariantIndex(region.entries);
const trad = new TraditionalIndex(library);

let failures = 0;
function eq(name, actual, expect) {
  const ok = JSON.stringify(actual) === JSON.stringify(expect);
  if (!ok) failures++;
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}  ->  ${JSON.stringify(actual)}${ok ? '' : `（期望 ${JSON.stringify(expect)}）`}`);
}
function chars(forms) {
  return (forms || []).map((f) => f.char);
}
function view(char, reg) {
  const v = idx.view(char, reg);
  return v ? { input: v.inputLabel, primary: chars(v.primary), other: chars(v.other),
    cnTrad: chars(v.cnTrad), cnVariants: chars(v.cnVariants), cnAliases: chars(v.cnAliases),
    twStandard: chars(v.twStandard), conflict: v.conflict, twShared: v.twShared } : null;
}

console.log('— 数据规模');
eq('规范字关系 7,507', region.count, 7507);
eq('tw_only 99', region.twOnly.length, 99);
eq('繁体字库 34,994', library.count, 34994);
eq('可见 34,993（〓 跳过）', trad.visibleCount(), 34993);
eq('台湾异体 29,823（DB 29,824 含 〓）', trad.twVariantCount(), 29823);
eq('tw-unmapped', library.twUnmappedCount, 3297);
eq('70,226 外 supplement 49', library.supplement.length, 49);

console.log('— 大陆模式');
eq('为 简 爲 台 為', view('为', 'cn'), { input: '简', primary: ['爲'], other: ['為'],
  cnTrad: ['爲'], cnVariants: [], cnAliases: ['為'], twStandard: ['為'], conflict: 'glyph_diff', twShared: false });
eq('為 在大陆=台', idx.labelOf('為', 'cn'), '台');
eq('爲 在大陆=繁', idx.labelOf('爲', 'cn'), '繁');
eq('产 繁 産 台 產', view('产', 'cn').primary.concat(view('产', 'cn').other), ['産', '產']);
eq('众 繁 衆 台 眾', view('众', 'cn').primary.concat(view('众', 'cn').other), ['衆', '眾']);
eq('冊 是大陆异体', view('册', 'cn').cnVariants, ['冊']);
eq('決 是大陆异体', view('决', 'cn').cnVariants, ['決']);
eq('內 是大陆别名', view('内', 'cn').cnAliases, ['內']);
eq('只 的繁体 衹/隻/祇', view('只', 'cn').cnTrad, ['衹', '隻', '祇']);
eq('只 的异体 秪', view('只', 'cn').cnVariants, ['秪']);
eq('万 tw_shared', view('万', 'cn').twShared, true);
eq('万 的繁体 萬', view('万', 'cn').primary, ['萬']);

console.log('— 台湾模式');
eq('为 正 為 陆 爲', view('为', 'tw'), { input: '简', primary: ['為'], other: ['爲'],
  cnTrad: ['爲'], cnVariants: [], cnAliases: ['為'], twStandard: ['為'], conflict: 'glyph_diff', twShared: false });
eq('為 在台湾=正', idx.labelOf('為', 'tw'), '正');
eq('爲 在台湾=陆', idx.labelOf('爲', 'tw'), '陆');
eq('产 正 產 陆 産', view('产', 'tw').primary.concat(view('产', 'tw').other), ['產', '産']);
eq('众 正 眾 陆 衆', view('众', 'tw').primary.concat(view('众', 'tw').other), ['眾', '衆']);

console.log('— 提示芯片 / 搜索');
eq('为 cn chips', idx.chips('为', 'cn'), [{char:'为',label:'简'},{char:'爲',label:'繁'},{char:'為',label:'台'}]);
eq('为 tw chips', idx.chips('为', 'tw'), [{char:'为',label:'简'},{char:'為',label:'正'},{char:'爲',label:'陆'}]);
eq('为 cn family', idx.familyOf('为', 'cn'), ['为','爲','為']);
eq('鍾 同时命中 钟+锺', idx.standardsOf('鍾').sort(), ['钟', '锺'].sort());
eq('entryOf(鍾) 取 钟', idx.entryOf('鍾').standard, '钟');
eq('锺 的繁体 鍾', view('锺', 'cn').primary, ['鍾']);

console.log('— 繁体字库角色');
const wei = trad.get('為');
eq('為 cnRoles', wei.cnRoles, ['alias']);
eq('為 twRoles', wei.twRoles, ['standard-common']);
eq('為 台湾异体收录', trad.isTwVariant('為'), true);
eq('〓 被跳过', trad.get('〓'), undefined);
eq('龜 supplement 元数据', trad.metaOf('龜') !== undefined, true);
eq('龜 在角色层', trad.get('龜') !== undefined, true);
eq('祇 在角色层且是台湾标准', trad.get('祇').twRoles, ['standard-common']);

console.log('— 回退/边界');
eq('不存在的字 view=null', view('𠀀', 'cn'), null);
eq('不存在的字 label 空', idx.labelOf('𠀀', 'cn'), '');
eq('不存在的字 traditional=undefined', trad.get('A'), undefined);

if (failures > 0) {
  console.log(`FAILED: ${failures} 项不通过`);
  process.exitCode = 1;
} else {
  console.log('全部通过');
}
