import { AppConstants } from '../constants/AppConstants';
import { CharStrokeData } from '../utils/StrokeDataLoader';
import { PathCmd, PathParser } from '../utils/PathParser';
import { GlyphTransform } from '../utils/GlyphTransform';

/**
 * 笔顺绘制画布：三层 Canvas。
 *
 * - done 层：静态已完成笔画（上一笔/下一笔步进、播放结束后的持久画面）
 * - play 层：**播放期间**已完成笔画的墨色。收到某一笔完成事件的同一帧直接落墨
 *   （同一次 JS 调用里画上去，不经过任何父组件状态传递），因此红→墨是原子的
 * - anim 层：正在书写的笔画 + 刚落墨那一笔的朱砂淡出
 *
 * 踩过的坑：曾经用"anim 层朱砂 + done 层墨色"跨层衔接，墨色要等父组件
 * @Prop 状态同步（下一 vsync 甚至更晚）才出现，中间那份"白色的同一笔"
 * 会透过遮罩露在红笔前方——真机上看就像"白色顺着红笔又画了一遍、落墨很慢"。
 * 现在播放期间 done 层被清空且忽略父组件中间态，播放画面全部由 play/anim 两层
 * 在各自的事件帧里直接画，不存在任何等待。
 */
@Component
export struct StrokeCanvas {
  /** 不可变数据：数据就绪后才创建本组件，之后不再变化 */
  charData: CharStrokeData = { strokes: [], medians: [] };
  @Prop @Watch('onDrawnChanged') drawnStrokes: number = 0;
  @Prop @Watch('onStopToken') stopToken: number = 0;
  @Prop @Watch('onPlayToken') playToken: number = 0;
  @Prop playFrom: number = 0;
  @Prop speed: number = AppConstants.DEFAULT_SPEED;
  /** 深浅模式切换时重绘（值本身没用，只看变化） */
  @StorageProp('colorModeTick') @Watch('onThemeChanged') colorModeTick: number = 0;

  /** 某一笔开始书写 */
  onStrokeStart: (index: number) => void = (index: number) => {};
  /** 某一笔书写完成（父组件据此接力下一笔） */
  onStrokeDone: (index: number) => void = (index: number) => {};
  /** 超出最后一笔时的兜底事件 */
  onPlayFinished: () => void = () => {};

  private doneCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private playCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private animCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private doneReady: boolean = false;
  private playReady: boolean = false;
  private animReady: boolean = false;

  private paths: Path2D[] = [];
  private medianLens: number[] = [];

  private timerId: number = -1;
  private animIndex: number = -1;
  private animStartMs: number = 0;
  private animDurMs: number = 0;
  /** 当前笔画进度（0..1），主题切换重绘时要用 */
  private progress: number = 0;

  /** 播放是否进行中：期间 done 层让位，画面由 play/anim 层负责 */
  private playbackActive: boolean = false;
  /** play 层已落墨的笔画数 */
  private playDoneCount: number = 0;

  /** 落墨过渡：朱砂快速淡出露出墨色 */
  private fadeIndex: number = -1;
  private fadeStartMs: number = 0;
  private fadeTimerId: number = -1;

  aboutToAppear(): void {
    this.paths = this.charData.strokes.map((s: string) => {
      const cmds: PathCmd[] = PathParser.parse(s);
      return PathParser.buildPath2D(cmds);
    });
    this.medianLens = this.charData.medians.map((m: number[][]) => PathParser.medianLength(m));
  }

  aboutToDisappear(): void {
    this.stopAnim();
  }

  build() {
    Stack() {
      Canvas(this.doneCtx)
        .width('100%')
        .height('100%')
        .onReady(() => {
          this.doneReady = true;
          this.redrawDone();
        })
      Canvas(this.playCtx)
        .width('100%')
        .height('100%')
        .onReady(() => {
          this.playReady = true;
        })
      Canvas(this.animCtx)
        .width('100%')
        .height('100%')
        .onReady(() => {
          this.animReady = true;
        })
    }
    .width('100%')
    .height('100%')
  }

  // ---------- 静态层（done）----------

  private onDrawnChanged(): void {
    // 播放期间 done 层保持空，忽略父组件的中间态（否则未清理的旧内容
    // 会透过 anim 层的遮罩露出来，看起来像"白色的同一笔被重画"）
    if (this.playbackActive) {
      return;
    }
    this.redrawDone();
  }

  private onStopToken(): void {
    this.stopAnim();
  }

  private onThemeChanged(): void {
    this.redrawDone();
    this.redrawPlayLayer();
    this.redrawAnimLayer(this.animIndex >= 0 ? this.progress : -1);
  }

  private onPlayToken(): void {
    this.startAnimation(this.playFrom);
  }

  private redrawDone(): void {
    if (!this.doneReady) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.doneCtx;
    const size: number = Math.min(ctx.width, ctx.height);
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, ctx.width, ctx.height);
    if (size <= 0) {
      return;
    }
    GlyphTransform.applyTo(ctx, size);
    ctx.fillStyle = AppConstants.COLOR_STROKE_DONE;
    const n: number = Math.min(this.drawnStrokes, this.paths.length);
    for (let i = 0; i < n; i++) {
      ctx.fill(this.paths[i]);
    }
  }

  // ---------- 播放层（play）----------

  private clearPlayLayer(): void {
    this.playDoneCount = 0;
    if (!this.playReady) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.playCtx;
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, ctx.width, ctx.height);
  }

  private redrawPlayLayer(): void {
    if (!this.playReady) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.playCtx;
    const size: number = Math.min(ctx.width, ctx.height);
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, ctx.width, ctx.height);
    if (size <= 0) {
      return;
    }
    GlyphTransform.applyTo(ctx, size);
    ctx.fillStyle = AppConstants.COLOR_STROKE_DONE;
    const n: number = Math.min(this.playDoneCount, this.paths.length);
    for (let i = 0; i < n; i++) {
      ctx.fill(this.paths[i]);
    }
  }

  // ---------- 播放 ----------

  private startAnimation(from: number): void {
    this.clearTimer();
    this.animIndex = -1;
    if (from === 0 || !this.playbackActive) {
      // 新一轮播放：接管画面。play/done 两层都直接清空（不等父组件状态），
      // 上一轮的墨色/旧内容不可能再透出来
      this.playbackActive = true;
      this.clearPlayLayer();
      this.clearDoneLayer();
      this.stopFade();
    }
    if (from < 0 || from >= this.paths.length) {
      this.stopAnim();
      this.onPlayFinished();
      return;
    }
    this.playDoneCount = from; // 链条接力时与已完成笔数一致
    this.animIndex = from;
    this.progress = 0;
    this.animStartMs = Date.now();
    const len: number = this.medianLens[from];
    const base: number = Math.min(AppConstants.ANIM_MAX_MS,
      Math.max(AppConstants.ANIM_MIN_MS, len * AppConstants.ANIM_MS_PER_UNIT));
    this.animDurMs = base / Math.max(0.25, this.speed);
    this.onStrokeStart(from);
    this.redrawAnimLayer(0);
    this.timerId = setInterval(() => {
      const t: number = (Date.now() - this.animStartMs) / this.animDurMs;
      if (t >= 1) {
        this.completeStroke();
      } else {
        this.progress = t;
        this.redrawAnimLayer(t);
      }
    }, AppConstants.FRAME_INTERVAL_MS);
  }

  /** 一笔时间到：同一帧内落墨（play 层）+ 朱砂淡出 + 通知父组件接力 */
  private completeStroke(): void {
    this.clearTimer();
    const finished: number = this.animIndex;
    this.animIndex = -1;
    this.fillStrokeOnPlayLayer(finished);
    this.startFade(finished);
    this.redrawAnimLayer(-1);
    this.onStrokeDone(finished);
  }

  private fillStrokeOnPlayLayer(index: number): void {
    if (index >= this.playDoneCount) {
      this.playDoneCount = index + 1;
    }
    if (!this.playReady) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.playCtx;
    const size: number = Math.min(ctx.width, ctx.height);
    if (size <= 0) {
      return;
    }
    GlyphTransform.applyTo(ctx, size);
    ctx.fillStyle = AppConstants.COLOR_STROKE_DONE;
    ctx.fill(this.paths[index]);
  }

  private stopAnim(): void {
    this.clearTimer();
    this.stopFade();
    this.animIndex = -1;
    this.playbackActive = false;
    this.clearPlayLayer();
    this.clearAnimLayer();
  }

  private clearDoneLayer(): void {
    if (!this.doneReady) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.doneCtx;
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, ctx.width, ctx.height);
  }

  // ---------- 落墨过渡（anim 层）----------

  private startFade(index: number): void {
    this.stopFadeTimer();
    this.fadeIndex = index;
    this.fadeStartMs = Date.now();
    // 下一笔若马上开始，笔画计时器会顺带重绘淡出层；
    // 最后一笔没有后续计时器，用独立计时器把它淡完
    this.fadeTimerId = setInterval(() => {
      const t: number = (Date.now() - this.fadeStartMs) / AppConstants.ANIM_SETTLE_MS;
      if (this.fadeIndex < 0 || t >= 1) {
        this.fadeIndex = -1;
        this.stopFadeTimer();
      }
      if (this.animIndex < 0) {
        this.redrawAnimLayer(-1);
      }
    }, AppConstants.FRAME_INTERVAL_MS);
  }

  private stopFadeTimer(): void {
    if (this.fadeTimerId !== -1) {
      clearInterval(this.fadeTimerId);
      this.fadeTimerId = -1;
    }
  }

  private stopFade(): void {
    this.stopFadeTimer();
    this.fadeIndex = -1;
  }

  private clearTimer(): void {
    if (this.timerId !== -1) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  private clearAnimLayer(): void {
    if (!this.animReady) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.animCtx;
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, ctx.width, ctx.height);
  }

  /**
   * 重绘 anim 层。progress = -1 表示当前没有正在书写的笔画。
   * 依次画：落墨淡出中的朱砂 → 正在书写的笔画。
   */
  private redrawAnimLayer(progress: number): void {
    if (!this.animReady) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.animCtx;
    const size: number = Math.min(ctx.width, ctx.height);
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, ctx.width, ctx.height);
    if (size <= 0) {
      return;
    }
    GlyphTransform.applyTo(ctx, size);

    // 1) 落墨过渡：朱砂快速淡出（10ms 即瞬切）
    if (this.fadeIndex >= 0) {
      const ft: number = (Date.now() - this.fadeStartMs) / AppConstants.ANIM_SETTLE_MS;
      if (ft >= 1) {
        this.fadeIndex = -1;
      } else {
        ctx.save();
        ctx.globalAlpha = 1 - ft;
        ctx.fillStyle = AppConstants.COLOR_STROKE_ANIM;
        ctx.fill(this.paths[this.fadeIndex]);
        ctx.restore();
      }
    }

    // 2) 正在书写的笔画
    if (progress < 0 || this.animIndex < 0) {
      return;
    }
    const strokeIndex: number = this.animIndex;
    ctx.save();
    ctx.fillStyle = AppConstants.COLOR_STROKE_ANIM;
    ctx.fill(this.paths[strokeIndex]);
    if (progress < AppConstants.ANIM_SNAP_PROGRESS) {
      // 只保留“沿中线已扫过”的部分：destination-in 用粗折线的覆盖范围做遮罩。
      // 带宽按中线长度自适应：短笔画（点、短撇）用固定带宽会一上来就盖住整笔，
      // 看上去像“突然出现”而不是写出来的。
      const band: number = Math.min(AppConstants.STROKE_BAND_WIDTH,
        Math.max(AppConstants.STROKE_BAND_MIN_WIDTH, this.medianLens[strokeIndex] * 0.9));
      ctx.globalCompositeOperation = 'destination-in';
      ctx.strokeStyle = '#000000';
      ctx.lineWidth = band;
      ctx.lineCap = 'round';
      ctx.lineJoin = 'round';
      const pts: number[][] = PathParser.prefixUpTo(this.charData.medians[strokeIndex], progress);
      if (pts.length > 0) {
        ctx.beginPath();
        ctx.moveTo(pts[0][0], pts[0][1]);
        if (pts.length === 1) {
          // 只有一个点也要有个圆头，画一段零长度线
          ctx.lineTo(pts[0][0], pts[0][1]);
        } else {
          for (let i = 1; i < pts.length; i++) {
            ctx.lineTo(pts[i][0], pts[i][1]);
          }
        }
        ctx.stroke();
      }
      ctx.globalCompositeOperation = 'source-over';
    }
    ctx.restore();
  }
}
