#!/usr/bin/env node
// 排版几何离线测试：把 LayoutMath.ets 同步成 .ts 后由 node 直接执行，
// 断言列表列数/字号、田字格边长、双栏判据在**真机档位**下都不溢出。
//
// 源码复用真实实现（同 tools/test-scorer.mjs 的做法），不重写一份公式。
//
// 用法：node tools/test-layout.mjs

import { syncSources } from './lib/sync-sources.mjs';

syncSources(['LayoutMath', 'AppConstants', 'Theme', 'GlyphTransform']);
const { LayoutMath } = await import('./.cache/LayoutMath.ts');
const { AppConstants } = await import('./.cache/AppConstants.ts');
const { GlyphTransform } = await import('./.cache/GlyphTransform.ts');

let failures = 0;
function eq(name, actual, expect) {
  const ok = actual === expect;
  if (!ok) failures++;
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}  ->  ${actual}${ok ? '' : `（期望 ${expect}）`}`);
}
function ok(name, cond, detail = '') {
  if (!cond) failures++;
  console.log(`${cond ? 'PASS' : 'FAIL'}  ${name}${detail ? `  ${detail}` : ''}`);
}
function near(name, actual, expect, tol = 1e-6) {
  const d = Math.abs(actual - expect);
  const good = d <= tol;
  if (!good) failures++;
  console.log(`${good ? 'PASS' : 'FAIL'}  ${name}  ->  ${actual}${good ? '' : `（期望 ${expect}，差 ${d}）`}`);
}

// ---------------------------------------------------------------- 回归锚点
// 手机竖屏（440vp 屏 − 左右各 12 内边距 = 416？不，现役档 1320px/480dpi = 440vp，
// 但旧版写死 6 列时不管宽度；这里用 336vp 是因为它是旧版实际渲染宽度量级）
console.log('— 手机档回归锚点（改造前后必须一致）');
eq('336vp → 6 列', LayoutMath.listColumns(336), 6);
eq('336vp → 格子 56vp', LayoutMath.listCell(336, 6), 56);
eq('336vp → 字号 30', LayoutMath.listFontSize(336), 30);
eq('336vp → 列模板', LayoutMath.gridTemplate(336), 'repeat(6, 1fr)');
eq('336vp → 字帖铺满', LayoutMath.listWidth(336), 336);

// ---------------------------------------------------------------- 退化输入
console.log('— 退化输入不能炸');
eq('宽度 0 → 默认列数', LayoutMath.listColumns(0), AppConstants.LIST_COLUMNS_DEFAULT);
eq('宽度 -100 → 默认列数', LayoutMath.listColumns(-100), AppConstants.LIST_COLUMNS_DEFAULT);
eq('板面 0×100 → 0', LayoutMath.boardSide(0, 100), 0);
eq('板面 100×0 → 0', LayoutMath.boardSide(100, 0), 0);
eq("toVp('56') → 56", LayoutMath.toVp('56'), 56);
eq('toVp(0) → 0', LayoutMath.toVp(0), 0);

// ---------------------------------------------------------------- 扫描：绝不溢出
console.log('— 扫描 120~2200vp：字帖永不溢出、永不成巨格、列数单调');
let overflow = 0;
let giant = 0;
let nonMonotonic = 0;
let prevCols = 0;
for (let w = 120; w <= 2200; w++) {
  const cols = LayoutMath.listColumns(w);
  const cell = LayoutMath.listCell(w, cols);
  if (cols * cell > w + 1e-9) overflow++;
  if (cell > AppConstants.LIST_CELL_MAX + 1e-9) giant++;
  if (cols < prevCols) nonMonotonic++;
  prevCols = cols;
}
ok('无横向溢出（列数×格子 ≤ 盒子宽）', overflow === 0, overflow ? `${overflow} 处` : '');
ok(`无巨格（格子 ≤ ${AppConstants.LIST_CELL_MAX}vp）`, giant === 0, giant ? `${giant} 处` : '');
ok('列数随宽度单调不减', nonMonotonic === 0, nonMonotonic ? `${nonMonotonic} 处` : '');

// ---------------------------------------------------------------- 板面边长
console.log('— 田字格边长：宽高两个预算一起算');
ok('矮而宽（744×360 手机横屏去掉控制区后）不溢出高',
  LayoutMath.boardSide(744, 360) <= 360, `= ${LayoutMath.boardSide(744, 360)}`);
ok('折叠屏展开内容区（432×520）不溢出任一边',
  LayoutMath.boardSide(432, 520) <= 432 && LayoutMath.boardSide(432, 520) <= 520,
  `= ${LayoutMath.boardSide(432, 520)}`);
eq('大空间封顶', LayoutMath.boardSide(2000, 2000), AppConstants.BOARD_MAX);
ok('极小窗口不硬撑（下限不突破盒子）',
  LayoutMath.boardSide(100, 100) <= 100, `= ${LayoutMath.boardSide(100, 100)}`);

// ---------------------------------------------------------------- 真机档位表
// px/density 来自 `Emulator -screenProfileList -details`，vp = px × 160 / density
console.log('— 真机档位：宽屏判决 + 板面预算');
const DEVICES = [
  // 名称,                   宽vp, 高vp, 期望宽屏
  ['Mate X5 展开', 712, 799, true],
  ['Mate X6 展开', 717, 781, true],
  ['Mate X7 展开', 707, 773, true],
  ['Pura X Max 展开', 940, 665, true],
  ['MatePad Pro 11 横', 1137, 711, true],
  ['MatePad Pro 11 竖', 711, 1137, true],
  ['MatePad Pro 13 横', 1440, 960, true],
  ['MatePad Pro 13 竖', 960, 1440, true],
  ['Mate X5 折叠外屏', 346, 801, false],
  ['手机竖屏', 440, 744, false],
  ['手机横屏', 744, 440, false],
  ['折叠悬停（半折）', 712, 400, false]
];
const isWide = (w, h) => w >= AppConstants.BP_WIDE_VP && h >= AppConstants.BP_MIN_HEIGHT_VP;
for (const [name, w, h, expectWide] of DEVICES) {
  eq(`${name}（${w}×${h}）宽屏判决`, isWide(w, h), expectWide);
}

console.log('— 详情/练习页：档位下的板面与控制按钮排布');
for (const [name, w, h] of DEVICES) {
  // Split 时内容区要被导航栏吃掉一块
  const contentW = isWide(w, h) ? w - AppConstants.NAV_BAR_WIDTH : w;
  const two = LayoutMath.twoPane(contentW, h);
  // 单栏：整块可用；双栏：左边给板面、右边给控制区
  const availW = two ? contentW - AppConstants.PANE_PANEL_WIDTH - 12 : contentW;
  const side = LayoutMath.boardSide(availW, two ? h - 96 : h - 220);
  ok(`${name} 板面 ${side}vp 放得下`, side > 0 && side <= availW && side <= h,
    two ? '（双栏）' : '（单栏）');
}

// ---------------------------------------------------------------- 坐标往返
// 练习页的笔迹存字形坐标、绘制时投影回屏幕（见 GlyphTransform.fromGlyph）。
// 往返一旦不闭合，折叠/旋转后笔迹就会错位 —— 这是打分坐标系的正确性问题。
console.log('— 坐标往返：屏幕 ↔ 字形');
let worst = 0;
const SIZES = [56, 120, 300, 406, 512, 520];
let seed = 20261012;
const rand = () => {
  // 固定种子的线性同余，保证每次跑一样
  seed = (seed * 1103515245 + 12345) % 2147483648;
  return seed / 2147483648;
};
for (const size of SIZES) {
  for (let i = 0; i < 200; i++) {
    const x = rand() * size;
    const y = rand() * size;
    const g = GlyphTransform.toGlyph(x, y, size);
    const back = GlyphTransform.fromGlyph(g[0], g[1], size);
    worst = Math.max(worst, Math.abs(back[0] - x), Math.abs(back[1] - y));
  }
}
ok('toGlyph → fromGlyph 闭合（6 种边长 × 200 个随机点）', worst < 1e-9, `最大误差 ${worst}`);

// fromGlyph 必须与 applyTo 用的变换矩阵等价：
//   applyTo: setTransform(s, 0, 0, -s, 0, size - s*OFFSET_Y)
//   即字形 (gx,gy) → 画布 (s·gx, size − s·OFFSET_Y − s·gy)
const S = 406;
const s = S / AppConstants.GLYPH_SIZE;
let worstMatrix = 0;
for (let i = 0; i < 100; i++) {
  const gx = rand() * 1024;
  const gy = rand() * 1024;
  const m = [s * gx, S - s * GlyphTransform.OFFSET_Y - s * gy];
  const f = GlyphTransform.fromGlyph(gx, gy, S);
  worstMatrix = Math.max(worstMatrix, Math.abs(m[0] - f[0]), Math.abs(m[1] - f[1]));
}
ok('fromGlyph 与 applyTo 的矩阵一致', worstMatrix < 1e-9, `最大误差 ${worstMatrix}`);

console.log('— Navigation 硬约束');
ok('字帖宽度上限 = 最大列数 × 最大格子 + 2×内边距',
  AppConstants.LIST_MAX_WIDTH ===
    AppConstants.LIST_COLUMNS_MAX * AppConstants.LIST_CELL_MAX + 2 * AppConstants.LIST_PADDING,
  `${AppConstants.LIST_MAX_WIDTH} = ${AppConstants.LIST_COLUMNS_MAX}×${AppConstants.LIST_CELL_MAX} + 2×${AppConstants.LIST_PADDING}`);
ok('navBarWidth + minContentWidth ≤ 宽屏阈值（否则会自己降级成 Stack）',
  AppConstants.NAV_BAR_WIDTH + AppConstants.NAV_MIN_CONTENT_WIDTH <= AppConstants.BP_WIDE_VP,
  `${AppConstants.NAV_BAR_WIDTH} + ${AppConstants.NAV_MIN_CONTENT_WIDTH} ≤ ${AppConstants.BP_WIDE_VP}`);

console.log(failures === 0 ? '\n全部断言通过' : `\n${failures} 个断言失败`);
process.exit(failures === 0 ? 0 : 1);
