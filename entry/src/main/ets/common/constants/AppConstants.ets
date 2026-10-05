/**
 * 全局常量：颜色、尺寸、动画参数。
 */
export class AppConstants {
  /** 笔画数据的坐标系边长（Make Me a Hanzi 基准） */
  static readonly GLYPH_SIZE: number = 1024;

  // ---- 颜色 ----
  static readonly COLOR_PAGE_BG: string = '#F7F5F2';
  static readonly COLOR_CARD_BG: string = '#FFFFFF';
  static readonly COLOR_CARD_BORDER: string = '#EDEAE5';
  static readonly COLOR_TEXT_PRIMARY: string = '#2B2B2B';
  static readonly COLOR_TEXT_SECONDARY: string = '#8A8A8A';
  static readonly COLOR_ACCENT: string = '#C0392B';
  /** 静态笔画的墨色 */
  static readonly COLOR_STROKE_DONE: string = '#2B2B2B';
  /** 正在书写的那一笔 */
  static readonly COLOR_STROKE_ANIM: string = '#C0392B';
  static readonly COLOR_GRID_LINE: string = '#E3E3E3';
  static readonly COLOR_GRID_BORDER: string = '#C9C9C9';

  // ---- 练习页 ----
  /** 淡灰底图（整字） */
  static readonly COLOR_GUIDE_FAINT: string = '#E8E5E0';
  /** 底图中当前要写的那一笔，稍深一点做提示 */
  static readonly COLOR_GUIDE_ACTIVE: string = '#B9B2A6';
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
  /** 默认播放速度倍率 */
  static readonly DEFAULT_SPEED: number = 1;
}
