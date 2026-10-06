import { common } from '@kit.AbilityKit';
import { AppConstants } from '../../../common/constants/AppConstants';
import { CharStrokeData, StrokeDataLoader } from '../../../common/utils/StrokeDataLoader';
import { Logger } from '../../../common/utils/Logger';
import { PathCmd, PathParser } from '../../../common/utils/PathParser';
import { GlyphTransform } from '../../../common/utils/GlyphTransform';
import { ScoreResult, StrokeScorer } from '../../../common/utils/StrokeScorer';
import { TianZiGe } from '../../../common/components/TianZiGe';

/**
 * 练习页：田字格 + 淡灰底图，用户在格子里按笔顺写，一笔一提交。
 *
 * 交互：在格子里写当前笔 → 「提交」校验（笔迹与标准中线的对称平均距离 +
 * 起收笔端点约束，见 StrokeScorer）→ 通过则落墨进入下一笔；不通过提示重写。
 * 通过后留在格子上的是用户自己的笔迹，不是标准字形。
 */
@Component
export struct PracticePage {
  char: string = '';

  @State loaded: boolean = false;
  @State failed: boolean = false;
  private dataRef: CharStrokeData = { strokes: [], medians: [] };
  private paths: Path2D[] = [];

  /** 已通过的笔画数 */
  @State progress: number = 0;
  /** 当前是否有未提交的笔迹 */
  @State hasPending: boolean = false;
  @State hint: string = '';
  @State finished: boolean = false;

  /** 已通过的用户笔迹（字形坐标） */
  private doneTraces: number[][][] = [];
  /** 当前笔迹（屏幕坐标 vp） */
  private pendingScreen: number[][] = [];

  private bgCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private liveCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private bgReady: boolean = false;
  private liveReady: boolean = false;
  /** 板面边长（vp），onReady 时量取 */
  private side: number = 0;

  /** 落墨过渡用的已通过笔迹（屏幕坐标） */
  private settleTimerId: number = -1;
  private settleStart: number = 0;
  private settlePoints: number[][] = [];

  /** 深浅模式切换时重绘（值本身没用，只看变化） */
  @StorageProp('colorModeTick') @Watch('onThemeChanged') colorModeTick: number = 0;

  aboutToDisappear(): void {
    this.stopSettle();
  }

  private onThemeChanged(): void {
    this.redrawBg();
    this.drawLive();
  }

  aboutToAppear(): void {
    const ctx: common.Context | undefined = this.getUIContext().getHostContext();
    if (ctx === undefined) {
      Logger.error('拿不到 HostContext，练习页无法加载');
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
        this.paths = d.strokes.map((s: string) => {
          const cmds: PathCmd[] = PathParser.parse(s);
          return PathParser.buildPath2D(cmds);
        });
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

  private measure(): void {
    this.side = Math.min(this.bgCtx.width, this.bgCtx.height);
  }

  /** 屏幕坐标（vp）→ 字形坐标（与画布同一套变换，含纵向修正） */
  private toGlyph(x: number, y: number): number[] {
    return GlyphTransform.toGlyph(x, y, this.side);
  }

  // ---------- 触摸采集 ----------

  private onTouchEvent(event: TouchEvent): void {
    if (!this.loaded || this.finished || this.side <= 0) {
      return;
    }
    if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      this.drawLive();
      return;
    }
    if (event.touches.length === 0) {
      return;
    }
    const t: TouchObject = event.touches[0];
    if (event.type === TouchType.Down) {
      this.pendingScreen = [[t.x, t.y]];
      this.hasPending = true;
      this.hint = '';
      this.drawLive();
    } else if (event.type === TouchType.Move && this.hasPending) {
      const last: number[] = this.pendingScreen[this.pendingScreen.length - 1];
      const dx: number = t.x - last[0];
      const dy: number = t.y - last[1];
      if (dx * dx + dy * dy < 4) {
        return; // 移动不足 2vp 的点忽略
      }
      this.pendingScreen.push([t.x, t.y]);
      this.drawLive();
    }
  }

  // ---------- 提交 / 重写 ----------

  private submit(): void {
    if (!this.hasPending) {
      this.hint = '先在田字格里写一笔';
      return;
    }
    if (this.pendingScreen.length < 3) {
      this.hint = '这一笔太短了，重新写一下';
      return;
    }
    const glyphPts: number[][] = this.pendingScreen.map((p: number[]) => this.toGlyph(p[0], p[1]));
    const result: ScoreResult = StrokeScorer.evaluate(glyphPts, this.dataRef.medians[this.progress]);
    this.hint = result.hint;
    if (!result.pass) {
      return; // 保留笔迹，让用户看着改
    }
    const settled: number[][] = this.pendingScreen;
    this.doneTraces.push(glyphPts);
    this.progress++;
    this.pendingScreen = [];
    this.hasPending = false;
    if (this.progress >= this.total()) {
      this.finished = true;
      this.hint = `「${this.char}」写完了！`;
    }
    this.redrawBg();
    this.startSettle(settled); // 朱砂淡出、露出墨色
  }

  private rewrite(): void {
    this.stopSettle();
    this.pendingScreen = [];
    this.hasPending = false;
    this.hint = '';
    this.drawLive();
  }

  private again(): void {
    this.stopSettle();
    this.progress = 0;
    this.doneTraces = [];
    this.finished = false;
    this.hint = '';
    this.redrawBg();
    this.drawLive();
  }

  /** 成功提示（暖色）还是中性提示 */
  private isPraise(): boolean {
    return this.hint.indexOf('漂亮') >= 0 || this.hint.indexOf('继续') >= 0 || this.hint.indexOf('写完') >= 0;
  }

  // ---------- 落墨过渡：通过后朱砂笔迹淡出，露出底下的墨色 ----------

  private startSettle(trace: number[][]): void {
    this.stopSettle();
    if (trace.length < 2) {
      this.drawLive();
      return;
    }
    this.settlePoints = trace;
    this.settleStart = Date.now();
    this.settleTimerId = setInterval(() => {
      // 与详情页同一个"落墨"时长常数（AppConstants.ANIM_SETTLE_MS）
      const t: number = (Date.now() - this.settleStart) / AppConstants.ANIM_SETTLE_MS;
      if (t >= 1) {
        this.stopSettle();
        this.drawLive();
      } else {
        this.drawSettle(1 - t);
      }
    }, 16);
  }

  private stopSettle(): void {
    if (this.settleTimerId !== -1) {
      clearInterval(this.settleTimerId);
      this.settleTimerId = -1;
    }
    this.settlePoints = [];
  }

  private drawSettle(alpha: number): void {
    if (!this.liveReady || this.side <= 0 || this.settlePoints.length < 2) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.liveCtx;
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, ctx.width, ctx.height);
    ctx.globalAlpha = alpha;
    ctx.strokeStyle = AppConstants.COLOR_VERMILION;
    ctx.lineWidth = AppConstants.PRACTICE_INK_WIDTH * (this.side / AppConstants.GLYPH_SIZE);
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    ctx.beginPath();
    ctx.moveTo(this.settlePoints[0][0], this.settlePoints[0][1]);
    for (let i = 1; i < this.settlePoints.length; i++) {
      ctx.lineTo(this.settlePoints[i][0], this.settlePoints[i][1]);
    }
    ctx.stroke();
    ctx.globalAlpha = 1;
  }

  // ---------- 绘制 ----------

  private redrawBg(): void {
    if (!this.bgReady || this.side <= 0) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.bgCtx;
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, ctx.width, ctx.height);
    GlyphTransform.applyTo(ctx, this.side);

    // 淡灰底图：整字，当前要写的那一笔稍深
    for (let i = 0; i < this.paths.length; i++) {
      ctx.fillStyle = i === this.progress ? AppConstants.COLOR_GUIDE_ACTIVE : AppConstants.COLOR_GUIDE_FAINT;
      ctx.fill(this.paths[i]);
    }
    // 已通过的用户笔迹
    ctx.strokeStyle = AppConstants.COLOR_STROKE_DONE;
    ctx.lineWidth = AppConstants.PRACTICE_INK_WIDTH;
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    for (const trace of this.doneTraces) {
      if (trace.length < 2) {
        continue;
      }
      ctx.beginPath();
      ctx.moveTo(trace[0][0], trace[0][1]);
      for (let i = 1; i < trace.length; i++) {
        ctx.lineTo(trace[i][0], trace[i][1]);
      }
      ctx.stroke();
    }
  }

  private drawLive(): void {
    if (!this.liveReady) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.liveCtx;
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, ctx.width, ctx.height);
    if (this.pendingScreen.length === 0 || this.side <= 0) {
      return;
    }
    const width: number = AppConstants.PRACTICE_INK_WIDTH * (this.side / AppConstants.GLYPH_SIZE);
    ctx.strokeStyle = AppConstants.COLOR_VERMILION;
    ctx.fillStyle = AppConstants.COLOR_VERMILION;
    ctx.lineWidth = width;
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    if (this.pendingScreen.length === 1) {
      const p: number[] = this.pendingScreen[0];
      ctx.beginPath();
      ctx.arc(p[0], p[1], width / 2, 0, Math.PI * 2);
      ctx.fill();
      return;
    }
    ctx.beginPath();
    ctx.moveTo(this.pendingScreen[0][0], this.pendingScreen[0][1]);
    for (let i = 1; i < this.pendingScreen.length; i++) {
      ctx.lineTo(this.pendingScreen[i][0], this.pendingScreen[i][1]);
    }
    ctx.stroke();
  }

  // ---------- UI ----------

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
          Text(this.finished
            ? `完成 ${this.total()} / ${this.total()} 笔`
            : `第 ${this.progress + 1} / ${this.total()} 笔`)
            .fontSize(15)
            .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
            .margin({ top: 10, bottom: 10 })

          Stack() {
            TianZiGe()
            Canvas(this.bgCtx)
              .width('100%')
              .height('100%')
              .onReady(() => {
                this.bgReady = true;
                this.measure();
                this.redrawBg();
              })
            Canvas(this.liveCtx)
              .width('100%')
              .height('100%')
              .onReady(() => {
                this.liveReady = true;
              })
          }
          .width('88%')
          .aspectRatio(1)
          .onTouch((event: TouchEvent) => this.onTouchEvent(event))

          Text(this.hint.length === 0 ? ' ' : this.hint)
            .fontSize(14)
            .fontColor(this.isPraise() ? AppConstants.COLOR_VERMILION : AppConstants.COLOR_TEXT_SECONDARY)
            .height(20)
            .margin({ top: 12, bottom: 8 })

          Blank()

          if (this.finished) {
            Button('再练一遍')
              .type(ButtonType.Normal)
              .borderRadius(8)
              .fontSize(16)
              .height(46)
              .width('100%')
              .backgroundColor(AppConstants.COLOR_INK)
              .fontColor(AppConstants.COLOR_ON_INK)
              .onClick(() => this.again())
          } else {
            Row() {
              Button('提交')
                .type(ButtonType.Normal)
                .borderRadius(8)
                .fontSize(16)
                .height(46)
                .layoutWeight(1)
                .backgroundColor(AppConstants.COLOR_INK)
                .fontColor(AppConstants.COLOR_ON_INK)
                .enabled(this.hasPending)
                .onClick(() => this.submit())

              Button('重写')
                .type(ButtonType.Normal)
                .borderRadius(8)
                .type(ButtonType.Capsule)
                .fontSize(16)
                .height(46)
                .layoutWeight(1)
                .backgroundColor(AppConstants.COLOR_CARD_BG)
                .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
                .border({ width: 1, color: AppConstants.COLOR_HAIRLINE })
                .margin({ left: 12 })
                .enabled(this.hasPending)
                .onClick(() => this.rewrite())
            }
          }
        }
      }
      .width('100%')
      .height('100%')
      .padding({ left: 8, right: 8, bottom: 20 })
    }
    .title(`写「${this.char}」`)
    .backgroundColor(AppConstants.COLOR_PAGE_BG)
  }
}
