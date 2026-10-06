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
}
