import { common } from '@kit.AbilityKit';
import { AppConstants } from '../../../common/constants/AppConstants';
import { CharMeta, CharStrokeData, StrokeDataLoader } from '../../../common/utils/StrokeDataLoader';
import { Logger } from '../../../common/utils/Logger';
import { TianZiGe } from '../../../common/components/TianZiGe';
import { StrokeCanvas } from '../../../common/components/StrokeCanvas';

/** 路由参数：列表页 → 详情页 */
export class CharRouteParam {
  char: string;

  constructor(char: string) {
    this.char = char;
  }
}

/**
 * 汉字详情页：田字格 + 逐笔动画，配上一笔/下一笔、播放/重置控制。
 */
@Component
export struct CharDetailPage {
  @Consume('navStack') navStack: NavPathStack;
  char: string = '';

  /** 数据（就绪后才为 true；@State 只负责触发重建，数据本体在 dataRef） */
  @State loaded: boolean = false;
  @State failed: boolean = false;
  private dataRef: CharStrokeData = { strokes: [], medians: [] };

  /** 已静态绘制的笔画数 */
  @State drawn: number = 0;
  /** 正在书写的笔画序号（0 起），仅动画期间有意义 */
  @State current: number = 0;
  /** 自增 → 画布停止动画并清空顶层 */
  @State stopToken: number = 0;
  /** 自增 → 画布从 playFrom 开始播放 */
  @State playToken: number = 0;
  @State playFrom: number = 0;
  @State playing: boolean = false;
  /** 字头小注（拼音 / 部首） */
  @State pinyin: string = '';
  @State radical: string = '';

  private speed: number = AppConstants.DEFAULT_SPEED;
  /** 深浅模式切换时重建（颜色 getter 重新求值；画布由 StrokeCanvas 自己重绘） */
  @StorageProp('colorModeTick') @Watch('onThemeChanged') colorModeTick: number = 0;
  @State themeVersion: number = 0;

  private onThemeChanged(): void {
    this.themeVersion++;
  }

  aboutToAppear(): void {
    const ctx: common.Context | undefined = this.getUIContext().getHostContext();
    if (ctx === undefined) {
      Logger.error('拿不到 HostContext，笔画数据无法加载');
      this.failed = true;
      return;
    }
    StrokeDataLoader.get().loadChar(ctx, this.char)
      .then((d: CharStrokeData | undefined) => {
        if (d === undefined) {
          Logger.warn(`字库中没有「${this.char}」`);
          this.failed = true;
          return;
        }
        this.dataRef = d;
        const meta: CharMeta | undefined = StrokeDataLoader.get().getMeta(this.char);
        if (meta !== undefined) {
          this.pinyin = meta.pinyin;
          this.radical = meta.radical;
        }
        this.loaded = true;
      })
      .catch((err: Error) => {
        Logger.error(`加载「${this.char}」失败：${err.message}`);
        this.failed = true;
      });
  }

  private total(): number {
    return this.dataRef.strokes.length;
  }

  private play(): void {
    if (this.total() === 0) {
      return;
    }
    this.playing = true;
    this.drawn = 0;
    this.current = 0;
    this.stopToken++;
    this.playFrom = 0;
    this.playToken++;
  }

  private reset(): void {
    this.playing = false;
    this.drawn = 0;
    this.current = 0;
    this.stopToken++;
  }

  private prevStroke(): void {
    if (this.playing || this.drawn === 0) {
      return;
    }
    this.stopToken++;
    this.drawn--;
  }

  private nextStroke(): void {
    if (this.playing || this.drawn >= this.total()) {
      return;
    }
    this.stopToken++;
    this.drawn++;
  }

  build() {
    NavDestination() {
      Column() {
        if (this.failed) {
          Column() {
            Text('这个字暂时没有笔画数据').fontSize(16).fontColor(AppConstants.COLOR_TEXT_SECONDARY)
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else if (!this.loaded) {
          Column() {
            LoadingProgress().width(48).height(48).color(AppConstants.COLOR_INK)
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          // 字与格子整体在上部空间居中，留白上下均分
          Column() {
            // 字头小注：拼音 + 部首（像字典页眉）
            Row() {
              Text(this.pinyin)
                .fontSize(14)
                .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
                .layoutWeight(1)
              Text(this.radical.length > 0 ? `部首 ${this.radical}` : '')
                .fontSize(13)
                .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
            }
            .width('88%')
            .margin({ bottom: 6 })

            // 田字格 + 笔画两层画布
            Stack() {
              TianZiGe()
              StrokeCanvas({
                charData: this.dataRef,
                drawnStrokes: this.drawn,
                stopToken: this.stopToken,
                playToken: this.playToken,
                playFrom: this.playFrom,
                speed: this.speed,
                onStrokeStart: (index: number) => {
                  this.current = index;
                },
                onStrokeDone: (index: number) => {
                  this.drawn = index + 1;
                  if (this.playing) {
                    if (index + 1 < this.total()) {
                      this.playFrom = index + 1;
                      this.playToken++;
                    } else {
                      this.playing = false;
                    }
                  }
                },
                onPlayFinished: () => {
                  this.playing = false;
                }
              })
            }
            .width('88%')
            .aspectRatio(1)
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)

          // 笔画控制
          Row() {
            Button('上一笔')
              .type(ButtonType.Normal)
              .borderRadius(8)
              .fontSize(15)
              .height(40)
              .backgroundColor(AppConstants.COLOR_CARD_BG)
              .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
              .border({ width: 1, color: AppConstants.COLOR_HAIRLINE })
              .enabled(!this.playing && this.drawn > 0)
              .onClick(() => this.prevStroke())

            Text(`第 ${this.playing ? this.current + 1 : this.drawn} / ${this.total()} 笔`)
              .fontSize(16)
              .fontColor(AppConstants.COLOR_TEXT_PRIMARY)

            Button('下一笔')
              .type(ButtonType.Normal)
              .borderRadius(8)
              .fontSize(15)
              .height(40)
              .backgroundColor(AppConstants.COLOR_CARD_BG)
              .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
              .border({ width: 1, color: AppConstants.COLOR_HAIRLINE })
              .enabled(!this.playing && this.drawn < this.total())
              .onClick(() => this.nextStroke())
          }
          .width('100%')
          .justifyContent(FlexAlign.SpaceBetween)
          .padding({ left: 8, right: 8 })
          .margin({ bottom: 16 })

          // 操作按钮：主动作用墨色，红色只留给“正在写的那一笔”
          Row() {
            Button('播放笔顺')
              .type(ButtonType.Normal)
              .borderRadius(8)
              .fontSize(16)
              .height(46)
              .layoutWeight(1)
              .backgroundColor(AppConstants.COLOR_INK)
              .fontColor(AppConstants.COLOR_ON_INK)
              .enabled(!this.playing)
              .onClick(() => this.play())

            Button('重置')
              .type(ButtonType.Normal)
              .borderRadius(8)
              .fontSize(16)
              .height(46)
              .layoutWeight(1)
              .backgroundColor(AppConstants.COLOR_CARD_BG)
              .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
              .border({ width: 1, color: AppConstants.COLOR_HAIRLINE })
              .margin({ left: 12 })
              .enabled(this.playing || this.drawn > 0)
              .onClick(() => this.reset())
          }
          .width('100%')
          .padding({ left: 8, right: 8 })
          .margin({ bottom: 12 })

          // 进入手写练习
          Row() {
            Button('开始练习')
              .type(ButtonType.Normal)
              .borderRadius(8)
              .fontSize(16)
              .height(46)
              .width('100%')
              .backgroundColor(AppConstants.COLOR_CARD_BG)
              .fontColor(AppConstants.COLOR_INK)
              .border({ width: 1.5, color: AppConstants.COLOR_INK })
              .onClick(() => {
                this.navStack.pushPathByName('Practice', new CharRouteParam(this.char));
              })
          }
          .width('100%')
          .padding({ left: 8, right: 8 })
          .margin({ bottom: 20 })
        }
      }
      .width('100%')
      .height('100%')
    }
    .title(this.char)
    .backgroundColor(AppConstants.COLOR_PAGE_BG)
  }
}
