import { common } from '@kit.AbilityKit';
import { AppConstants } from '../../../common/constants/AppConstants';
import { StrokeDataLoader } from '../../../common/utils/StrokeDataLoader';
import { GlyphTransform } from '../../../common/utils/GlyphTransform';
import { LayoutMath } from '../../../common/utils/LayoutMath';
import { TianZiGe } from '../../../common/components/TianZiGe';

/**
 * 整字描红页：给没有分笔笔顺数据的扩展字用。
 *
 * 格子里垫一个淡灰色的整字，孩子照着描；不判笔顺、不打分，只把笔迹留下来。
 * 笔迹与练习页一样存**字形坐标**，板面尺寸变化（折叠/旋转/分屏）时不用清空。
 */
@Component
export struct TracePage {
  /** @Prop 而不是普通成员：宽屏换字走 replacePathByName，参数必须能同步进来 */
  @Prop char: string = '';

  @State boardSide: number = 0;
  @State strokeCount: number = 0;
  /** 有没有笔迹（决定「清除」是否可点） */
  @State hasInk: boolean = false;

  /** 已抬手的笔迹（字形坐标） */
  private traces: number[][][] = [];
  /** 正在写的那一笔（还没抬手） */
  private current: number[][] = [];
  private drawing: boolean = false;
  private lastX: number = 0;
  private lastY: number = 0;

  private liveCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private liveReady: boolean = false;

  /** 深浅模式切换时重绘（值本身没用，只看变化） */
  @StorageProp('colorModeTick') @Watch('onThemeChanged') colorModeTick: number = 0;

  aboutToAppear(): void {
    const ctx: common.Context | undefined = this.getUIContext().getHostContext();
    if (ctx === undefined) {
      return;
    }
    StrokeDataLoader.get().ensureIndex(ctx)
      .then(() => {
        this.strokeCount = StrokeDataLoader.get().getStrokeCount(this.char);
      })
      .catch(() => {
        // 描红不依赖字表，拿不到笔画数只是少一句注脚
      });
  }

  private onThemeChanged(): void {
    this.drawLive();
  }

  private onStageChanged(boxW: number, boxH: number): void {
    const next: number = LayoutMath.boardSide(boxW, boxH);
    if (next !== this.boardSide) {
      this.boardSide = next;
      this.drawLive();
    }
  }

  private toGlyph(x: number, y: number): number[] {
    return GlyphTransform.toGlyph(x, y, this.boardSide);
  }

  private toScreen(gx: number, gy: number): number[] {
    return GlyphTransform.fromGlyph(gx, gy, this.boardSide);
  }

  // ---------- 触摸采集 ----------

  private onTouchEvent(event: TouchEvent): void {
    if (this.boardSide <= 0) {
      return;
    }
    if (event.type === TouchType.Up) {
      this.endStroke();
      return;
    }
    if (event.type === TouchType.Cancel) {
      // 系统/手势抢走触摸，半截笔迹直接丢弃
      this.cancelStroke();
      return;
    }
    if (event.touches.length > 1) {
      // 只认一根手指，避免两指连线被当成一笔
      this.cancelStroke();
      return;
    }
    if (event.touches.length === 0) {
      return;
    }
    const t: TouchObject = event.touches[0];
    if (event.type === TouchType.Down) {
      this.current = [this.toGlyph(t.x, t.y)];
      this.lastX = t.x;
      this.lastY = t.y;
      this.drawing = true;
      this.drawLive();
    } else if (event.type === TouchType.Move && this.drawing) {
      const dx: number = t.x - this.lastX;
      const dy: number = t.y - this.lastY;
      if (dx * dx + dy * dy < 4) {
        return; // 移动不足 2vp 的点忽略
      }
      this.lastX = t.x;
      this.lastY = t.y;
      this.current.push(this.toGlyph(t.x, t.y));
      this.drawLive();
    }
  }

  private endStroke(): void {
    if (!this.drawing) {
      return;
    }
    this.drawing = false;
    if (this.current.length > 0) {
      this.traces.push(this.current);
      this.current = [];
      this.hasInk = true;
    }
    this.drawLive();
  }

  private cancelStroke(): void {
    this.drawing = false;
    this.current = [];
    this.drawLive();
  }

  private clear(): void {
    this.drawing = false;
    this.current = [];
    this.traces = [];
    this.hasInk = false;
    this.drawLive();
  }

  // ---------- 绘制 ----------

  private drawLive(): void {
    if (!this.liveReady) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.liveCtx;
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, ctx.width, ctx.height);
    if (this.boardSide <= 0) {
      return;
    }
    if (this.traces.length === 0 && this.current.length === 0) {
      return;
    }
    const width: number = AppConstants.PRACTICE_INK_WIDTH * (this.boardSide / AppConstants.GLYPH_SIZE);
    ctx.strokeStyle = AppConstants.COLOR_INK;
    ctx.fillStyle = AppConstants.COLOR_INK;
    ctx.lineWidth = width;
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    for (const trace of this.traces) {
      this.strokeTrace(ctx, trace, width);
    }
    this.strokeTrace(ctx, this.current, width);
  }

  /** 画一笔（字形坐标 → 屏幕）；只采到一个点也画个圆头，看得见 */
  private strokeTrace(ctx: CanvasRenderingContext2D, trace: number[][], width: number): void {
    if (trace.length === 0) {
      return;
    }
    if (trace.length === 1) {
      const p: number[] = this.toScreen(trace[0][0], trace[0][1]);
      ctx.beginPath();
      ctx.arc(p[0], p[1], width / 2, 0, Math.PI * 2);
      ctx.fill();
      return;
    }
    ctx.beginPath();
    const p0: number[] = this.toScreen(trace[0][0], trace[0][1]);
    ctx.moveTo(p0[0], p0[1]);
    for (let i = 1; i < trace.length; i++) {
      const p: number[] = this.toScreen(trace[i][0], trace[i][1]);
      ctx.lineTo(p[0], p[1]);
    }
    ctx.stroke();
  }

  // ---------- UI ----------

  build() {
    NavDestination() {
      Column() {
        Text(this.strokeCount > 0
          ? `照着灰色字描一遍（共 ${this.strokeCount} 画）`
          : '照着灰色字描一遍')
          .fontSize(15)
          .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
          .margin({ top: 10, bottom: 10 })

        // 板面的量取容器：只有这一层量尺寸，边长钉死在内层 Stack 上
        Column() {
          if (this.boardSide > 0) {
            Stack() {
              TianZiGe()
              // 淡灰整字垫底（与详情页同一种画法）
              Text(this.char)
                .fontSize(this.boardSide * 0.72)
                .fontColor(AppConstants.COLOR_GUIDE_FAINT)
                .textAlign(TextAlign.Center)
              Canvas(this.liveCtx)
                .width('100%')
                .height('100%')
                .onReady(() => {
                  this.liveReady = true;
                  this.drawLive();
                })
            }
            .width(this.boardSide)
            .height(this.boardSide)
            .onTouch((event: TouchEvent) => this.onTouchEvent(event))
          }
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .onAreaChange((_o: Area, n: Area) => {
          this.onStageChanged(LayoutMath.toVp(n.width), LayoutMath.toVp(n.height));
        })

        Row() {
          Button('清除')
            .type(ButtonType.Normal)
            .borderRadius(8)
            .fontSize(16)
            .height(46)
            .width('100%')
            .backgroundColor(AppConstants.COLOR_CARD_BG)
            .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
            .border({ width: 1, color: AppConstants.COLOR_HAIRLINE })
            .enabled(this.hasInk)
            .onClick(() => this.clear())
        }
        .width('100%')
        .padding({ left: 8, right: 8 })
        .margin({ top: 12, bottom: 20 })
      }
      .width('100%')
      .height('100%')
      .constraintSize({ maxWidth: AppConstants.CONTENT_MAX_WIDTH })
    }
    .title(`描红 · ${this.char}`)
    .backgroundColor(AppConstants.COLOR_PAGE_BG)
  }
}
