/**
 * 主题：练字本的浅色与深色两套调色板。
 *
 * 语义不变，只是“纸”和“墨”互换：
 * - 浅色：纸 #FAFAF7，墨 #23211E，朱砂 #C4392A
 * - 深色：纸 #17171A（砚/黑板），墨 #E9E6E0（骨白，像粉笔字），朱砂提亮
 *
 * 组件与画布都通过 AppConstants.COLOR_* 取值（getter 委托到这里），
 * 切换模式只需 Theme.setDark + 一次重绘。
 */
export class Palette {
  pageBg: string = '';
  cardBg: string = '';
  hairline: string = '';
  textPrimary: string = '';
  textSecondary: string = '';
  /** 墨色填充（主动作按钮底）与已写好的笔画 */
  ink: string = '';
  /** 墨色填充上的文字 */
  onInk: string = '';
  /** 朱砂：唯一强调色（正在写的那一笔/成功/选中） */
  vermilion: string = '';
  gridLine: string = '';
  gridBorder: string = '';
  guideFaint: string = '';
  guideActive: string = '';
}

const LIGHT: Palette = {
  pageBg: '#FAFAF7',
  cardBg: '#FFFFFF',
  hairline: '#E4E1D9',
  textPrimary: '#23211E',
  textSecondary: '#7A766E',
  ink: '#23211E',
  onInk: '#FFFFFF',
  vermilion: '#C4392A',
  gridLine: '#A9C7B3',
  gridBorder: '#86AE92',
  guideFaint: '#E7E4DD',
  guideActive: '#EBC7BE'
};

const DARK: Palette = {
  pageBg: '#17171A',
  cardBg: '#202024',
  hairline: '#33333A',
  textPrimary: '#E9E6E0',
  textSecondary: '#98948C',
  ink: '#E9E6E0',
  onInk: '#17171A',
  vermilion: '#DE5A3C',
  gridLine: '#3F6350',
  gridBorder: '#557F64',
  guideFaint: '#2C2C31',
  guideActive: '#5C3129'
};

export class Theme {
  private static dark: boolean = false;

  static setDark(dark: boolean): void {
    Theme.dark = dark;
  }

  static isDark(): boolean {
    return Theme.dark;
  }

  static p(): Palette {
    return Theme.dark ? DARK : LIGHT;
  }
}
