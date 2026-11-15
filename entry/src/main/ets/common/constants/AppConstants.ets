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

  // ---- 断点与分栏（折叠屏 / 平板适配，见 NOTES.md）----
  /**
   * 宽屏阈值：窗口**宽和高都**达到这个数才算大屏。
   *
   * 真机档位实测（`Emulator -screenProfileList -details` 的 px/density 换算成 vp）：
   *   折叠屏展开 707~717 × 773~799 → 宽屏
   *   Pura X Max 展开 940×665、MatePad Pro 11 1137×711、Pro 13 1440×960 → 宽屏
   *   手机横屏 744×440、折叠外屏 346×801、半折 ~712×400 → 都不是
   *
   * 只看宽度会误伤手机横屏；只看 deviceType 没有意义（折叠屏也是 phone）。
   */
  static readonly BP_WIDE_VP: number = 600;
  /** 宽屏判据的高度下限（见上） */
  static readonly BP_MIN_HEIGHT_VP: number = 600;

  /**
   * Split 的导航栏宽度与内容区最小宽度。**两者之和必须 ≤ BP_WIDE_VP**：
   * 若超过窗口宽，Navigation 会自己降级回 Stack，而我们的断点还以为在宽屏 ——
   * 状态分裂，现象是「明明是宽屏却还是单栏」。这条不变量由
   * tools/test-layout.mjs 守着，别随手调大。
   * 280 也落在默认 navBarWidthRange（240~432）之内。
   */
  static readonly NAV_BAR_WIDTH: number = 280;
  static readonly NAV_MIN_CONTENT_WIDTH: number = 280;

  /**
   * 「这个页面够不够摆左右两栏」用的是**页面自己的实测尺寸**，不是窗口尺寸。
   *
   * 取 840 是算过账的：右侧控制区 ~320vp + 间距，再留 500 给田字格，
   * 合计约 840。低于这个数，双栏里的田字格（~480）反而比单栏居中
   * （~520）还小，只是白白把眼睛拉远 —— 那就不如老实单栏。
   *
   * 于是实际效果：**折叠屏展开（Split 后内容区只有 ~430vp）走单栏**，
   * 只有横屏平板（内容区 857/1160vp）才摆两栏。高度下限 500 顺带挡住
   * 手机横屏（744×440）。
   */
  static readonly PANE_MIN_WIDTH: number = 840;
  static readonly PANE_MIN_HEIGHT: number = 500;
  /** 双栏时右侧控制区的宽度 */
  static readonly PANE_PANEL_WIDTH: number = 320;
  /**
   * 双栏时整块内容的宽度上限 = 板面满格 + 两侧留白 + 控制区。
   * 不设的话，1440vp 的平板上板面居中、控制区贴在另一边，中间空一大块 ——
   * 板面和控制是配套的，得挨着。
   */
  static readonly TWO_PANE_MAX_WIDTH: number = 888;

  // ---- 汉字列表 ----
  /** 列表左右内边距：列数按「盒子宽 − 2×这个值」算，改这里两处一起变 */
  static readonly LIST_PADDING: number = 12;
  /** 还没量到宽度时的默认列数（手机值，量到之后立刻被真值替换） */
  static readonly LIST_COLUMNS_DEFAULT: number = 6;
  /** 列数下限：导航栏被拖到最窄（240vp）时还剩 4 列，不至于碎成一条 */
  static readonly LIST_COLUMNS_MIN: number = 4;
  /** 列数上限：再多字就碎得看不清了 */
  static readonly LIST_COLUMNS_MAX: number = 12;
  /** 格子边长目标：手机列表 336vp 宽时正好 6 列 × 56vp（回归锚点在 tools/test-layout.mjs） */
  static readonly LIST_CELL_TARGET: number = 56;
  /** 格子边长上限：超了就居中留白，不摊成巨格（展开态实测过 118vp 的巨格） */
  static readonly LIST_CELL_MAX: number = 68;
  /** 字号 / 格子边长：原设计 30/56，宽屏同比例放大 */
  static readonly LIST_FONT_RATIO: number = 30 / 56;
  static readonly LIST_FONT_MIN: number = 20;
  static readonly LIST_FONT_MAX: number = 34;
  /**
   * 字帖整块的宽度上限 = 最大列数 × 最大格子 + 左右内边距
   * （12 × 68 + 24 = 840，由 tools/test-layout.mjs 断言这个等式）。
   * 超过就居中留白 —— 一整页方格的「纸」比铺满 1440vp 的巨格好看。
   */
  static readonly LIST_MAX_WIDTH: number = 840;

  // ---- 田字格（详情 / 练习）----
  /** 板面占可用空间的比例 */
  static readonly BOARD_FILL: number = 0.94;
  /** 板面长边上限：再大就只剩空旷，写字的手也够不着 */
  static readonly BOARD_MAX: number = 520;
  /** 板面长边下限（小窗口里也不硬撑，见 LayoutMath.boardSide） */
  static readonly BOARD_MIN: number = 140;
  /**
   * 详情/练习页单栏时整块内容的宽度上限（板面 520 + 余量）。
   * 宽屏上不铺满：一块居中的「纸」比铺满 1440vp 的按钮好看也好点。
   */
  static readonly CONTENT_MAX_WIDTH: number = 560;

  // ---- 正文行宽（关于 / 隐私）----
  /** 许可全文两万多字符，1400vp 宽的一行没法读 */
  static readonly TEXT_MAX_WIDTH: number = 720;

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
  /** 配速档位：详情页四段控件；默认 1× */
  static readonly ANIM_SPEED_LEVELS: number[] = [0.5, 1, 1.5, 2];
  /** 配速换算后的时长上下限：2× 短笔别一闪而过，0.5× 长笔别拖太久 */
  static readonly ANIM_SCALED_MIN_MS: number = 200;
  static readonly ANIM_SCALED_MAX_MS: number = 2400;
}
