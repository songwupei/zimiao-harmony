import { common } from '@kit.AbilityKit';
import { AppConstants } from '../common/constants/AppConstants';
import { PrivacyConsent } from '../common/utils/PrivacyConsent';
import { CharListPage } from '../features/char-list/pages/CharListPage';
import { CharDetailPage, CharRouteParam } from '../features/char-detail/pages/CharDetailPage';
import { PracticePage } from '../features/practice/pages/PracticePage';
import { AboutPage } from '../features/about/pages/AboutPage';
import { PrivacyPage } from '../features/about/pages/PrivacyPage';
import { PrivacyGate } from '../features/privacy/components/PrivacyGate';

/**
 * 首页：隐私政策闸门 + Navigation 路由壳。
 * 未同意隐私政策（首启/政策改版后）只渲染 PrivacyGate，主界面不构建。
 * 路由表（汉字相关路由参数统一用 CharRouteParam）：
 *   CharDetail — 汉字详情（笔顺动画）
 *   Practice   — 手写练习
 *   About      — 关于 / 开源许可
 */
@Entry
@Component
struct Index {
  @Provide('navStack') navStack: NavPathStack = new NavPathStack();
  /** 已同意隐私政策。aboutToAppear 里同步读 preferences 定初值，首帧即分流，不闪主界面 */
  @State agreed: boolean = false;
  /** 深浅模式切换时重建 */
  @StorageProp('colorModeTick') @Watch('onThemeChanged') colorModeTick: number = 0;
  @State themeVersion: number = 0;

  aboutToAppear(): void {
    const ctx: common.Context | undefined = this.getUIContext().getHostContext();
    this.agreed = ctx !== undefined && PrivacyConsent.isAgreed(ctx);
  }

  private onThemeChanged(): void {
    this.themeVersion++;
  }

  @Builder
  pageMap(name: string, param: object) {
    if (name === 'CharDetail') {
      CharDetailPage({ char: (param as CharRouteParam).char })
    } else if (name === 'Practice') {
      PracticePage({ char: (param as CharRouteParam).char })
    } else if (name === 'About') {
      AboutPage()
    } else if (name === 'Privacy') {
      PrivacyPage()
    }
  }

  build() {
    if (this.agreed) {
      Navigation(this.navStack) {
        CharListPage()
      }
      .title('字苗')
      // 不用 Mini：Mini 标题栏自带返回按钮，根页面会多出一个没用的返回箭头。
      // 「关于」入口在列表页底部（menus 不给图标会渲染成空圆）。
      .titleMode(NavigationTitleMode.Full)
      .mode(NavigationMode.Stack)
      .navDestination(this.pageMap)
      .backgroundColor(AppConstants.COLOR_PAGE_BG)
    } else {
      PrivacyGate({ onAgree: () => { this.agreed = true; } })
    }
  }
}
