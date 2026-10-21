import { common } from '@kit.AbilityKit';
import { AppConstants } from '../../../common/constants/AppConstants';
import { CharMeta, CharStrokeData, StrokeDataLoader } from '../../../common/utils/StrokeDataLoader';
import { Logger } from '../../../common/utils/Logger';
import { LayoutMath } from '../../../common/utils/LayoutMath';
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
  /** @Prop 而不是普通成员：宽屏换字走 replacePathByName，参数必须能同步进来 */
  @Prop char: string = '';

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
  /** 自增 → 画布从第 0 笔开始播放并自行接力 */
  @State playToken: number = 0;
  @State playing: boolean = false;
  /** 字头小注（拼音 / 部首） */
  @State pinyin: string = '';
  @State radical: string = '';
  /** 扩展字：只有元数据，没有分笔笔顺几何 */
  @State noStrokes: boolean = false;
  @State strokeCount: number = 0;
  /** 《通用规范汉字表》级别：1/2/3；0 = 未收入 */
  @State tghzLevel: number = 0;
  /** 扩展 B 区的字：系统字体多半没有字形，只能查字 */
  @State glyphRisk: boolean = false;
  /** 田字格边长（vp），由量取容器算出；0 = 还没量到（此时不建板面，免得先画错一帧） */
  @State boardSide: number = 0;
  /**
   * 这个页面自己够不够摆左右两栏（判据见 AppConstants.PANE_MIN_WIDTH）。
   * 用**页面自己的实测尺寸**判，不是窗口尺寸：Split 后内容区只剩
   * 「窗口宽 − 导航栏宽」，折叠屏展开时 712−280=432vp —— 在那里硬摆两栏，
   * 田字格只剩 ~190vp，还不如单栏的 ~406vp。
   */
  @State twoPane: boolean = false;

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
    const loader: StrokeDataLoader = StrokeDataLoader.get();
    loader.ensureIndex(ctx)
      .then(async () => {
        const meta: CharMeta | undefined = loader.getMeta(this.char);
        if (meta === undefined && !loader.hasStrokeData(this.char)) {
          // 字表外的字（扩展 B 等）：不是「暂无分笔数据」，是根本没有这个字
          Logger.warn(`字表里没有「${this.char}」`);
          this.failed = true;
          return;
        }
        if (meta !== undefined) {
          this.pinyin = meta.pinyin;
          this.radical = meta.radical;
        }
        this.strokeCount = loader.getStrokeCount(this.char);
        this.tghzLevel = loader.getTghzLevel(this.char);
        this.glyphRisk = loader.mayLackGlyph(this.char);
        if (!loader.hasStrokeData(this.char)) {
          // 扩字后的生僻字：只有拼音/部首/笔画数，没有分笔几何
          this.noStrokes = true;
          this.loaded = true;
          return;
        }
        const d: CharStrokeData | undefined = await loader.loadChar(ctx, this.char);
        if (d === undefined) {
          Logger.warn(`「${this.char}」标了有分笔数据，但分片里取不到`);
          this.failed = true;
          return;
        }
        this.dataRef = d;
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

  /** 规范级别名称（只在 tghzLevel > 0 时调用） */
  private tghzName(): string {
    if (this.tghzLevel === 1) {
      return '一级字（常用）';
    }
    if (this.tghzLevel === 2) {
      return '二级字（通用）';
    }
    return '三级字（较生僻）';
  }

  /**
   * 量取容器尺寸变化 → 重算板面边长。
   * 折叠展开、旋转、进/出分栏、拖分屏条都会走到这里。
   */
  private onStageChanged(boxW: number, boxH: number): void {
    const side: number = LayoutMath.boardSide(boxW, boxH);
    if (side !== this.boardSide) {
      this.boardSide = side;
    }
  }

  private play(): void {
    if (this.total() === 0) {
      return;
    }
    this.playing = true;
    this.drawn = 0;
    this.current = 0;
    this.stopToken++;
    this.playToken++; // 画布从第 0 笔开始并自行接力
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
          // 外层只负责量尺寸：**不受限宽影响** —— 若把 maxWidth 也压在这一层，
          // 就会出现「限宽 → 量到 560 → 判成单栏 → 继续限宽」的死锁
          Column() {
            Flex({
              // 一棵树两种排布：页面自己够宽（≥PANE_MIN_WIDTH）就左右分栏，否则上下单栏。
              // 用 Flex 换主轴而不是 if/else 写两份 —— 换断点时**子组件不重建**，
              // 正在播放的笔顺动画不会被打断。
              direction: this.twoPane ? FlexDirection.Row : FlexDirection.Column,
              // Flex 的交叉轴默认是 Start（Row/Column 才是 Center），
              // 不写 Stretch，单栏时格子容器不会占满宽度 —— 而且现象很隐蔽
              alignItems: ItemAlign.Stretch
            }) {
              // ① 板面区
              Column() {
                // 字头小注：拼音 + 部首（像字典页眉），与格子同宽。
                // 拼音和部首是孩子认字时最先看的注音信息，字号要压得住格子。
                Row() {
                  Text(this.pinyin)
                    .fontSize(22)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
                    .layoutWeight(1)
                  if (this.radical.length > 0) {
                    Row() {
                      Text('部首')
                        .fontSize(13)
                        .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
                      Text(this.radical)
                        .fontSize(20)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(AppConstants.COLOR_VERMILION)
                        .margin({ left: 4 })
                    }
                    .alignItems(VerticalAlign.Center)
                    .padding({ left: 10, right: 10, top: 2, bottom: 2 })
                    .borderRadius(14)
                    .border({ width: 1, color: AppConstants.COLOR_HAIRLINE })
                  }
                }
                .alignItems(VerticalAlign.Center)
                .width(this.boardSide > 0 ? this.boardSide : '100%')
                .margin({ bottom: 4 })

                // 通用规范汉字表级别：规范字标出一/二/三级，表外字明示未收入
                if (this.tghzLevel > 0) {
                  Text() {
                    Span('通用规范汉字表 · ').fontColor(AppConstants.COLOR_TEXT_SECONDARY)
                    Span(this.tghzName())
                      .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
                      .fontWeight(FontWeight.Medium)
                  }
                  .fontSize(13)
                  .width(this.boardSide > 0 ? this.boardSide : '100%')
                  .margin({ bottom: 8 })
                } else {
                  Text('未收入通用规范汉字表')
                    .fontSize(13)
                    .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
                    .width(this.boardSide > 0 ? this.boardSide : '100%')
                    .margin({ bottom: 8 })
                }

                // 板面的**量取容器**：它拿到多少空间，田字格就从这里算。
                // 量的是容器、钉的是内层边长 —— 不能用「画布 ctx 反读边长」那套，
                // 那读到的是上一次排布的结果（折叠/旋转的头一帧就是错的）。
                Column() {
                  if (this.boardSide > 0) {
                    // 田字格 + 笔画两层画布
                    Stack() {
                      TianZiGe()
                      if (this.noStrokes) {
                        // 没有分笔数据：整字用系统字体浅浅地垫在格子里，
                        // 孩子可以照着整字描红（描红页同样的画法）
                        Text(this.char)
                          .fontSize(this.boardSide * 0.72)
                          .fontColor(AppConstants.COLOR_GUIDE_FAINT)
                          .textAlign(TextAlign.Center)
                      } else {
                        StrokeCanvas({
                          charData: this.dataRef,
                          drawnStrokes: this.drawn,
                          stopToken: this.stopToken,
                          playToken: this.playToken,
                          speed: this.speed,
                          onStrokeStart: (index: number) => {
                            this.current = index;
                          },
                          onStrokeDone: (index: number) => {
                            // 逐笔接力由画布自己完成，这里只维护计数与墨色
                            this.drawn = index + 1;
                          },
                          onPlayFinished: () => {
                            this.playing = false;
                          }
                        })
                      }
                    }
                    .width(this.boardSide)
                    .height(this.boardSide)
                  }
                }
                .width('100%')
                .layoutWeight(1)
                .justifyContent(FlexAlign.Center)
                .onAreaChange((_o: Area, n: Area) => {
                  this.onStageChanged(LayoutMath.toVp(n.width), LayoutMath.toVp(n.height));
                })
              }
              .layoutWeight(1)

              // ② 控制区：双栏时是靠右一列，单栏时在下面一整块
              Column() {
                if (this.noStrokes) {
                  // 扩字后的生僻字：没有分笔几何，只能给笔画数；
                  // 扩展 B 区还可能连系统字形都没有，不能描红
                  Column() {
                    Text(`共 ${this.strokeCount} 画`)
                      .fontSize(18)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
                      .margin({ bottom: 8 })
                    if (this.glyphRisk) {
                      Text('这个字属于扩展 B 区，系统字体通常没有它的字形。' +
                        '格子里可能显示成方框；这里只能查拼音、部首和笔画数，不能描红或练习。')
                        .fontSize(14)
                        .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
                        .textAlign(TextAlign.Center)
                        .lineHeight(22)
                    } else {
                      Text('这个字暂时没有分笔笔顺数据，可以先照着格子里灰色的字整字描红。')
                        .fontSize(14)
                        .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
                        .textAlign(TextAlign.Center)
                        .lineHeight(22)
                        .margin({ bottom: 20 })
                      Button('照着写')
                        .type(ButtonType.Normal)
                        .borderRadius(8)
                        .fontSize(16)
                        .height(46)
                        .width('100%')
                        .backgroundColor(AppConstants.COLOR_INK)
                        .fontColor(AppConstants.COLOR_ON_INK)
                        .onClick(() => {
                          this.navStack.pushPathByName('Trace', new CharRouteParam(this.char));
                        })
                    }
                  }
                  .width('100%')
                  .padding({ left: 8, right: 8 })
                  .margin({ bottom: this.twoPane ? 0 : 20 })
                } else {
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
                  .margin({ bottom: this.twoPane ? 0 : 20 })
                }
              }
              .width(this.twoPane ? AppConstants.PANE_PANEL_WIDTH : '100%')
              .justifyContent(FlexAlign.Center)
              .padding({ left: this.twoPane ? 12 : 0, right: this.twoPane ? 12 : 0 })
            }
            .width('100%')
            .height('100%')
            // 单栏：一块居中的「纸」；双栏：板面和控制挨着，别中间空一大块
            .constraintSize({
              maxWidth: this.twoPane ? AppConstants.TWO_PANE_MAX_WIDTH : AppConstants.CONTENT_MAX_WIDTH
            })
          }
          .width('100%')
          .height('100%')
          .onAreaChange((_o: Area, n: Area) => {
            const two: boolean = LayoutMath.twoPane(LayoutMath.toVp(n.width), LayoutMath.toVp(n.height));
            if (two !== this.twoPane) {
              this.twoPane = two;
            }
          })
        }
      }
      .width('100%')
      .height('100%')
    }
    .title(this.char)
    .backgroundColor(AppConstants.COLOR_PAGE_BG)
  }
}
