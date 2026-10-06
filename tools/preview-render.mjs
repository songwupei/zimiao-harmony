#!/usr/bin/env node
// 离线渲染预览：用真实的 PathParser（源码从 .ets 复制成 .ts 后由 node 直接执行）
// 和真实的 rawfile 数据，生成 SVG → rsvg-convert → PNG。
// 目的是在装到手机之前，肉眼核对坐标系翻转、运笔遮罩这些几何问题。
//
// 用法：node tools/preview-render.mjs

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { execFileSync } from 'node:child_process';
import { syncSources } from './lib/sync-sources.mjs';

syncSources(['PathParser', 'GlyphTransform', 'AppConstants', 'Theme']);
const { PathParser } = await import('./.cache/PathParser.ts');
const { GlyphTransform } = await import('./.cache/GlyphTransform.ts');

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const STROKES_DIR = path.join(ROOT, 'entry/src/main/resources/rawfile/strokes');
const OUT_DIR = path.join(ROOT, 'tools/.cache/preview');
const SIZE = 512; // 预览边长（px）
const GLYPH = 1024;
const BAND = 150; // 与 AppConstants.STROKE_BAND_WIDTH 一致
const SNAP = 0.93;

function loadChar(ch) {
  const cp = ch.codePointAt(0);
  const base = (cp >> 6) << 6;
  const shard = JSON.parse(fs.readFileSync(path.join(STROKES_DIR, `b${base.toString(16)}.json`), 'utf8'));
  const i = shard.chars.indexOf(ch);
  if (i < 0) throw new Error(`字库没有「${ch}」`);
  return shard.data[i];
}

const s = SIZE / GLYPH;
// 与设备端一致：含字形纵向修正（见 GlyphTransform）
const tx = (p) => [p[0] * s, SIZE - (p[1] + GlyphTransform.OFFSET_Y) * s];

function cmdsToSvgPath(cmds) {
  const parts = [];
  for (const c of cmds) {
    if (c.op === 'M' || c.op === 'L') {
      const [x, y] = tx([c.args[0], c.args[1]]);
      parts.push(`${c.op} ${x.toFixed(2)} ${y.toFixed(2)}`);
    } else if (c.op === 'Q') {
      const [x1, y1] = tx([c.args[0], c.args[1]]);
      const [x2, y2] = tx([c.args[2], c.args[3]]);
      parts.push(`Q ${x1.toFixed(2)} ${y1.toFixed(2)} ${x2.toFixed(2)} ${y2.toFixed(2)}`);
    } else if (c.op === 'C') {
      const [x1, y1] = tx([c.args[0], c.args[1]]);
      const [x2, y2] = tx([c.args[2], c.args[3]]);
      const [x3, y3] = tx([c.args[4], c.args[5]]);
      parts.push(`C ${x1.toFixed(2)} ${y1.toFixed(2)} ${x2.toFixed(2)} ${y2.toFixed(2)} ${x3.toFixed(2)} ${y3.toFixed(2)}`);
    } else if (c.op === 'Z') {
      parts.push('Z');
    }
  }
  return parts.join(' ');
}

function gridSvg() {
  const half = SIZE / 2;
  return `
    <rect x="0.75" y="0.75" width="${SIZE - 1.5}" height="${SIZE - 1.5}" fill="none" stroke="#C9C9C9" stroke-width="1.5"/>
    <line x1="${half}" y1="0" x2="${half}" y2="${SIZE}" stroke="#E3E3E3" stroke-width="1" stroke-dasharray="6 6"/>
    <line x1="0" y1="${half}" x2="${SIZE}" y2="${half}" stroke="#E3E3E3" stroke-width="1" stroke-dasharray="6 6"/>`;
}

/** 生成一帧：前 doneCount 笔落墨；activeStroke 用遮罩显示 progress 进度；其余不画 */
function frameSvg(data, doneCount, activeStroke, progress) {
  let body = gridSvg();
  const paths = data.strokes.map((d) => cmdsToSvgPath(PathParser.parse(d)));

  for (let i = 0; i < Math.min(doneCount, paths.length); i++) {
    body += `<path d="${paths[i]}" fill="#2B2B2B"/>`;
  }

  if (activeStroke >= 0 && activeStroke < paths.length) {
    if (progress >= SNAP) {
      body += `<path d="${paths[activeStroke]}" fill="#C0392B"/>`;
    } else {
      const pts = PathParser.prefixUpTo(data.medians[activeStroke], progress).map(tx);
      const poly = pts.map((p) => `${p[0].toFixed(2)},${p[1].toFixed(2)}`).join(' ');
      body += `
      <mask id="m">
        <rect x="0" y="0" width="${SIZE}" height="${SIZE}" fill="black"/>
        <polyline points="${poly}" fill="none" stroke="white" stroke-width="${BAND * s}"
          stroke-linecap="round" stroke-linejoin="round"/>
      </mask>
      <path d="${paths[activeStroke]}" fill="#C0392B" mask="url(#m)"/>`;
    }
  }
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${SIZE}" height="${SIZE}" viewBox="0 0 ${SIZE} ${SIZE}">${body}</svg>`;
}

function render(name, svg) {
  const svgFile = path.join(OUT_DIR, `${name}.svg`);
  const pngFile = path.join(OUT_DIR, `${name}.png`);
  fs.writeFileSync(svgFile, svg);
  execFileSync('rsvg-convert', ['-w', String(SIZE), '-o', pngFile, svgFile]);
  return pngFile;
}

function main() {
  fs.mkdirSync(OUT_DIR, { recursive: true });
  const jobs = [];

  for (const ch of ['一', '口', '永', '女', '赢']) {
    const data = loadChar(ch);
    console.log(`${ch}: ${data.strokes.length} 笔`);
    jobs.push(render(`${ch}-full`, frameSvg(data, data.strokes.length, -1, 1)));
    // 逐笔 50% 进度：前面的笔已落墨，当前笔显示运笔一半
    for (let k = 0; k < data.strokes.length; k++) {
      const p = k === 0 ? 0.5 : 0.5;
      jobs.push(render(`${ch}-s${k}-p50`, frameSvg(data, k, k, p)));
    }
    // 最后一笔接近收笔（验证 snap 前效果）
    const last = data.strokes.length - 1;
    jobs.push(render(`${ch}-s${last}-p80`, frameSvg(data, last, last, 0.8)));
  }
  console.log(`生成 ${jobs.length} 张 PNG -> ${OUT_DIR}`);
}

main();
