import { common } from '@kit.AbilityKit';
import { AppConstants } from '../../../common/constants/AppConstants';
import { RawFile } from '../../../common/utils/RawFile';
import { Logger } from '../../../common/utils/Logger';
import { PrivacyConsent } from '../../../common/utils/PrivacyConsent';

/**
 * 首次启动隐私政策门槛（《审核指南》7.5）：未同意前不进主界面。
 *
 * 2026-10-09 提审被打回："应用在首次启动、注册登录界面均未明确提示用户
 * 阅读隐私政策"。本应用无注册登录，补的就是这一道首启门槛。
 *
 * ## 三个决定
 *
 * 1. **门槛挡在首页之上，不同意就退出应用**。7.5 的通行做法：提示要在
 *    用户能用到任何功能之前出现，而且「不同意」要有实际后果 ——
 *    没有后果的同意页等于没有门槛。与「奁」的首启门槛同构。
 * 2. **「查看《隐私政策》全文」在同意之前**。读原文必须发生在表态之前，
 *    顺序不能反。字苗是纯离线应用、政策文本随包分发，所以**在应用内
 *    展开全文**（不是打开网页）；这也是「关于 → 隐私政策」读的同一份文本。
 * 3. **读失败 = 当作没同意**（见 PrivacyConsent.isAgreed）。弹窗再出现
 *    一次只是多一次打扰；反过来就是 7.5 被打回的那条。出错时朝安全方向倒。
 *
 * 刻意不做：默认勾选 / 倒计时 / 点遮罩关闭 /「继续使用即表示同意」。
 */
@Component
export struct PrivacyGate {
  /** 同意后回调（Index 负责切到主界面） */
  onAgree: () => void = () => {};
  /** false=门槛卡片，true=政策全文 */
  @State showingPolicy: boolean = false;
  @State policy: string = '';
  @State loaded: boolean = false;
  /** 深浅模式切换时重建 */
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

  private agree(): void {
    const ctx: common.Context | undefined = this.getUIContext().getHostContext();
    if (ctx === undefined) {
      // 拿不到上下文就没法记录同意——不放行，下次启动会再问
      Logger.error('拿不到 HostContext，同意无法记录');
      return;
    }
    PrivacyConsent.record(ctx)
      .then(() => {
        this.onAgree();
      })
      .catch((err: Error) => {
        // 落盘失败也放行本次——下次启动会重新弹，不因磁盘错误把用户挡在门外
        Logger.error(`同意状态落盘失败：${err.message}`);
        this.onAgree();
      });
  }

  private disagree(): void {
    const ctx: common.Context | undefined = this.getUIContext().getHostContext();
    if (ctx === undefined) {
      return;
    }
    (ctx as common.UIAbilityContext).terminateSelf()
      .catch((err: Error) => {
        Logger.error(`退出应用失败：${err.message}`);
      });
  }

  /** 门槛卡片：标题 + 欢迎语 + 要点摘要 + 全文入口 + 同意/不同意 */
  @Builder
  gateCard() {
    Column() {
      Text('隐私政策提示')
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
        .width('100%')

      Text('欢迎使用「字苗」。开始之前，请阅读并同意《隐私政策》。')
        .fontSize(14)
        .lineHeight(22)
        .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
        .width('100%')
        .margin({ top: 12 })

      Text('· 不收集、不上传任何个人信息：没有账号、没有统计、没有广告\n\n' +
        '· 不联网（未申请网络权限）；字库与笔画数据随安装包内置，' +
        '全部读写都在这台设备上\n\n' +
        '· 练习笔迹只在内存里做即时比对，不保存，离开页面即消失')
        .fontSize(13)
        .lineHeight(21)
        .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
        .width('100%')
        .margin({ top: 12 })

      Divider()
        .color(AppConstants.COLOR_HAIRLINE)
        .strokeWidth(1)
        .margin({ top: 16, bottom: 2 })
      Row() {
        Text('查看《隐私政策》全文')
          .fontSize(14)
          .fontColor(AppConstants.COLOR_VERMILION)
          .layoutWeight(1)
        Text('›')
          .fontSize(18)
          .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
      }
      .width('100%')
      .padding({ top: 12, bottom: 12 })
      .onClick(() => {
        this.showingPolicy = true;
      })

      Button('同意并继续')
        .type(ButtonType.Normal)
        .borderRadius(8)
        .fontSize(16)
        .fontColor(AppConstants.COLOR_ON_INK)
        .backgroundColor(AppConstants.COLOR_INK)
        .height(46)
        .width('100%')
        .onClick(() => {
          this.agree();
        })

      Button('不同意')
        .type(ButtonType.Normal)
        .borderRadius(8)
        .fontSize(15)
        .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
        .backgroundColor(Color.Transparent)
        .border({ width: 1, color: AppConstants.COLOR_HAIRLINE })
        .height(46)
        .width('100%')
        .margin({ top: 10 })
        .onClick(() => {
          this.disagree();
        })
    }
    .width('100%')
    // 宽屏上限：折叠屏展开/平板上不把卡片拉成一整条（父容器居中，见 build）
    .constraintSize({ maxWidth: AppConstants.GATE_CARD_MAX_WIDTH })
    .padding(20)
    .backgroundColor(AppConstants.COLOR_CARD_BG)
    .borderRadius(12)
    .border({ width: 1, color: AppConstants.COLOR_HAIRLINE })
  }

  /** 全文态：返回 + 政策全文（与「关于 → 隐私政策」同源） */
  @Builder
  policyView() {
    Column() {
      Stack() {
        Text('隐私政策')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
        Row() {
          Text('‹ 返回')
            .fontSize(14)
            .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
            .padding({ top: 4, bottom: 4, left: 2, right: 2 })
            .onClick(() => {
              this.showingPolicy = false;
            })
        }
        .width('100%')
        .justifyContent(FlexAlign.Start)
      }
      .width('100%')
      .height(48)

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
    .padding({ left: 18, right: 18, top: 8 })
  }

  build() {
    if (this.showingPolicy) {
      this.policyView()
    } else {
      Column() {
        this.gateCard()
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .padding({ left: 18, right: 18 })
      .backgroundColor(AppConstants.COLOR_PAGE_BG)
    }
  }
}
