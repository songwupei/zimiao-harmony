#!/usr/bin/env node
// 生成应用图标：甲骨文「字」= 宀（屋顶）+ 子（孩子）。
//
// 字形来自 Wikimedia Commons 的甲骨文字形 SVG（公有领域，见 tools/oracle/README.md）：
//   tools/oracle/mian.svg  宀（裁剪掉长墙，只留屋顶）
//   tools/oracle/zi.svg    子
// 组合时对屋顶做了轻微纵向压扁（甲骨文单字「宀」带长墙，作偏旁时应更扁）。
//
// 用法：
//   node tools/make-icon.mjs              出应用自己的图标（512×512，透明底双色）
//   node tools/make-icon.mjs --store      另外出一套应用市场图标（216/512/1024，带底）
//   node tools/make-icon.mjs --store <目录>
//
// 产物：
//   AppScope/.../app_icon.png          透明底双色字形（单层图标 / 兜底）
//   AppScope/.../icon_foreground.png   分层图标前景（同字形）
//   AppScope/.../icon_background.png   分层图标背景（全透明，真抠图）
//   AppScope/.../layered_image.json    分层图标声明
//   entry/.../icon.png                 透明底双色字形（Ability 兜底）
//   entry/.../startIcon.png            启动页图标（透明底，浅/深背景都能看）
//
// ## 为什么不再是米白底 + 深褐字
//
// 米白底在浅色桌面很好看，但深色模式下是一块跳出来的白方块；桌面 Launcher
// **不会**按 resources/dark 切换图标资源（系统限制，dark 限定符对桌面图标不生效）。
// 所以改成"字形自己带两层颜色"：奶油色字芯 + 深褐描边。
//   - 浅色壁纸：深褐描边负责轮廓
//   - 深色壁纸：奶油色字芯负责亮度
//   - 启动页：背景色本来就是 #FFFFFF / #17171A 两套，透明图标两边都成立
//
// 分层图标的前景是同一条字形，背景是全透明（真抠图）。如果某些 Launcher
// 给透明背景补了默认底板，双色描边仍能保证字形可读。
//
// ## 市场图标为什么是"另出一套"而不是放大
//
// 应用市场要 1024，工程里那份只有 512。好在**字形是矢量的**（SVG），
// 所以每个尺寸都是重新渲染的，不是把 512 放大 —— 甲骨文那种细刻痕一旦
// 被插值放大，边缘会先糊掉。
//
// 市场图标属于发布产物，和 releases/ 一样放发布工作区，不进应用仓库。
// 市场图标保留米白底：商店列表是白底/独立展示，不需要跟随桌面深色模式。

import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const SIZE = 512;
const BG = '#F3ECDD';   // 骨色（浅色 / 字芯）
const INK = '#33291F';  // 刻痕（深色 / 描边）
const CUTOUT_STROKE = 18; // 512 画布上的描边宽度（两侧各 9px）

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

// 同一组字形路径可以画两遍：先画"胖一圈"的描边剪影，再盖字芯。
// 不依赖 SVG 2 的 paint-order，rsvg-convert 各版本都稳。
function glyphGroups({ fill, stroke = 'none', strokeWidth = 0 }) {
  const mian = placeTransform(MIAN_BOX, ROOF);
  const zi = placeTransform(ZI_BOX, CHILD);
  const paint = `fill="${fill}"${stroke !== 'none'
    ? ` stroke="${stroke}" stroke-width="${strokeWidth}" stroke-linejoin="round"`
    : ''}`;
  const mianPath = extractPath(path.join(ROOT, 'tools/oracle/mian.svg'));
  const ziPath = extractPath(path.join(ROOT, 'tools/oracle/zi.svg'));

  return `
  <g clip-path="url(#roof)">
    <g transform="translate(${mian.tx.toFixed(2)} ${mian.ty.toFixed(2)}) scale(${mian.scaleX} ${mian.scaleY})" ${paint}>
      <path d="${mianPath}"/>
    </g>
  </g>
  <g transform="translate(${zi.tx.toFixed(2)} ${zi.ty.toFixed(2)}) scale(${zi.scaleX})" ${paint}>
    <path d="${ziPath}"/>
  </g>`;
}

function buildSvg(mode = 'plate') {
  const clipY = ROOF.top + (MIAN_BOX.y1 - MIAN_BOX.y0) * ROOF.scaleY * ROOF.clipFrac;
  const defs = `
  <defs>
    <clipPath id="roof"><rect x="0" y="0" width="${SIZE}" height="${clipY.toFixed(1)}"/></clipPath>
  </defs>`;

  const glyph = mode === 'plate'
    ? glyphGroups({ fill: INK })
    : `${glyphGroups({ fill: INK, stroke: INK, strokeWidth: CUTOUT_STROKE })}
  ${glyphGroups({ fill: BG })}`;
  const plate = mode === 'plate' ? `\n  <rect width="${SIZE}" height="${SIZE}" fill="${BG}"/>` : '';

  return `<svg xmlns="http://www.w3.org/2000/svg" width="${SIZE}" height="${SIZE}" viewBox="0 0 ${SIZE} ${SIZE}">${defs}${plate}${glyph}
</svg>`;
}

function render(svg, out, size = SIZE) {
  const svgPath = path.join(ROOT, 'tools/.cache', `${path.basename(out, '.png')}.svg`);
  fs.writeFileSync(svgPath, svg);
  execFileSync('rsvg-convert', ['-w', String(size), '-h', String(size), '-o', out, svgPath]);
}

fs.mkdirSync(path.join(ROOT, 'tools/.cache'), { recursive: true });

const cutoutSvg = buildSvg('cutout');
const plateSvg = buildSvg('plate');
fs.writeFileSync(path.join(ROOT, 'tools/.cache/app_icon_plate.svg'), plateSvg);
fs.writeFileSync(path.join(ROOT, 'tools/.cache/app_icon_cutout.svg'), cutoutSvg);

// 透明底：空 SVG 渲染出来就是全透明。分层图标的背景层用它，
// 桌面只显示前景字形；Launcher 若补默认底板，双色描边仍保证可读。
const transparentSvg = `<svg xmlns="http://www.w3.org/2000/svg" width="${SIZE}" height="${SIZE}" viewBox="0 0 ${SIZE} ${SIZE}"></svg>`;

const targets = [
  'AppScope/resources/base/media/app_icon.png',
  'AppScope/resources/base/media/icon_foreground.png',
  'entry/src/main/resources/base/media/icon.png',
  'entry/src/main/resources/base/media/startIcon.png',
];
for (const t of targets) {
  render(cutoutSvg, path.join(ROOT, t));
}
render(transparentSvg, path.join(ROOT, 'AppScope/resources/base/media/icon_background.png'));
fs.writeFileSync(
  path.join(ROOT, 'AppScope/resources/base/media/layered_image.json'),
  `${JSON.stringify({
    'layered-image': {
      background: '$media:icon_background',
      foreground: '$media:icon_foreground',
    },
  }, null, 2)}\n`,
);
console.log(`图标已生成：${targets.length} 个透明底目标 + 分层图标（${SIZE}×${SIZE}）`);

// —— 应用市场那套（保留米白底，商店不需要跟随桌面深色） ——
const storeIdx = process.argv.indexOf('--store');
if (storeIdx >= 0) {
  const outDir = process.argv[storeIdx + 1] && !process.argv[storeIdx + 1].startsWith('-')
    ? process.argv[storeIdx + 1]
    : path.join(os.homedir(), 'harmony', 'apps', 'zimiao', 'store', 'icon');
  fs.mkdirSync(outDir, { recursive: true });
  for (const size of [216, 512, 1024]) {
    const out = path.join(outDir, `app_icon-${size}.png`);
    render(plateSvg, out, size);
    console.log(`  app_icon-${size}.png`);
  }
  console.log(`市场图标已生成：${outDir}`);
}

console.log(`预览：${path.join(ROOT, 'tools/.cache/app_icon.svg')} / app_icon_cutout.svg`);
