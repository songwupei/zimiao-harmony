import { Theme } from './Theme';

/**
 * 全局常量：颜色、尺寸、动画参数。
 *
 * 颜色全部走 Theme 的调色板（getter），深浅两套在 Theme.ets 里定义；
 * 组件与画布照常读 COLOR_*，切换模式后重绘即可生效。
 */
export class AppConstants {
  /** 笔画数据的坐标系边长（Make Me a Hanzi 基准） */
  static readonly GLYPH_SIZE: number = 1024;

  // ---- 颜色（练字本语义：纸 / 墨 / 朱砂 / 练字格绿）----
  static get COLOR_PAGE_BG(): string {
    return Theme.p().pageBg;
  }

  static get COLOR_CARD_BG(): string {
    return Theme.p().cardBg;
  }

  /** 发丝线（分隔/描边，代替阴影与厚边框） */
  static get COLOR_HAIRLINE(): string {
    return Theme.p().hairline;
  }

  static get COLOR_TEXT_PRIMARY(): string {
    return Theme.p().textPrimary;
  }

  static get COLOR_TEXT_SECONDARY(): string {
    return Theme.p().textSecondary;
  }

  /** 墨色填充（主动作按钮） */
  static get COLOR_INK(): string {
    return Theme.p().ink;
  }

  /** 墨色填充上的文字 */
  static get COLOR_ON_INK(): string {
    return Theme.p().onInk;
  }

  /** 朱砂（唯一强调色）：只用于“正在写的这一笔”和成功反馈 */
  static get COLOR_VERMILION(): string {
    return Theme.p().vermilion;
  }

  static get COLOR_GRID_LINE(): string {
    return Theme.p().gridLine;
  }

  static get COLOR_GRID_BORDER(): string {
    return Theme.p().gridBorder;
  }

  /** 已写好的笔画（墨） */
  static get COLOR_STROKE_DONE(): string {
    return Theme.p().ink;
  }

  /** 正在书写的那一笔（朱砂） */
  static get COLOR_STROKE_ANIM(): string {
    return Theme.p().vermilion;
  }

  // ---- 练习页：描红 ----
  /** 淡灰底图（整字） */
  static get COLOR_GUIDE_FAINT(): string {
    return Theme.p().guideFaint;
  }

  /** 底图中当前要写的那一笔：淡朱底，预告这一笔会用朱砂写 */
  static get COLOR_GUIDE_ACTIVE(): string {
    return Theme.p().guideActive;
  }

  /** 用户笔迹线宽（字形单位） */
  static readonly PRACTICE_INK_WIDTH: number = 34;

  // ---- 汉字列表 ----
  static readonly LIST_COLUMNS: number = 6;

  // ---- 动画 ----
  /** 帧间隔（毫秒），约 60fps */
  static readonly FRAME_INTERVAL_MS: number = 16;
  /** 单笔时长上下限（毫秒） */
  static readonly ANIM_MIN_MS: number = 350;
  static readonly ANIM_MAX_MS: number = 1100;
  /** 中线长度（字形单位）换算成毫秒的系数 */
  static readonly ANIM_MS_PER_UNIT: number = 1.2;
  /** 进度超过该值就直接整笔落墨，抹掉遮罩前缘的毛刺 */
  static readonly ANIM_SNAP_PROGRESS: number = 0.93;
  /** 动画遮罩带宽上限（字形单位）：盖住笔画轮廓即可，太宽会提前露出笔尖 */
  static readonly STROKE_BAND_WIDTH: number = 150;
  /** 动画遮罩带宽下限：再小的点也要有可见的运笔过程 */
  static readonly STROKE_BAND_MIN_WIDTH: number = 64;
  /** 写完一笔后朱砂淡出的时长（毫秒）：10 = 几乎瞬切，调大则更"落墨" */
  static readonly ANIM_SETTLE_MS: number = 10;
  /** 默认播放速度倍率 */
  static readonly DEFAULT_SPEED: number = 1;
}
