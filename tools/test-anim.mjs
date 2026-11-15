#!/usr/bin/env node
// 笔顺配速的时长断言：源码复用真实实现（同 test-layout 的做法）。
//
// 用法：node tools/test-anim.mjs

import { syncSources } from './lib/sync-sources.mjs';

syncSources(['AnimTiming', 'AppConstants', 'Theme']);
const { AnimTiming } = await import('./.cache/AnimTiming.ts');
const { AppConstants } = await import('./.cache/AppConstants.ts');

let failures = 0;
function eq(name, actual, expect) {
  const ok = actual === expect;
  if (!ok) failures++;
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}  ->  ${actual}${ok ? '' : `（期望 ${expect}）`}`);
}

console.log('— 基础时长（先钳 350–1100ms）');
eq('1× 短笔 350', AnimTiming.strokeDuration(0, 1), 350);
eq('1× 长笔 1100', AnimTiming.strokeDuration(1000, 1), 1100);
eq('1× 中笔 600', AnimTiming.strokeDuration(500, 1), 600);

console.log('— 四档配速');
eq('2× 短笔保底 200', AnimTiming.strokeDuration(0, 2), 200);
eq('2× 长笔 550', AnimTiming.strokeDuration(1000, 2), 550);
eq('1.5× 短笔 233', AnimTiming.strokeDuration(0, 1.5), 233);
eq('0.5× 短笔 700', AnimTiming.strokeDuration(0, 0.5), 700);
eq('0.5× 长笔 2200', AnimTiming.strokeDuration(1000, 0.5), 2200);

console.log('— 退化输入');
eq('速度 0 按 0.25× 兜底', AnimTiming.strokeDuration(0, 0), 1400);
eq('0.25× 长笔封顶 2400', AnimTiming.strokeDuration(1000, 0.25), 2400);
eq('负数速度按 0.25× 兜底', AnimTiming.strokeDuration(0, -2), 1400);
eq('速度 4 长笔 275', AnimTiming.strokeDuration(1000, 4), 275);

console.log('');
console.log('档位：', AppConstants.ANIM_SPEED_LEVELS.join(' / '));
eq('默认配速 1', AppConstants.DEFAULT_SPEED, 1);
eq('四档数量', AppConstants.ANIM_SPEED_LEVELS.length, 4);

if (failures > 0) {
  console.log(`FAILED: ${failures} 项不通过`);
  process.exitCode = 1;
} else {
  console.log('全部通过');
}
