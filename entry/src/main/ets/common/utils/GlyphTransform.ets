import { AppConstants } from '../constants/AppConstants';

/**
 * 字形坐标（1024×1024，y 轴朝上）与画布坐标的互换。
 *
 * 数据集实测（9574 字轮廓包围盒）：字面中心在 y≈399，比几何中心 512 低 113，
 * 直接用会把字画得偏下。这里统一上移 OFFSET_Y，让字落在田字格正中。
 * 画布绘制与练习打分的坐标换算必须都走这里，否则笔迹和标准字形会对不上。
 */
export class GlyphTransform {
  /** 纵向修正（字形单位）：512 - 399，实测均值取整 */
  static readonly OFFSET_Y: number = 113;

  /** 在画布上建立字形→画布的变换（含 y 翻转与纵向修正） */
  static applyTo(ctx: CanvasRenderingContext2D, size: number): void {
    const s: number = size / AppConstants.GLYPH_SIZE;
    ctx.setTransform(s, 0, 0, -s, 0, size - s * GlyphTransform.OFFSET_Y);
  }

  /** 画布坐标（vp）→ 字形坐标 */
  static toGlyph(x: number, y: number, size: number): number[] {
    const s: number = size / AppConstants.GLYPH_SIZE;
    return [x / s, (size - y) / s - GlyphTransform.OFFSET_Y];
  }

  /**
   * 字形坐标 → 画布坐标（`toGlyph` 的逆运算，与 `applyTo` 的变换同一套）。
   *
   * 练习页的笔迹一律以**字形坐标**保存，绘制时才投影回屏幕 —— 这样折叠/旋转/
   * 拖分屏条改了板面边长，写到一半的那一笔会跟着正确缩放，既不用清空重来，
   * 也不会错位。往返一致性由 tools/test-layout.mjs 断言。
   */
  static fromGlyph(gx: number, gy: number, size: number): number[] {
    const s: number = size / AppConstants.GLYPH_SIZE;
    return [gx * s, size - (gy + GlyphTransform.OFFSET_Y) * s];
  }
}
