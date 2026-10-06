import { AbilityConstant, ConfigurationConstant, UIAbility, Want, Configuration } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Theme } from '../common/constants/Theme';

const TAG: string = 'EntryAbility';

export default class EntryAbility extends UIAbility {
  onCreate(_want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    const mode: ConfigurationConstant.ColorMode | undefined = this.context.config.colorMode;
    if (mode !== undefined) {
      this.applyColorMode(mode);
    }
    hilog.info(0x0000, TAG, '字苗启动（%{public}s）', Theme.isDark() ? '深色' : '浅色');
  }

  /** 系统深浅色切换：换调色板并通知界面重建/重绘 */
  onConfigurationUpdate(newConfig: Configuration): void {
    if (newConfig.colorMode !== undefined) {
      this.applyColorMode(newConfig.colorMode);
      AppStorage.setOrCreate('colorModeTick', Date.now());
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (err: BusinessError) => {
      if (err.code) {
        hilog.error(0x0000, TAG, '加载首页失败: %{public}s', JSON.stringify(err));
      }
    });
  }

  private applyColorMode(mode: ConfigurationConstant.ColorMode): void {
    Theme.setDark(mode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
  }
}
