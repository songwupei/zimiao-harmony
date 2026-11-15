import { AppConstants } from '../constants/AppConstants';

/**
 * 笔顺动画的时长计算（纯函数，供 StrokeCanvas 和离线测试共用）。
 *
 * 先按中线长度算基础时长（350–1100ms），再除以配速；
 * 最后再钳一次 200–2400ms —— 2× 的短笔不会一闪而过，0.5× 的长笔不会拖太久。
 *
 * 不 import 任何 @kit、不碰 Canvas，`tools/test-anim.mjs` 可以离线断言。
 */
export class AnimTiming {
  static strokeDuration(medianLen: number, speed: number): number {
    const base: number = Math.min(AppConstants.ANIM_MAX_MS,
      Math.max(AppConstants.ANIM_MIN_MS, medianLen * AppConstants.ANIM_MS_PER_UNIT));
    const scaled: number = base / Math.max(0.25, speed);
    return Math.round(Math.min(AppConstants.ANIM_SCALED_MAX_MS,
      Math.max(AppConstants.ANIM_SCALED_MIN_MS, scaled)));
  }
}
