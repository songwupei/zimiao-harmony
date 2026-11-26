#!/usr/bin/env node
// 兼容汉字折叠断言：源码复用 GlyphFold.ets，node 侧跑同一份实现。
// 这些字系统字体经常没字形；搜索/路由/历史必须折到统一字（龜 → 龜），
// 且不能把 ㍿ 这类 NFKC 多字展开折进来。
//
// 用法：node tools/test-glyph-fold.mjs

import { syncSources } from './lib/sync-sources.mjs';

syncSources(['GlyphFold']);
const { foldCompatChar, isCompatIdeograph } = await import('./.cache/GlyphFold.ts');

let failures = 0;
function eq(name, actual, expect) {
  const ok = actual === expect;
  if (!ok) failures++;
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}  ->  ${actual}${ok ? '' : `（期望 ${expect}）`}`);
}
function ok(name, cond) {
  if (!cond) failures++;
  console.log(`${cond ? 'PASS' : 'FAIL'}  ${name}`);
}

console.log('— 兼容汉字折叠 —');
eq('U+F907 → 龜', foldCompatChar('\uF907'), '龜');
eq('U+FA0C → 兀', foldCompatChar('\uFA0C'), '兀');
eq('U+FA0D → 嗀', foldCompatChar('\uFA0D'), '嗀');
eq('U+2F81D → 凵', foldCompatChar('\u{2F81D}'), '凵');
eq('U+2F825 → 勇', foldCompatChar('\u{2F825}'), '勇');
eq('U+2F8A6 → 慈', foldCompatChar('\u{2F8A6}'), '慈');
eq('U+2F8CD → 晉', foldCompatChar('\u{2F8CD}'), '晉');
eq('U+2F894 → 弢', foldCompatChar('\u{2F894}'), '弢');

console.log('— 不误伤 —');
eq('普通汉字原样', foldCompatChar('木'), '木');
eq('扩展 B 原样', foldCompatChar('\u{20000}'), '\u{20000}');
eq('NFKC 多字展开不折', foldCompatChar('㍿'), '㍿');
ok('isCompatIdeograph(F907)', isCompatIdeograph('\uF907'));
ok('isCompatIdeograph(2F825)', isCompatIdeograph('\u{2F825}'));
ok('isCompatIdeograph(木) = false', !isCompatIdeograph('木'));
ok('isCompatIdeograph(㍿) = false', !isCompatIdeograph('㍿'));

if (failures > 0) {
  console.error(`\n${failures} 项失败`);
  process.exit(1);
}
console.log('\n全部断言通过');
