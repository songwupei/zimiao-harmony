import { AppConstants } from '../constants/AppConstants';

/**
 * 排版几何：全是纯函数，**不 import 任何 @kit.\*** —— 这样 tools/test-layout.mjs
 * 能把它同步成 .ts 交给 node 直跑（同 tools/test-scorer.mjs 的做法）。
 *
 * 为什么要有这个文件：手机竖屏的两个隐含假设（列表 6 列写死、田字格按 88% 宽
 * 反推高度）在折叠屏展开/横屏/分屏下都会算错，而算错的不只是观感 —— 练习页的
 * 板面边长是打分坐标系的原点（见 GlyphTransform）。规则写在这里才测得到，
 * 写在页面里只能靠眼睛看。
 */
export class LayoutMath {
  /**
   * Length（string | number | Resource）收窄成 vp 数值。
   * `onAreaChange` 给的 `Area.width/height` 运行时是 vp 数值，但类型是 Length，
   * 算术前必须收窄。
   */
  static toVp(v: Length): number {
    if (typeof v === 'number') {
      return v;
    }
    if (typeof v === 'string') {
      const n: number = parseFloat(v);
      return Number.isNaN(n) ? 0 : n;
    }
    return 0; // Resource（百分比等）本工程用不到
  }

  static clamp(v: number, lo: number, hi: number): number {
    if (v < lo) {
      return lo;
    }
    return v > hi ? hi : v;
  }

  /**
   * 列表列数：盒子越宽列越多。手机 336vp → 6 列（与旧版写死的 repeat(6, 1fr) 一致）。
   *
   * 下限 4 是给「Split 导航栏被拖到最窄」留的余量，**不是**给手机留的 ——
   * 336vp 自然就落在 6 列上。
   */
  static listColumns(boxWidth: number): number {
    if (!(boxWidth > 0)) {
      return AppConstants.LIST_COLUMNS_DEFAULT;
    }
    const byCell: number = Math.round(boxWidth / AppConstants.LIST_CELL_TARGET);
    return LayoutMath.clamp(byCell, AppConstants.LIST_COLUMNS_MIN, AppConstants.LIST_COLUMNS_MAX);
  }

  /**
   * 格子边长 = min(每列的可用宽度, 上限)。
   *
   * 只有上限没有下限，是故意的：**绝不溢出**优先于「格子别太小」。窄到
   * 导航栏最小值（240vp − 左右内边距）时，格子就是小一点，但不能让
   * 列数 × 格子 > 盒子宽。宽盒子里夹到上限 → 字帖居中留白，不摊成巨格。
   */
  static listCell(boxWidth: number, columns: number): number {
    if (!(boxWidth > 0) || columns <= 0) {
      return AppConstants.LIST_CELL_TARGET;
    }
    return Math.min(boxWidth / columns, AppConstants.LIST_CELL_MAX);
  }

  /** 字帖实际用到的宽度 = 列数 × 格子边长（可能小于盒子宽 → 居中） */
  static listWidth(boxWidth: number): number {
    const columns: number = LayoutMath.listColumns(boxWidth);
    return columns * LayoutMath.listCell(boxWidth, columns);
  }

  /** 格子里的字号：与格子同比例，手机仍是 30 */
  static listFontSize(boxWidth: number): number {
    const columns: number = LayoutMath.listColumns(boxWidth);
    const cell: number = LayoutMath.listCell(boxWidth, columns);
    return Math.round(LayoutMath.clamp(cell * AppConstants.LIST_FONT_RATIO,
      AppConstants.LIST_FONT_MIN, AppConstants.LIST_FONT_MAX));
  }

  static gridTemplate(boxWidth: number): string {
    return `repeat(${LayoutMath.listColumns(boxWidth)}, 1fr)`;
  }

  /** 详情/练习页够不够摆左右两栏 —— 用页面自己的实测尺寸判，不是窗口尺寸 */
  static twoPane(boxWidth: number, boxHeight: number): boolean {
    return boxWidth >= AppConstants.PANE_MIN_WIDTH && boxHeight >= AppConstants.PANE_MIN_HEIGHT;
  }

  /**
   * 田字格边长：**同时**不溢出宽、不溢出高，再夹到上下限之内。
   *
   * 这是「width('88%').aspectRatio(1)」的替代 —— 那个写法用宽度反推高度，
   * 横屏（744×440）、折叠屏展开（712×799）、悬停（~712×400）里算出的方块都会
   * 超过可用高度，把控制按钮压在底下。边长必须由宽、高两个预算一起决定。
   */
  static boardSide(availW: number, availH: number): number {
    if (!(availW > 0) || !(availH > 0)) {
      return 0;
    }
    const raw: number = Math.min(availW, availH) * AppConstants.BOARD_FILL;
    // 下限不能突破盒子本身：小窗口里不硬撑，否则又会溢出
    const lo: number = Math.min(AppConstants.BOARD_MIN, Math.min(availW, availH));
    return Math.floor(LayoutMath.clamp(raw, lo, AppConstants.BOARD_MAX));
  }
}
