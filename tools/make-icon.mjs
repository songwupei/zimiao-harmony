#!/usr/bin/env node
// 生成应用图标：甲骨文「字」= 宀（屋顶）+ 子（孩子）。
//
// 字形来自 Wikimedia Commons 的甲骨文字形 SVG（公有领域，见 tools/oracle/README.md）：
//   tools/oracle/mian.svg  宀（裁剪掉长墙，只留屋顶）
//   tools/oracle/zi.svg    子
// 组合时对屋顶做了轻微纵向压扁（甲骨文单字「宀」带长墙，作偏旁时应更扁）。
//
// 用法：
//   node tools/make-icon.mjs              出应用自己的图标（512×512，3 个目标）
//   node tools/make-icon.mjs --store      另外出一套应用市场图标（216/512/1024）
//   node tools/make-icon.mjs --store <目录>
//
// 产物：AppScope/.../app_icon.png、entry/.../icon.png、startIcon.png（512×512）
//
// ## 市场图标为什么是"另出一套"而不是放大
//
// 应用市场要 1024，工程里那份只有 512。好在**字形是矢量的**（SVG），
// 所以每个尺寸都是重新渲染的，不是把 512 放大 —— 甲骨文那种细刻痕一旦
// 被插值放大，边缘会先糊掉。
//
// 市场图标属于发布产物，和 releases/ 一样放发布工作区，不进应用仓库。

import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const SIZE = 512;
const BG = '#F3ECDD';   // 骨色
const INK = '#33291F';  // 刻痕

// —— 排版参数（都指 512 画布内的像素） ——
const ROOF = { cx: 256, top: 96, scaleX: 1.6, scaleY: 0.72, clipFrac: 0.62 }; // clipFrac：保留 宀 内容高度的上部比例（到屋檐为止）
const CHILD = { cx: 256, top: 232, scaleX: 0.89 };

function extractPath(svgPath) {
  const s = fs.readFileSync(svgPath, 'utf8');
  const ds = [...s.matchAll(/<path[^>]*\sd="([^"]+)"/g)].map((m) => m[1]);
  if (ds.length === 0) throw new Error(`${svgPath} 里没有 path`);
  return ds.join(' ');
}

// 内容包围盒（由 tools/oracle/*.svg 渲染实测，脚本 tools/oracle/measure.txt 记录方法）
const MIAN_BOX = { x0: 64.5, y0: 12, x1: 235.5, y1: 288 };
const ZI_BOX = { x0: 87, y0: 15, x1: 213, y1: 285 };

function placeTransform(box, { cx, top, scaleX = 1, scaleY = scaleX }) {
  const centerX = (box.x0 + box.x1) / 2;
  const tx = cx - centerX * scaleX;
  const ty = top - box.y0 * scaleY;
  return { tx, ty, scaleX, scaleY };
}

function buildSvg() {
  const mian = placeTransform(MIAN_BOX, ROOF);
  const zi = placeTransform(ZI_BOX, CHILD);
  const clipY = ROOF.top + (MIAN_BOX.y1 - MIAN_BOX.y0) * ROOF.scaleY * ROOF.clipFrac;

  return `<svg xmlns="http://www.w3.org/2000/svg" width="${SIZE}" height="${SIZE}" viewBox="0 0 ${SIZE} ${SIZE}">
  <defs>
    <clipPath id="roof"><rect x="0" y="0" width="${SIZE}" height="${clipY.toFixed(1)}"/></clipPath>
  </defs>
  <rect width="${SIZE}" height="${SIZE}" fill="${BG}"/>
  <g clip-path="url(#roof)">
    <g transform="translate(${mian.tx.toFixed(2)} ${mian.ty.toFixed(2)}) scale(${mian.scaleX} ${mian.scaleY})">
      <path d="${extractPath(path.join(ROOT, 'tools/oracle/mian.svg'))}" fill="${INK}"/>
    </g>
  </g>
  <g transform="translate(${zi.tx.toFixed(2)} ${zi.ty.toFixed(2)}) scale(${zi.scaleX})">
    <path d="${extractPath(path.join(ROOT, 'tools/oracle/zi.svg'))}" fill="${INK}"/>
  </g>
</svg>`;
}

const svg = buildSvg();
fs.mkdirSync(path.join(ROOT, 'tools/.cache'), { recursive: true });
const svgPath = path.join(ROOT, 'tools/.cache/app_icon.svg');
fs.writeFileSync(svgPath, svg);

const targets = [
  'AppScope/resources/base/media/app_icon.png',
  'entry/src/main/resources/base/media/icon.png',
  'entry/src/main/resources/base/media/startIcon.png',
];
for (const t of targets) {
  execFileSync('rsvg-convert', ['-w', String(SIZE), '-h', String(SIZE), '-o', path.join(ROOT, t), svgPath]);
}
console.log(`图标已生成：${targets.length} 个目标（${SIZE}×${SIZE}）`);

// —— 应用市场那套 ——
const storeIdx = process.argv.indexOf('--store');
if (storeIdx >= 0) {
  const outDir = process.argv[storeIdx + 1] && !process.argv[storeIdx + 1].startsWith('-')
    ? process.argv[storeIdx + 1]
    : path.join(os.homedir(), 'harmony', 'apps', 'zimiao', 'store', 'icon');
  fs.mkdirSync(outDir, { recursive: true });
  for (const size of [216, 512, 1024]) {
    const out = path.join(outDir, `app_icon-${size}.png`);
    execFileSync('rsvg-convert', ['-w', String(size), '-h', String(size), '-o', out, svgPath]);
    console.log(`  app_icon-${size}.png`);
  }
  console.log(`市场图标已生成：${outDir}`);
}

console.log(`预览：${svgPath}`);
