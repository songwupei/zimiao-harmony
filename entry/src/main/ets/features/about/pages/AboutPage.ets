import { bundleManager, common } from '@kit.AbilityKit';
import { AppConstants } from '../../../common/constants/AppConstants';
import { RawFile } from '../../../common/utils/RawFile';
import { Logger } from '../../../common/utils/Logger';

/** 关于页路由参数（无字段，仅为满足 pushPathByName 的 Object 参数） */
export class AboutRouteParam {
}

/**
 * 关于页：版本信息 + 数据来源与改动说明，附 Arphic Public License、
 * Unicode License 与 LGPL-3.0 全文（许可要求随分发提供，文本在 rawfile/licenses/）。
 */
@Component
export struct AboutPage {
  @Consume('navStack') navStack: NavPathStack;
  @State notice: string = '';
  @State dictNotice: string = '';
  @State license: string = '';
  @State unicodeLicense: string = '';
  @State lgpl: string = '';
  @State loaded: boolean = false;
  /** 版本号读的是打包配置，避免升级时漏改这里 */
  @State versionName: string = '';
  /** 深浅模式切换时重建 */
  @StorageProp('colorModeTick') @Watch('onThemeChanged') colorModeTick: number = 0;
  @State themeVersion: number = 0;

  private onThemeChanged(): void {
    this.themeVersion++;
  }

  aboutToAppear(): void {
    try {
      const info: bundleManager.BundleInfo =
        bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      this.versionName = info.versionName;
    } catch (err) {
      Logger.error(`版本号读取失败：${(err as Error).message}`);
    }

    const ctx: common.Context | undefined = this.getUIContext().getHostContext();
    if (ctx === undefined) {
      Logger.error('拿不到 HostContext，许可文本无法加载');
      return;
    }
    Promise.all([
      RawFile.readText(ctx, 'licenses/STROKE-DATA-NOTICE.txt'),
      RawFile.readText(ctx, 'licenses/ARPHICPL.TXT'),
      RawFile.readText(ctx, 'licenses/DICTIONARY-NOTICE.txt'),
      RawFile.readText(ctx, 'licenses/UNICODE-LICENSE.txt'),
      RawFile.readText(ctx, 'licenses/LGPL.txt')
    ])
      .then((texts: string[]) => {
        this.notice = texts[0];
        this.license = texts[1];
        this.dictNotice = texts[2];
        this.unicodeLicense = texts[3];
        this.lgpl = texts[4];
        this.loaded = true;
      })
      .catch((err: Error) => {
        Logger.error(`许可文本加载失败：${err.message}`);
      });
  }

  @Builder
  sectionTitle(text: string) {
    Text(text)
      .fontSize(15)
      .fontWeight(FontWeight.Medium)
      .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
      .width('100%')
      .margin({ top: 18, bottom: 8 })
  }

  build() {
    NavDestination() {
      Column() {
        Row() {
          Text('字苗')
            .fontSize(28)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
          Text('汉字笔顺学习')
            .fontSize(13)
            .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
            .margin({ left: 10, top: 10 })
        }
        .width('100%')
        // 页眉与下面的正文同宽，宽屏上不会出现「页眉在左、正文居中」的错位
        .constraintSize({ maxWidth: AppConstants.TEXT_MAX_WIDTH })

        Row() {
          Text(`版本 ${this.versionName}`)
            .fontSize(12)
            .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
          Text('隐私政策')
            .fontSize(12)
            .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
            .margin({ left: 14 })
            .padding({ top: 2, bottom: 2, left: 2, right: 2 })
            .onClick(() => {
              this.navStack.pushPathByName('Privacy', new AboutRouteParam());
            })
        }
        .width('100%')
        .constraintSize({ maxWidth: AppConstants.TEXT_MAX_WIDTH })
        .margin({ top: 4 })

        if (!this.loaded) {
          Column() {
            LoadingProgress().width(36).height(36).color(AppConstants.COLOR_INK)
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          // 整块内容一起滚 —— 两份来源说明 + 三份许可全文（Arphic、Unicode、LGPL）
          // 加起来两万多字符，分开滚会把后面的挤出屏幕。
          Scroll() {
            Column() {
              this.sectionTitle('笔画数据来源与改动说明')
              Text(this.notice)
                .fontSize(12)
                .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
                .lineHeight(18)
                .width('100%')
                .padding({ left: 12, top: 2, bottom: 2 })
                .border({ width: { left: 2 }, color: AppConstants.COLOR_HAIRLINE })

              this.sectionTitle('部首、拼音、规范级别、简释、组词与名句数据来源')
              Text(this.dictNotice)
                .fontSize(12)
                .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
                .lineHeight(18)
                .width('100%')
                .padding({ left: 12, top: 2, bottom: 2 })
                .border({ width: { left: 2 }, color: AppConstants.COLOR_HAIRLINE })

              this.sectionTitle('Arphic Public License 全文')
              Text(this.license)
                .fontSize(11)
                .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
                .lineHeight(16)
                .width('100%')
                .padding({ left: 12, top: 2, bottom: 2 })
                .border({ width: { left: 2 }, color: AppConstants.COLOR_HAIRLINE })

              this.sectionTitle('Unicode License 全文（Unihan 数据）')
              Text(this.unicodeLicense)
                .fontSize(11)
                .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
                .lineHeight(16)
                .width('100%')
                .padding({ left: 12, top: 2, bottom: 2 })
                .border({ width: { left: 2 }, color: AppConstants.COLOR_HAIRLINE })

              this.sectionTitle('LGPL-3.0 全文')
              Text(this.lgpl)
                .fontSize(11)
                .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
                .lineHeight(16)
                .width('100%')
                .padding({ left: 12, top: 2, bottom: 2 })
                .border({ width: { left: 2 }, color: AppConstants.COLOR_HAIRLINE })
            }
            .width('100%')
            // 宽屏上限：两份许可全文两万多字符，一行 1400vp 没法读
            //（Scroll 的 align(Alignment.Top) 是水平居中的，会自动居中）
            .constraintSize({ maxWidth: AppConstants.TEXT_MAX_WIDTH })
          }
          .layoutWeight(1)
          .scrollBar(BarState.Auto)
          .align(Alignment.Top)
          .margin({ bottom: 12 })
        }
      }
      .width('100%')
      .height('100%')
      .padding({ left: 16, right: 16, top: 8 })
    }
    .title('关于')
    .backgroundColor(AppConstants.COLOR_PAGE_BG)
  }
}
