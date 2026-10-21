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

/** 沿中线正反走 times 遍：模拟“来回涂” */
function passes(poly, times) {
  const forward = densify(poly, 6);
  const out = [];
  for (let k = 0; k < times; k++) {
    const seg = k % 2 === 0 ? forward : forward.slice().reverse();
    for (const p of seg) out.push([p[0], p[1]]);
  }
  return out;
}

/** 沿中线法向做正弦摆动：低频大摆=涂画，高频小摆=手抖 */
function wave(poly, amp, periods) {
  const pts = densify(poly, 6);
  const out = [];
  for (let i = 0; i < pts.length; i++) {
    const a = pts[Math.max(0, i - 1)];
    const b = pts[Math.min(pts.length - 1, i + 1)];
    let tx = b[0] - a[0];
    let ty = b[1] - a[1];
    const len = Math.hypot(tx, ty) || 1;
    tx /= len;
    ty /= len;
    const off = Math.sin((i / (pts.length - 1)) * Math.PI * 2 * periods) * amp;
    out.push([pts[i][0] - ty * off, pts[i][1] + tx * off]);
  }
  return out;
}

/** 沿中线每个采样点绕小圈：模拟“画圈涂” */
function loops(poly, radius, pointsPerLoop) {
  const pts = densify(poly, 6);
  const out = [];
  for (const [x, y] of pts) {
    for (let j = 0; j < pointsPerLoop; j++) {
      const ang = (j / pointsPerLoop) * Math.PI * 2;
      out.push([x + Math.cos(ang) * radius, y + Math.sin(ang) * radius]);
    }
  }
  return out;
}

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

console.log('— 沿中线来回涂（旧版能骗过平均距离，v2 必须拒绝）');
check('一·来回 2 遍', StrokeScorer.evaluate(passes(yi, 2), yi), false);
check('一·来回 3 遍', StrokeScorer.evaluate(passes(yi, 3), yi), false);
check('一·来回 4 遍', StrokeScorer.evaluate(passes(yi, 4), yi), false);
check('口·竖来回 3 遍', StrokeScorer.evaluate(passes(kou, 3), kou), false);

console.log('— 绕圈涂');
check('一·沿中线画小圈', StrokeScorer.evaluate(loops(yi, 50, 8), yi), false);
check('口·竖画小圈', StrokeScorer.evaluate(loops(kou, 40, 6), kou), false);

console.log('— 横向大波浪');
check('一·波幅 120、3 个周期', StrokeScorer.evaluate(wave(yi, 120, 3), yi), false);
check('口·竖波幅 80、3 个周期', StrokeScorer.evaluate(wave(kou, 80, 3), kou), false);

console.log('— 两笔连成一笔（只拒，不自动拆分）');
check('一 + 口·竖', StrokeScorer.evaluate([...densify(yi, 6), ...densify(kou, 6)], yi), false);

console.log('— 正常手抖仍然通过（容忍手抖，不容忍涂画）');
check('一·高频小锯齿 ±20', StrokeScorer.evaluate(wave(yi, 20, 8), yi), true);
check('一·低频慢波 ±40、2 个周期', StrokeScorer.evaluate(wave(yi, 40, 2), yi), true);
check('口·竖抖动 ±30', StrokeScorer.evaluate(jitter(densify(kou), 30), kou), true);

console.log('— 点（首尾太近，不判方向，照常通过）');
const dian = loadChar('永').medians[0];
check('永·点', StrokeScorer.evaluate(densify(dian), dian), true);

console.log('— 点画：指尖点一下');
check('永·点 单点落在笔画上', StrokeScorer.evaluate([dian[0]], dian), true);
check('永·点 单点偏 300', StrokeScorer.evaluate([[dian[0][0] + 300, dian[0][1]]], dian), false);
check('永·点 来回涂 4 遍', StrokeScorer.evaluate(passes(dian, 4), dian), false);

// 全量回归（可选，约 5 秒）：9574 字的每一笔，沿真实中线完美描摹都必须通过。
// 结构硬门最容易误伤的就是数据里形状特殊的短笔/折笔，抽样几个字看不出来。
if (process.argv.includes('--all')) {
  console.log('— 全量数据：每一笔完美描摹都必须通过');
  const index = JSON.parse(fs.readFileSync(path.join(STROKES_DIR, 'index.json'), 'utf8'));
  const shards = new Map();
  let totalStrokes = 0;
  let rejected = 0;
  const examples = [];
  for (const ch of index.chars) {
    const cp = ch.codePointAt(0);
    const base = (cp >> 6) << 6;
    let shard = shards.get(base);
    if (!shard) {
      shard = JSON.parse(fs.readFileSync(path.join(STROKES_DIR, `b${base.toString(16)}.json`), 'utf8'));
      shards.set(base, shard);
    }
    const data = shard.data[shard.chars.indexOf(ch)];
    for (let i = 0; i < data.medians.length; i++) {
      totalStrokes++;
      const median = data.medians[i];
      const r = StrokeScorer.evaluate(densify(median), median);
      if (!r.pass) {
        rejected++;
        if (examples.length < 5) examples.push(`${ch} 第 ${i + 1} 笔：${r.hint}`);
      }
    }
  }
  if (rejected === 0) {
    console.log(`PASS  ${index.chars.length} 字 / ${totalStrokes} 笔完美描摹全部通过`);
  } else {
    failures++;
    console.log(`FAIL  ${index.chars.length} 字 / ${totalStrokes} 笔中有 ${rejected} 笔误拒`);
    for (const e of examples) console.log(`      ${e}`);
  }
}

console.log(failures === 0 ? '\n全部断言通过' : `\n${failures} 个断言失败`);
process.exit(failures === 0 ? 0 : 1);
