import { common } from '@kit.AbilityKit';
import { AppConstants } from '../../../common/constants/AppConstants';
import { CharStrokeData, StrokeDataLoader } from '../../../common/utils/StrokeDataLoader';
import { Logger } from '../../../common/utils/Logger';
import { PathCmd, PathParser } from '../../../common/utils/PathParser';
import { GlyphTransform } from '../../../common/utils/GlyphTransform';
import { LayoutMath } from '../../../common/utils/LayoutMath';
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
  /** @Prop 而不是普通成员：宽屏换字走 replacePathByName，参数必须能同步进来 */
  @Prop char: string = '';

  @State loaded: boolean = false;
  @State failed: boolean = false;
  private dataRef: CharStrokeData = { strokes: [], medians: [] };
  private paths: Path2D[] = [];

  /** 已通过的笔画数 */
  @State progress: number = 0;
  /** 手正按在屏幕上（决定要不要采样移动点） */
  private drawing: boolean = false;
  @State hint: string = '';
  @State finished: boolean = false;

  /** 已通过的用户笔迹（字形坐标） */
  private doneTraces: number[][][] = [];
  /**
   * 待提交的笔迹 —— **存字形坐标，不存屏幕坐标**。
   *
   * 这是这一页唯一重要的一条规矩：折叠展开、旋转、拖分屏条都会改板面边长，
   * 屏幕坐标存下来当场就失效（旧代码只能清空重来），而字形坐标与板面尺寸无关，
   * 画的时候投影一次即可（`GlyphTransform.fromGlyph`）。打分本来就用字形坐标，
   * 于是「采集 → 打分 → 绘制」全程同一套坐标，少两次转换就少两个错位来源。
   *
   * 一次可以攒好几笔（抬手即一笔），提交时从头逐笔验收：**写一笔就提交、
   * 或整字写完再提交，都走得通**。
   */
  private pendingStrokes: number[][][] = [];
  /** 正在写的那一笔（还没抬手） */
  private currentStroke: number[][] = [];
  /** `pendingStrokes` 的长度镜像：只有 @State 才能驱动「已写 N 笔」那行字重算 */
  @State pendingCount: number = 0;
  /** 上一次触摸点（屏幕 vp）+ 板面边长，只用于「移动不足 2vp 忽略」的去抖 */
  private lastTouchX: number = 0;
  private lastTouchY: number = 0;

  private bgCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private liveCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private bgReady: boolean = false;
  private liveReady: boolean = false;
  /**
   * 板面边长（vp）：**算出来再钉死**，不是从画布 ctx 反读。
   *
   * 反读（旧代码 `Math.min(ctx.width, ctx.height)`）拿到的是「上一次排布的结果」，
   * 折叠/旋转后的头一帧必然是旧值 —— 而它是打分坐标系的原点，差一点就全判错。
   * 由量取容器算出边长、再把它钉成内层 Stack 的尺寸，x/y/缩放三者就永远一致。
   */
  @State boardSide: number = 0;
  /**
   * 这个页面自己够不够摆左右两栏（判据见 AppConstants.PANE_MIN_WIDTH）。
   * 用页面自己的实测尺寸判，不是窗口尺寸（Split 后内容区会被导航栏吃掉一块）。
   */
  @State twoPane: boolean = false;

  /** 落墨过渡用的已通过笔迹（字形坐标，一次可能好几笔） */
  private settleTimerId: number = -1;
  private settleStart: number = 0;
  private settleGlyph: number[][][] = [];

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
        // 开场先说清能怎么写：一次攒好几笔是这一版的新能力，不说用户不会试。
        // 文案里别出现「漂亮/继续/写完」—— isPraise() 按关键字判色，会误判成表扬
        this.hint = '可以整字一起提交，也可以一笔一提交';
      })
      .catch((err: Error) => {
        Logger.error(`加载「${this.char}」失败：${err.message}`);
        this.failed = true;
      });
  }

  private total(): number {
    return this.dataRef.strokes.length;
  }

  /**
   * 量取容器尺寸变化 → 重算板面边长并重绘。
   * 折叠展开、旋转、进/出分栏、拖分屏条都会走到这里。
   *
   * 笔迹是字形坐标，**不需要清空也不需要换算** —— 重算边长、重绘一次即可，
   * 用户写到一半的那一笔会跟着正确缩放。这正是改用字形坐标的收益。
   */
  private onStageChanged(boxW: number, boxH: number): void {
    const next: number = LayoutMath.boardSide(boxW, boxH);
    if (next === this.boardSide) {
      return;
    }
    this.boardSide = next;
    this.redrawBg();
    this.drawLive();
  }

  /** 屏幕坐标（vp）→ 字形坐标（与画布同一套变换，含纵向修正） */
  private toGlyph(x: number, y: number): number[] {
    return GlyphTransform.toGlyph(x, y, this.boardSide);
  }

  /** 字形坐标 → 屏幕坐标（绘制时才投影） */
  private toScreen(gx: number, gy: number): number[] {
    return GlyphTransform.fromGlyph(gx, gy, this.boardSide);
  }

  // ---------- 触摸采集 ----------

  private onTouchEvent(event: TouchEvent): void {
    if (!this.loaded || this.finished || this.boardSide <= 0) {
      return;
    }
    if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      this.endStroke();
      this.drawLive();
      return;
    }
    if (event.touches.length === 0) {
      return;
    }
    const t: TouchObject = event.touches[0];
    if (event.type === TouchType.Down) {
      this.currentStroke = [this.toGlyph(t.x, t.y)];
      this.lastTouchX = t.x;
      this.lastTouchY = t.y;
      this.drawing = true;
      this.hint = '';
      this.drawLive();
    } else if (event.type === TouchType.Move && this.drawing) {
      const dx: number = t.x - this.lastTouchX;
      const dy: number = t.y - this.lastTouchY;
      if (dx * dx + dy * dy < 4) {
        return; // 移动不足 2vp 的点忽略
      }
      this.lastTouchX = t.x;
      this.lastTouchY = t.y;
      this.currentStroke.push(this.toGlyph(t.x, t.y));
      this.drawLive();
    }
  }

  /**
   * 抬手：把这一笔收进待提交列表 —— 一次写完整个字就是「抬手 N 次」。
   * 只有一两个点的误触不算一笔（提交时也另有「太短」的判断）。
   */
  private endStroke(): void {
    this.drawing = false;
    if (this.currentStroke.length >= 2) {
      this.pendingStrokes.push(this.currentStroke);
      // pendingCount 是 @State：它变了「已写 N 笔」和提交按钮才跟着变
      this.pendingCount = this.pendingStrokes.length;
    }
    this.currentStroke = [];
  }

  // ---------- 提交 / 重写 ----------

  /**
   * 提交：从第 progress 笔起，把待提交的笔迹**从头逐笔**与标准笔顺比对。
   *
   * - 对的笔照单接受（落墨），遇到第一笔不对就停 —— 已经对的部分留着，
   *   用户从错的那一笔接着改，不必整字重来。
   * - 于是「写一笔就提交」和「整字写完再提交」是同一套逻辑的两个特例，
   *   不需要分成两种模式。
   */
  private submit(): void {
    this.endStroke(); // 保险：手还没抬就点了提交
    const written: number[][][] = this.pendingStrokes;
    if (written.length === 0) {
      this.hint = '先在田字格里写一笔';
      return;
    }
    const medians: number[][][] = this.dataRef.medians;
    let accepted: number = 0;
    let failAt: number = -1;
    let failHint: string = '';
    for (let i = 0; i < written.length; i++) {
      const target: number = this.progress + i;
      if (target >= medians.length) {
        break; // 字已经写完了，多写出来的笔不判
      }
      if (written[i].length < 3) {
        failAt = target;
        failHint = '这一笔太短了，重新写一下';
        break;
      }
      const r: ScoreResult = StrokeScorer.evaluate(written[i], medians[target]);
      if (!r.pass) {
        failAt = target;
        failHint = r.hint;
        break;
      }
      accepted++;
    }
    if (accepted === 0) {
      // 一笔都没过：笔迹留着，让人对着标准字形改
      this.hint = `第 ${failAt + 1} 笔：${failHint}`;
      return;
    }
    const settled: number[][][] = [];
    for (let i = 0; i < accepted; i++) {
      this.doneTraces.push(written[i]);
      settled.push(written[i]);
    }
    this.progress += accepted;
    // 判过的从待提交里摘掉，没判过的（从错的那笔起）留给用户改
    const rest: number[][][] = [];
    for (let i = accepted; i < written.length; i++) {
      rest.push(written[i]);
    }
    this.pendingStrokes = rest;
    this.pendingCount = rest.length;
    if (this.progress >= medians.length) {
      this.finished = true;
      this.pendingStrokes = [];
      this.pendingCount = 0;
      this.hint = `「${this.char}」写完了！`;
    } else if (rest.length > 0) {
      this.hint = `前 ${this.progress} 笔对了，第 ${failAt + 1} 笔：${failHint}`;
    } else {
      this.hint = `对了，继续写第 ${this.progress + 1} 笔`;
    }
    this.redrawBg();
    this.startSettle(settled); // 朱砂淡出、露出墨色
  }

  private rewrite(): void {
    this.stopSettle();
    this.pendingStrokes = [];
    this.pendingCount = 0;
    this.currentStroke = [];
    this.drawing = false;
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

  private startSettle(traces: number[][][]): void {
    this.stopSettle();
    if (traces.length === 0) {
      this.drawLive();
      return;
    }
    this.settleGlyph = traces;
    this.settleStart = Date.now();
    this.settleTimerId = setInterval(() => {
      const t: number = (Date.now() - this.settleStart) / 220;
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
    this.settleGlyph = [];
  }

  private drawSettle(alpha: number): void {
    if (!this.liveReady || this.boardSide <= 0 || this.settleGlyph.length === 0) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.liveCtx;
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, ctx.width, ctx.height);
    ctx.globalAlpha = alpha;
    ctx.strokeStyle = AppConstants.COLOR_VERMILION;
    ctx.lineWidth = AppConstants.PRACTICE_INK_WIDTH * (this.boardSide / AppConstants.GLYPH_SIZE);
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    // 一次可能落好几笔（整字提交时），一起淡出。
    // 字形坐标 → 屏幕：每帧都按**当前**边长投影，淡出中途改尺寸也不会错位。
    for (const trace of this.settleGlyph) {
      if (trace.length < 2) {
        continue;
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
    ctx.globalAlpha = 1;
  }

  // ---------- 绘制 ----------

  private redrawBg(): void {
    if (!this.bgReady || this.boardSide <= 0) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.bgCtx;
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, ctx.width, ctx.height);
    GlyphTransform.applyTo(ctx, this.boardSide);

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
    if (this.boardSide <= 0) {
      return;
    }
    if (this.pendingStrokes.length === 0 && this.currentStroke.length === 0) {
      return;
    }
    const width: number = AppConstants.PRACTICE_INK_WIDTH * (this.boardSide / AppConstants.GLYPH_SIZE);
    ctx.strokeStyle = AppConstants.COLOR_VERMILION;
    ctx.fillStyle = AppConstants.COLOR_VERMILION;
    ctx.lineWidth = width;
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    // 已抬手的那几笔 + 正在写的那一笔，全是朱砂（提交通过才落墨）
    for (const trace of this.pendingStrokes) {
      this.strokeTrace(ctx, trace, width);
    }
    this.strokeTrace(ctx, this.currentStroke, width);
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
          // 外层只负责量尺寸（不受限宽影响，避免「限宽 → 量小 → 判成单栏」的死锁）
          Column() {
            Flex({
              // 一棵树两种排布：页面自己够宽就左右分栏（板面在左、提示和按钮在右），
              // 否则上下单栏。换断点时子组件不重建，写到一半的笔迹不受影响。
              direction: this.twoPane ? FlexDirection.Row : FlexDirection.Column,
              // Flex 交叉轴默认 Start（Row/Column 才是 Center），必须显式 Stretch
              alignItems: ItemAlign.Stretch
            }) {
              // ① 板面区（进度 + 田字格）
              Column() {
                Text(this.finished
                  ? `完成 ${this.total()} / ${this.total()} 笔`
                  : (this.pendingCount > 0
                    ? `已写 ${this.progress + this.pendingCount} / ${this.total()} 笔`
                    : `第 ${this.progress + 1} / ${this.total()} 笔`))
                  .fontSize(15)
                  .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
                  .margin({ top: 10, bottom: 10 })

                // 板面的**量取容器**：它拿到多少空间，田字格就从这里算。
                // 三个硬规矩（写下来免得以后被改坏）：
                //   1. 只有这一层量尺寸，边长由 LayoutMath.boardSide 算出后钉死在内层 Stack 上；
                //   2. 内层 Stack 上不许加 padding/border/margin —— 触摸坐标的零点、
                //      画布的零点、边长的零点必须是同一个；
                //   3. 边长 > 0 才建内层子树，于是画布 onReady 一定发生在边长已知之后。
                Column() {
                  if (this.boardSide > 0) {
                    Stack() {
                      TianZiGe()
                      Canvas(this.bgCtx)
                        .width('100%')
                        .height('100%')
                        .onReady(() => {
                          this.bgReady = true;
                          this.redrawBg();
                        })
                      Canvas(this.liveCtx)
                        .width('100%')
                        .height('100%')
                        .onReady(() => {
                          this.liveReady = true;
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
              }
              .layoutWeight(1)

              // ② 提示 + 操作
              Column() {
                Text(this.hint.length === 0 ? ' ' : this.hint)
                  .fontSize(14)
                  .fontColor(this.isPraise() ? AppConstants.COLOR_VERMILION : AppConstants.COLOR_TEXT_SECONDARY)
                  .height(20)
                  .margin({ top: 12, bottom: 8 })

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
                      .enabled(this.pendingCount > 0)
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
                      .enabled(this.pendingCount > 0)
                      .onClick(() => this.rewrite())
                  }
                  .width('100%')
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
      .padding({ left: 8, right: 8, bottom: 20 })
    }
    .title(`写「${this.char}」`)
    .backgroundColor(AppConstants.COLOR_PAGE_BG)
  }
}
