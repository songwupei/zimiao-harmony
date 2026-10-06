#!/usr/bin/env node
// 评分器离线测试：用真实字库的中线数据造“用户笔迹”，断言通过/不通过。
// 源码复用真实实现（StrokeScorer.ets 复制成 .ts 后由 node 直接执行）。
//
// 用法：node tools/test-scorer.mjs

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { syncSources } from './lib/sync-sources.mjs';

syncSources(['StrokeScorer']);
const { StrokeScorer } = await import('./.cache/StrokeScorer.ts');

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const STROKES_DIR = path.join(ROOT, 'entry/src/main/resources/rawfile/strokes');

function loadChar(ch) {
  const cp = ch.codePointAt(0);
  const base = (cp >> 6) << 6;
  const shard = JSON.parse(fs.readFileSync(path.join(STROKES_DIR, `b${base.toString(16)}.json`), 'utf8'));
  return shard.data[shard.chars.indexOf(ch)];
}

const densify = (poly, step = 8) => StrokeScorer.resample(poly, step);
const jitter = (pts, amp) => pts.map(([x, y]) => [x + (Math.random() * 2 - 1) * amp, y + (Math.random() * 2 - 1) * amp]);
const shift = (pts, dx, dy) => pts.map(([x, y]) => [x + dx, y + dy]);
const scribble = (n) => Array.from({ length: n }, () => [Math.random() * 1024, Math.random() * 1024]);

let failures = 0;
function check(name, result, expectPass) {
  const ok = result.pass === expectPass;
  if (!ok) failures++;
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}  ->  pass=${result.pass} score=${result.score} avgDist=${result.avgDist.toFixed(1)}  ${result.hint}`);
}

// 一（横）、口 的第 1 笔（竖）、永 的第 2 笔（竖钩）
const yi = loadChar('一').medians[0];
const kou = loadChar('口').medians[0];
const yong2 = loadChar('永').medians[1];

console.log('— 完美描摹（沿中线密采样）');
check('一', StrokeScorer.evaluate(densify(yi), yi), true);
check('口·竖', StrokeScorer.evaluate(densify(kou), kou), true);
check('永·竖钩', StrokeScorer.evaluate(densify(yong2), yong2), true);

console.log('— 带抖动 ±10（模拟正常手写）');
check('一', StrokeScorer.evaluate(jitter(densify(yi), 10), yi), true);
check('口·竖', StrokeScorer.evaluate(jitter(densify(kou), 10), kou), true);

console.log('— 整体偏移 150（写歪了）');
check('一', StrokeScorer.evaluate(shift(densify(yi), 0, 150), yi), false);
check('口·竖', StrokeScorer.evaluate(shift(densify(kou), 150, 0), kou), false);

console.log('— 只写了一小段（前 35%）');
check('一', StrokeScorer.evaluate(densify(yi).slice(0, Math.floor(densify(yi).length * 0.35)), yi), false);
check('口·竖', StrokeScorer.evaluate(densify(kou).slice(0, Math.floor(densify(kou).length * 0.35)), kou), false);

console.log('— 收笔短了 15%（应当宽容通过）');
check('一', StrokeScorer.evaluate(densify(yi).slice(0, Math.floor(densify(yi).length * 0.85)), yi), true);
check('口·竖', StrokeScorer.evaluate(densify(kou).slice(0, Math.floor(densify(kou).length * 0.85)), kou), true);

console.log('— 起笔晚出发（从中线 30% 处开始）');
const yiDense = densify(yi);
check('一', StrokeScorer.evaluate(yiDense.slice(Math.floor(yiDense.length * 0.3)), yi), false);

console.log('— 乱涂');
check('一', StrokeScorer.evaluate(scribble(30), yi), false);

console.log('— 只有两三个点（手指轻点）');
check('一', StrokeScorer.evaluate([[300, 400], [320, 420]], yi), false);

console.log('— 倒着描（方向校验：必须拒绝）');
check('一', StrokeScorer.evaluate(densify(yi).reverse(), yi), false);
check('永·竖钩', StrokeScorer.evaluate(densify(yong2).reverse(), yong2), false);

console.log('— 点（首尾太近，不判方向，照常通过）');
const dian = loadChar('永').medians[0];
check('永·点', StrokeScorer.evaluate(densify(dian), dian), true);

console.log(failures === 0 ? '\n全部断言通过' : `\n${failures} 个断言失败`);
process.exit(failures === 0 ? 0 : 1);
