/**
 * 全局常量：颜色、尺寸、动画参数。
 */
export class AppConstants {
  /** 笔画数据的坐标系边长（Make Me a Hanzi 基准） */
  static readonly GLYPH_SIZE: number = 1024;

  // ---- 颜色：练字本 ----
  // 纸
  static readonly COLOR_PAGE_BG: string = '#FAFAF7';
  static readonly COLOR_CARD_BG: string = '#FFFFFF';
  /** 发丝线（分隔/描边，代替阴影与厚边框） */
  static readonly COLOR_HAIRLINE: string = '#E4E1D9';
  // 墨
  static readonly COLOR_TEXT_PRIMARY: string = '#23211E';
  static readonly COLOR_TEXT_SECONDARY: string = '#7A766E';
  /** 墨色填充（主动作按钮） */
  static readonly COLOR_INK: string = '#23211E';
  // 朱砂（唯一强调色）：只用于“正在写的这一笔”和成功反馈
  static readonly COLOR_VERMILION: string = '#C4392A';
  // 练字格绿（作业本上那个绿）
  static readonly COLOR_GRID_LINE: string = '#A9C7B3';
  static readonly COLOR_GRID_BORDER: string = '#86AE92';

  /** 已写好的笔画（墨） */
  static readonly COLOR_STROKE_DONE: string = '#23211E';
  /** 正在书写的那一笔（朱砂） */
  static readonly COLOR_STROKE_ANIM: string = '#C4392A';

  // ---- 练习页：描红 ----
  /** 淡灰底图（整字） */
  static readonly COLOR_GUIDE_FAINT: string = '#E7E4DD';
  /** 底图中当前要写的那一笔：淡朱底，预告这一笔会用朱砂写 */
  static readonly COLOR_GUIDE_ACTIVE: string = '#EBC7BE';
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
