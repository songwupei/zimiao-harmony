import { common } from '@kit.AbilityKit';
import { ComponentContent } from '@kit.ArkUI';
import { AppConstants } from '../common/constants/AppConstants';
import { PrivacyConsent } from '../common/utils/PrivacyConsent';
import { Breakpoints } from '../common/utils/Breakpoints';
import { CharListPage } from '../features/char-list/pages/CharListPage';
import { CharDetailPage, CharRouteParam } from '../features/char-detail/pages/CharDetailPage';
import { PracticePage } from '../features/practice/pages/PracticePage';
import { TracePage } from '../features/trace/pages/TracePage';
import { AboutPage } from '../features/about/pages/AboutPage';
import { PrivacyPage } from '../features/about/pages/PrivacyPage';
import { SettingsPage } from '../features/settings/pages/SettingsPage';
import { PrivacyGate } from '../features/privacy/components/PrivacyGate';

/**
 * 分栏时右栏的空态：栈空就显示这句，不是一片空白。
 *
 * 必须是**全局** @Builder —— `wrapBuilder` 要的是函数值，struct 的成员
 * builder 拿不出来（ArkTS 里成员方法不能这么当值传）。
 */
@Builder
function guidePlaceholder() {
  Column() {
    Text('从左边挑一个字')
      .fontSize(17)
      .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
    Text('选中后这里显示笔顺，也能进练习')
      .fontSize(13)
      .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
      .margin({ top: 10 })
  }
  .width('100%')
  .height('100%')
  .justifyContent(FlexAlign.Center)
}

/**
 * 首页：隐私政策闸门 + Navigation 路由壳。
 * 未同意隐私政策（首启/政策改版后）只渲染 PrivacyGate，主界面不构建。
 * 路由表（汉字相关路由参数统一用 CharRouteParam）：
 *   CharDetail — 汉字详情（笔顺动画）
 *   Practice   — 手写练习（逐笔打分）
 *   Trace      — 整字描红（没有分笔笔顺数据的扩展字）
 *   Settings   — 设置（字库范围开关）
 *   About      — 关于 / 开源许可
 *
 * 宽屏（折叠屏展开 / 平板）：Navigation 用 Split，字表常驻左栏、详情在右栏。
 * 判据来自 Breakpoints（window API，见 NOTES.md 一之三）。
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
  /** 窗口够不够宽屏 —— Breakpoints 广播（阈值见 AppConstants.BP_WIDE_VP） */
  @StorageProp('layoutWide') layoutWide: boolean = false;
  /** 右栏空态（Split 时栈空显示它）。深浅模式切换要重建，否则颜色停在旧主题 */
  private placeholder: ComponentContent<Object> | undefined = undefined;

  aboutToAppear(): void {
    const ctx: common.Context | undefined = this.getUIContext().getHostContext();
    this.agreed = ctx !== undefined && PrivacyConsent.isAgreed(ctx);
    // 断点广播从这里起（要 UI 上下文才能拿窗口）。各页面自己用
    // @StorageProp('layoutWide') 消费。
    if (ctx !== undefined) {
      Breakpoints.attach(ctx);
    }
    this.placeholder = new ComponentContent(this.getUIContext(), wrapBuilder(guidePlaceholder));
  }

  aboutToDisappear(): void {
    Breakpoints.detach();
    this.placeholder = undefined;
  }

  private onThemeChanged(): void {
    this.themeVersion++;
    // 空态是 ComponentContent，不在本组件的树里，得重新造一个才换色
    this.placeholder = new ComponentContent(this.getUIContext(), wrapBuilder(guidePlaceholder));
  }

  @Builder
  pageMap(name: string, param: object) {
    if (name === 'CharDetail') {
      CharDetailPage({ char: (param as CharRouteParam).char })
    } else if (name === 'Practice') {
      PracticePage({ char: (param as CharRouteParam).char })
    } else if (name === 'Trace') {
      TracePage({ char: (param as CharRouteParam).char })
    } else if (name === 'Settings') {
      SettingsPage()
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
      // 显式跟着**我们的断点**走，不用 NavigationMode.Auto：Auto 的判据是
      // 「窗口宽 > navBarWidth + minContentWidth」，和 BP_WIDE_VP 不等价，
      // 会出现「Navigation 以为在 Stack、我们的布局以为在宽屏」的分裂状态。
      .mode(this.layoutWide ? NavigationMode.Split : NavigationMode.Stack)
      .navBarWidth(AppConstants.NAV_BAR_WIDTH)
      .minContentWidth(AppConstants.NAV_MIN_CONTENT_WIDTH)
      // 栈空时右栏显示引导，而不是一片空白
      .splitPlaceholder(this.placeholder)
      // 折叠/展开时 Stack↔Split 的切换有过渡，不是硬跳
      .enableModeChangeAnimation(true)
      .navDestination(this.pageMap)
      .backgroundColor(AppConstants.COLOR_PAGE_BG)
    } else {
      PrivacyGate({ onAgree: () => { this.agreed = true; } })
    }
  }
}
