import { common } from '@kit.AbilityKit';
import { AppConstants } from '../../../common/constants/AppConstants';
import { RawFile } from '../../../common/utils/RawFile';
import { Logger } from '../../../common/utils/Logger';

/**
 * 隐私政策页：正文与商店用文本同源（rawfile/licenses/PRIVACY-POLICY.txt），
 * 避免两处维护出偏差。
 */
@Component
export struct PrivacyPage {
  @State policy: string = '';
  @State loaded: boolean = false;
  /** 深浅模式切换时重建（颜色 getter 重新求值） */
  @StorageProp('colorModeTick') @Watch('onThemeChanged') colorModeTick: number = 0;
  @State themeVersion: number = 0;

  private onThemeChanged(): void {
    this.themeVersion++;
  }

  aboutToAppear(): void {
    const ctx: common.Context | undefined = this.getUIContext().getHostContext();
    if (ctx === undefined) {
      Logger.error('拿不到 HostContext，隐私政策无法加载');
      return;
    }
    RawFile.readText(ctx, 'licenses/PRIVACY-POLICY.txt')
      .then((text: string) => {
        this.policy = text;
        this.loaded = true;
      })
      .catch((err: Error) => {
        Logger.error(`隐私政策加载失败：${err.message}`);
      });
  }

  build() {
    NavDestination() {
      Column() {
        if (!this.loaded) {
          Column() {
            LoadingProgress().width(36).height(36).color(AppConstants.COLOR_INK)
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          Scroll() {
            Text(this.policy)
              .fontSize(14)
              .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
              .lineHeight(23)
              .width('100%')
              // 宽屏上限：一行 1400vp 的字没法读（Scroll 的 align 会自动居中）
              .constraintSize({ maxWidth: AppConstants.TEXT_MAX_WIDTH })
              .padding({ top: 4, bottom: 16 })
          }
          .layoutWeight(1)
          .scrollBar(BarState.Auto)
          .align(Alignment.Top)
        }
      }
      .width('100%')
      .height('100%')
      .padding({ left: 18, right: 18 })
    }
    .title('隐私政策')
    .backgroundColor(AppConstants.COLOR_PAGE_BG)
  }
}
