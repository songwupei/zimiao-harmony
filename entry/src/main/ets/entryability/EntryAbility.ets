import { AbilityConstant, ConfigurationConstant, UIAbility, Want, Configuration } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { ThemeSettings } from '../common/utils/ThemeSettings';

const TAG: string = 'EntryAbility';

/**
 * 应用入口：主题模式在这里定下来。
 *
 * 主题有两条来源：
 *   - 用户选择（preferences，`ThemeSettings`）优先；
 *   - 没选（system）时才跟随 `context.config.colorMode`。
 *
 * 强制浅/深要在 `loadContent` 之前 `setColorMode`，否则首帧会先按系统色
 * 建一遍再跳；系统栏图标颜色是窗口属性，得单独设（黑底黑图标就是漏了这步）。
 */
export default class EntryAbility extends UIAbility {
  private mainWindow: window.Window | undefined = undefined;

  onCreate(_want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    // 首帧就要用对调色板，别先闪一下系统色
    const mode: string = ThemeSettings.read(this.context);
    const dark: boolean = ThemeSettings.darkForMode(mode, this.systemDark());
    ThemeSettings.applyPalette(dark);
    hilog.info(0x0000, TAG, '字苗启动（主题 %{public}s / %{public}s）',
      mode, dark ? '深色' : '浅色');
  }

  /** 系统深浅色变化：跟随系统时才真的换；固定浅/深时这里只是确认当前选择 */
  onConfigurationUpdate(newConfig: Configuration): void {
    if (newConfig.colorMode === undefined) {
      return;
    }
    const dark: boolean = ThemeSettings.darkForMode(ThemeSettings.cached(),
      newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    ThemeSettings.applyPalette(dark);
    this.applySystemBars(dark);
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    try {
      this.mainWindow = windowStage.getMainWindowSync();
    } catch (err) {
      hilog.warn(0x0000, TAG, '拿不到主窗口，系统栏颜色先不设: %{public}s',
        JSON.stringify(err));
    }

    // 必须在 loadContent 之前：让系统组件也按用户选择建，而不是先按系统色
    try {
      ThemeSettings.applyColorMode(this.context, ThemeSettings.cached());
    } catch (err) {
      hilog.error(0x0000, TAG, '切换应用主题失败: %{public}s', JSON.stringify(err));
    }

    const dark: boolean = ThemeSettings.darkForMode(ThemeSettings.cached(), this.systemDark());
    this.applySystemBars(dark);

    windowStage.loadContent('pages/Index', (err: BusinessError) => {
      if (err.code) {
        hilog.error(0x0000, TAG, '加载首页失败: %{public}s', JSON.stringify(err));
        return;
      }
      // loadContent 回调时窗口尺寸/系统栏已就位，再刷一次，盖掉启动瞬间的默认色
      this.applySystemBars(ThemeSettings.darkForMode(ThemeSettings.cached(), this.systemDark()));
    });
  }

  onWindowStageDestroy(): void {
    this.mainWindow = undefined;
  }

  /** 系统当前是不是深色（只在“跟随系统”时有意义） */
  private systemDark(): boolean {
    const mode: ConfigurationConstant.ColorMode | undefined = this.context.config.colorMode;
    return mode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
  }

  /**
   * 系统栏（状态栏/导航条）的底色与图标色。
   * 强制深色但系统是浅色时，不设这里就会黑底黑图标。
   */
  private applySystemBars(dark: boolean): void {
    const win: window.Window | undefined = this.mainWindow;
    if (win === undefined) {
      return;
    }
    const bg: string = dark ? '#17171A' : '#FAFAF7';
    const fg: string = dark ? '#FFFFFF' : '#000000';
    win.setWindowSystemBarProperties({
      statusBarColor: bg,
      statusBarContentColor: fg,
      navigationBarColor: bg,
      navigationBarContentColor: fg
    }).catch((err: BusinessError) => {
      hilog.warn(0x0000, TAG, '设置系统栏颜色失败: %{public}s', JSON.stringify(err));
    });
  }
}
