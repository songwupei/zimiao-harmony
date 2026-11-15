import { common } from '@kit.AbilityKit';
import { AppConstants } from '../../../common/constants/AppConstants';
import { CharStrokeData, StrokeDataLoader } from '../../../common/utils/StrokeDataLoader';
import { Logger } from '../../../common/utils/Logger';
import { PathCmd, PathParser } from '../../../common/utils/PathParser';
import { GlyphTransform } from '../../../common/utils/GlyphTransform';
import { LayoutMath } from '../../../common/utils/LayoutMath';
import { ScoreResult, StrokeScorer } from '../../../common/utils/StrokeScorer';
import { PlaybackSettings } from '../../../common/utils/PlaybackSettings';
import { TianZiGe } from '../../../common/components/TianZiGe';

/**
 * 练习页：田字格 + 淡灰底图，用户在格子里按笔顺写，一笔一提交。
 *
 * 交互：在格子里写当前笔 → 「提交」校验（结构硬门 + 软分，见 StrokeScorer）→
 * 通过则落墨进入下一笔；不通过提示原因并自动播一次示范。
 * 判对的笔可以「回退」逐笔退回重写；通过后留在格子上的是用户自己的笔迹。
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
  /** 提示是否按“正向反馈”上色；由判定结果显式设置，不靠关键字匹配 */
  @State praiseHint: boolean = false;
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
  /** 当前这一笔的累计路径长（字形单位），用于画的过程中提示“不要来回涂” */
  private currentStrokeLen: number = 0;
  /** 这一笔已经提示过涂画，避免每个 Move 都刷屏 */
  private scribbleHinted: boolean = false;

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

  /** 看示范：沿当前目标笔中线跑一个小圆点，失败后自动播一次 */
  private demoTimerId: number = -1;
  private demoDelayId: number = -1;
  private demoStart: number = 0;
  private demoDuration: number = 800;
  /** 全局配速，示范圆点跟着缩放 */
  private speed: number = 1;
  private demoIndex: number = -1;
  /** 示范圆点的字形坐标；空数组表示当前没有示范 */
  private demoPoint: number[] = [];
  @State demoRunning: boolean = false;

  /** 深浅模式切换时重绘（值本身没用，只看变化） */
  @StorageProp('colorModeTick') @Watch('onThemeChanged') colorModeTick: number = 0;

  aboutToDisappear(): void {
    this.stopSettle();
    this.stopDemoDelay();
    this.stopDemo(false); // 页面正在销毁，别再把计时器回调画到画布上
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
    this.speed = PlaybackSettings.read(ctx);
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
        this.hint = '可以整字一起提交，也可以一笔一提交';
        this.praiseHint = false;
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
    // 抬手才提交；Cancel 是系统/手势抢走了触摸，半截笔迹必须丢弃，
    // 不能像旧代码那样也走 endStroke —— 那会把“幽灵笔画”收进待提交列表。
    if (event.type === TouchType.Up) {
      this.endStroke();
      this.drawLive();
      return;
    }
    if (event.type === TouchType.Cancel) {
      this.cancelStroke();
      this.drawLive();
      return;
    }
    // 多指/手掌：第一根手指按下的那一刻就判定；如果第二根手指在写的过程中
    // 加入，也把当前这一笔作废，避免两根手指的连线被当成笔画。
    if (event.touches.length > 1) {
      this.cancelStroke();
      this.hint = '用一根手指写，一次写一笔';
      this.praiseHint = false;
      this.drawLive();
      return;
    }
    if (event.touches.length === 0) {
      return;
    }
    const t: TouchObject = event.touches[0];
    if (event.type === TouchType.Down) {
      this.stopDemoDelay(); // 自动示范还没开始就作罢
      this.stopDemo(); // 孩子开始写了，示范让位
      // 落墨淡出还在跑的话先停掉：淡出帧只画 settleGlyph，会把刚下笔的这一笔盖掉。
      // 已通过的笔迹早已在 bg 层，不需要它继续淡出。
      this.stopSettle();
      this.currentStroke = [this.toGlyph(t.x, t.y)];
      this.currentStrokeLen = 0;
      this.scribbleHinted = false;
      this.lastTouchX = t.x;
      this.lastTouchY = t.y;
      this.drawing = true;
      this.hint = '';
      this.praiseHint = false;
      this.drawLive();
    } else if (event.type === TouchType.Move && this.drawing) {
      const dx: number = t.x - this.lastTouchX;
      const dy: number = t.y - this.lastTouchY;
      if (dx * dx + dy * dy < 4) {
        return; // 移动不足 2vp 的点忽略
      }
      this.lastTouchX = t.x;
      this.lastTouchY = t.y;
      const g: number[] = this.toGlyph(t.x, t.y);
      const prev: number[] | undefined = this.currentStroke[this.currentStroke.length - 1];
      if (prev !== undefined) {
        const gx: number = g[0] - prev[0];
        const gy: number = g[1] - prev[1];
        this.currentStrokeLen += Math.sqrt(gx * gx + gy * gy);
      }
      this.currentStroke.push(g);
      this.warnIfScribbling();
      this.drawLive();
    }
  }

  /** 丢弃当前这一笔（Cancel / 多指），不进入待提交列表 */
  private cancelStroke(): void {
    this.drawing = false;
    this.currentStroke = [];
    this.currentStrokeLen = 0;
    this.scribbleHinted = false;
  }

  /**
   * 抬手：把这一笔收进待提交列表 —— 一次写完整个字就是「抬手 N 次」。
   * 只有一两个点的误触不算一笔；但**点画**例外：指尖点一下就是一个点，
   * 允许单点成笔（打分器对点画另有只看落点的分支）。
   */
  private endStroke(): void {
    this.drawing = false;
    const target: number = this.progress + this.pendingStrokes.length;
    const minPts: number = target < this.dataRef.medians.length &&
      StrokeScorer.isDot(this.dataRef.medians[target]) ? 1 : 2;
    if (this.currentStroke.length >= minPts) {
      this.pendingStrokes.push(this.currentStroke);
      // pendingCount 是 @State：它变了「已写 N 笔」和提交按钮才跟着变
      this.pendingCount = this.pendingStrokes.length;
    }
    this.currentStroke = [];
    this.currentStrokeLen = 0;
    this.scribbleHinted = false;
  }

  /**
   * 画的过程中做一次便宜的涂画预警：路径长度已经超过目标笔两倍多，
   * 不用等提交就知道这一笔在来回涂。真正的判定仍在 StrokeScorer。
   */
  private warnIfScribbling(): void {
    // 正在写的是「已通过 + 已抬手待提交」之后的那一笔，不能只看 progress
    const target: number = this.progress + this.pendingStrokes.length;
    if (this.scribbleHinted || target >= this.dataRef.medians.length) {
      return;
    }
    const targetLen: number = StrokeScorer.medianLength(this.dataRef.medians[target]);
    if (targetLen <= 0) {
      return;
    }
    // 短笔画（点）按固定下限放宽，避免正常手抖就触发
    const limit: number = Math.max(targetLen * 2.2, 200);
    if (this.currentStrokeLen > limit) {
      this.scribbleHinted = true;
      this.hint = '顺着灰色笔画一笔写过去，不要来回涂';
      this.praiseHint = false;
    }
  }

  // ---------- 提交 / 回退 ----------

  /**
   * 提交：从第 progress 笔起，把待提交的笔迹**从头逐笔**与标准笔顺比对。
   *
   * - 对的笔照单接受（落墨），遇到第一笔不对就停 —— 已经对的部分留着，
   *   用户从错的那一笔接着改，不必整字重来。
   * - 于是「写一笔就提交」和「整字写完再提交」是同一套逻辑的两个特例，
   *   不需要分成两种模式。
   * - 失败后自动给当前目标笔播一次示范；孩子一开始写就取消。
   */
  private submit(): void {
    this.endStroke(); // 保险：手还没抬就点了提交
    this.stopDemoDelay();
    this.stopDemo();
    const written: number[][][] = this.pendingStrokes;
    if (written.length === 0) {
      this.hint = '先在田字格里写一笔';
      this.praiseHint = false;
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
      // 点画允许单点：孩子用指尖点一下就是一笔，打分器对点画只看落点
      const minPts: number = StrokeScorer.isDot(medians[target]) ? 1 : 3;
      if (written[i].length < minPts) {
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
      // 一笔都没过：笔迹留着让人对照示范，提示里告诉孩子下一步按哪里
      this.hint = `第 ${failAt + 1} 笔：${failHint}。点「回退」清掉重写`;
      this.praiseHint = false;
      this.startDemoAfter(failAt, 350);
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
      this.praiseHint = true;
    } else if (rest.length > 0) {
      this.hint = `前 ${this.progress} 笔对了，第 ${failAt + 1} 笔：${failHint}。点「回退」重写`;
      this.praiseHint = false;
      // 等落墨过渡结束再播示范，避免两个动画抢 live 画布
      this.startDemoAfter(this.progress, 300);
    } else {
      this.hint = `对了，继续写第 ${this.progress + 1} 笔`;
      this.praiseHint = true;
    }
    this.redrawBg();
    this.startSettle(settled); // 朱砂淡出、露出墨色
  }

  /**
   * 回退（原「重写」）：
   *   1. 有未提交笔迹 → 先清空 pending（草稿，一次清掉最顺手）；
   *   2. 没有 pending、但有已通过笔画 → 退掉最后一笔已通过的，回到那一笔重写；
   *   3. 连续点按可以一笔一笔往前退，直到第 1 笔。
   *
   * 旧版只做第 1 步，且按钮只在 pendingCount > 0 时可用，于是「系统判对的笔」
   * 一笔也退不了。doneTraces 与 progress 一一对应，直接 pop 即可，不需要新状态。
   */
  private back(): void {
    this.stopSettle();
    this.stopDemoDelay();
    this.stopDemo();
    this.currentStroke = [];
    this.drawing = false;
    this.currentStrokeLen = 0;
    this.scribbleHinted = false;
    this.praiseHint = false;
    if (this.pendingStrokes.length > 0) {
      this.pendingStrokes = [];
      this.pendingCount = 0;
      this.hint = '清掉了还没提交的笔迹';
    } else if (this.progress > 0) {
      this.progress -= 1;
      if (this.doneTraces.length > 0) {
        this.doneTraces.pop();
      }
      this.finished = false;
      this.hint = `退回第 ${this.progress + 1} 笔，重写这一笔`;
    } else {
      this.hint = '';
    }
    this.redrawBg();
    this.drawLive();
  }

  private again(): void {
    this.stopSettle();
    this.stopDemoDelay();
    this.stopDemo();
    this.progress = 0;
    this.doneTraces = [];
    this.pendingStrokes = [];
    this.pendingCount = 0;
    this.currentStroke = [];
    this.currentStrokeLen = 0;
    this.scribbleHinted = false;
    this.drawing = false;
    this.finished = false;
    this.hint = '';
    this.praiseHint = false;
    this.redrawBg();
    this.drawLive();
  }

  /** 提示是否用暖色（成功）。由判定结果显式设置，不再按关键字猜。 */
  private isPraise(): boolean {
    return this.praiseHint;
  }

  // ---------- 看示范：沿当前目标笔中线跑一个小圆点 ----------

  private startDemoAfter(index: number, delayMs: number): void {
    this.stopDemoDelay();
    if (index < 0 || index >= this.dataRef.medians.length) {
      return;
    }
    this.demoDelayId = setTimeout(() => {
      this.demoDelayId = -1;
      this.startDemo(index);
    }, delayMs);
  }

  private stopDemoDelay(): void {
    if (this.demoDelayId !== -1) {
      clearTimeout(this.demoDelayId);
      this.demoDelayId = -1;
    }
  }

  private startDemo(index: number): void {
    this.stopDemo();
    this.stopSettle(); // 落墨淡出帧只画 settleGlyph，会盖掉示范圆点
    if (!this.loaded || this.finished || this.drawing || index < 0 ||
        index >= this.dataRef.medians.length || this.boardSide <= 0) {
      return;
    }
    const median: number[][] = this.dataRef.medians[index];
    if (median.length < 2) {
      return;
    }
    const len: number = StrokeScorer.medianLength(median);
    this.demoIndex = index;
    this.demoStart = Date.now();
    const base: number = Math.max(600, Math.min(1500, len * 1.8));
    this.demoDuration = Math.round(Math.max(AppConstants.ANIM_SCALED_MIN_MS,
      Math.min(AppConstants.ANIM_SCALED_MAX_MS, base / Math.max(0.25, this.speed))));
    this.demoRunning = true;
    this.demoTimerId = setInterval(() => {
      const t: number = (Date.now() - this.demoStart) / this.demoDuration;
      if (t >= 1) {
        this.stopDemo();
        return;
      }
      const pts: number[][] = PathParser.prefixUpTo(median, t);
      this.demoPoint = pts.length > 0 ? pts[pts.length - 1] : [];
      this.drawLive();
    }, AppConstants.FRAME_INTERVAL_MS);
  }

  private stopDemo(redraw: boolean = true): void {
    if (this.demoTimerId !== -1) {
      clearInterval(this.demoTimerId);
      this.demoTimerId = -1;
    }
    this.demoIndex = -1;
    this.demoPoint = [];
    this.demoRunning = false;
    if (redraw) {
      this.drawLive();
    }
  }

  private toggleDemo(): void {
    this.stopDemoDelay();
    if (this.demoRunning) {
      this.stopDemo();
      return;
    }
    this.startDemo(this.progress);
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
    ctx.fillStyle = AppConstants.COLOR_VERMILION;
    ctx.lineWidth = AppConstants.PRACTICE_INK_WIDTH * (this.boardSide / AppConstants.GLYPH_SIZE);
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    // 一次可能落好几笔（整字提交时），一起淡出。
    // 字形坐标 → 屏幕：每帧都按**当前**边长投影，淡出中途改尺寸也不会错位。
    for (const trace of this.settleGlyph) {
      if (trace.length === 1) {
        // 点画的单点笔迹：画成圆点，不然落墨动画里什么都看不到
        const p: number[] = this.toScreen(trace[0][0], trace[0][1]);
        ctx.beginPath();
        ctx.arc(p[0], p[1], ctx.lineWidth / 2, 0, Math.PI * 2);
        ctx.fill();
        continue;
      }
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
    ctx.fillStyle = AppConstants.COLOR_STROKE_DONE;
    ctx.lineWidth = AppConstants.PRACTICE_INK_WIDTH;
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    for (const trace of this.doneTraces) {
      if (trace.length === 1) {
        // 点画的单点笔迹：画成圆点，不然「点一下」通过后看不出落墨
        ctx.beginPath();
        ctx.arc(trace[0][0], trace[0][1], AppConstants.PRACTICE_INK_WIDTH / 2, 0, Math.PI * 2);
        ctx.fill();
        continue;
      }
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
    // 当前这一笔的起笔点：一个小朱砂点。孩子先看准从哪儿下笔，
    // 比只把整笔加深更容易照着写；写完/没数据时不画。
    if (this.progress < this.dataRef.medians.length) {
      const median: number[][] = this.dataRef.medians[this.progress];
      if (median.length > 0) {
        ctx.fillStyle = AppConstants.COLOR_VERMILION;
        ctx.globalAlpha = 0.22;
        ctx.beginPath();
        ctx.arc(median[0][0], median[0][1], 26, 0, Math.PI * 2);
        ctx.fill();
        ctx.globalAlpha = 1;
        ctx.beginPath();
        ctx.arc(median[0][0], median[0][1], 12, 0, Math.PI * 2);
        ctx.fill();
      }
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
    if (this.pendingStrokes.length === 0 && this.currentStroke.length === 0 &&
        this.demoPoint.length === 0) {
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
    // 示范：沿标准中线跑的圆点，带一圈淡光晕
    if (this.demoPoint.length >= 2) {
      const p: number[] = this.toScreen(this.demoPoint[0], this.demoPoint[1]);
      const r: number = Math.max(5, width * 0.55);
      ctx.fillStyle = AppConstants.COLOR_VERMILION;
      ctx.globalAlpha = 0.22;
      ctx.beginPath();
      ctx.arc(p[0], p[1], r * 2.1, 0, Math.PI * 2);
      ctx.fill();
      ctx.globalAlpha = 1;
      ctx.beginPath();
      ctx.arc(p[0], p[1], r, 0, Math.PI * 2);
      ctx.fill();
    }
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
                // 失败提示可能带“前 N 笔对了，第 M 笔：…”的前缀，留两行，
                // 否则窄面板里第二行会被固定高度裁掉
                Text(this.hint.length === 0 ? ' ' : this.hint)
                  .fontSize(14)
                  .fontColor(this.isPraise() ? AppConstants.COLOR_VERMILION : AppConstants.COLOR_TEXT_SECONDARY)
                  .width('100%')
                  .height(38)
                  .maxLines(2)
                  .textAlign(TextAlign.Center)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .margin({ top: 10, bottom: 6 })

                if (this.finished) {
                  // 写完也能回退：退掉最后一笔，改到满意为止
                  Row() {
                    Button('回退')
                      .type(ButtonType.Normal)
                      .borderRadius(8)
                      .fontSize(16)
                      .height(46)
                      .layoutWeight(1)
                      .backgroundColor(AppConstants.COLOR_CARD_BG)
                      .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
                      .border({ width: 1, color: AppConstants.COLOR_HAIRLINE })
                      .enabled(this.progress > 0)
                      .onClick(() => this.back())

                    Button('再练一遍')
                      .type(ButtonType.Normal)
                      .borderRadius(8)
                      .fontSize(16)
                      .height(46)
                      .layoutWeight(1)
                      .backgroundColor(AppConstants.COLOR_INK)
                      .fontColor(AppConstants.COLOR_ON_INK)
                      .margin({ left: 12 })
                      .onClick(() => this.again())
                  }
                  .width('100%')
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

                    Button('回退')
                      .type(ButtonType.Normal)
                      .borderRadius(8)
                      .fontSize(16)
                      .height(46)
                      .layoutWeight(1)
                      .backgroundColor(AppConstants.COLOR_CARD_BG)
                      .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
                      .border({ width: 1, color: AppConstants.COLOR_HAIRLINE })
                      .margin({ left: 8 })
                      .enabled(this.pendingCount + this.progress > 0)
                      .onClick(() => this.back())

                    Button(this.demoRunning ? '停止' : '看示范')
                      .type(ButtonType.Normal)
                      .borderRadius(8)
                      .fontSize(16)
                      .height(46)
                      .layoutWeight(1)
                      .backgroundColor(AppConstants.COLOR_CARD_BG)
                      .fontColor(this.demoRunning ? AppConstants.COLOR_VERMILION : AppConstants.COLOR_TEXT_PRIMARY)
                      .border({ width: 1, color: AppConstants.COLOR_HAIRLINE })
                      .margin({ left: 8 })
                      .onClick(() => this.toggleDemo())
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
