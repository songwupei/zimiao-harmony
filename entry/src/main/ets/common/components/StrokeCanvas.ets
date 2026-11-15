import { AppConstants } from '../constants/AppConstants';
import { CharStrokeData } from '../utils/StrokeDataLoader';
import { PathCmd, PathParser } from '../utils/PathParser';
import { GlyphTransform } from '../utils/GlyphTransform';
import { AnimTiming } from '../utils/AnimTiming';

/**
 * 笔顺绘制画布：两层 Canvas——底层画已完成的笔画，顶层只画正在书写的那一笔。
 * 顶层用 destination-in 把笔画轮廓与“沿中线推进的粗折线”求交，做出运笔效果；
 * 接近收笔时直接整笔落墨，抹掉遮罩前缘的毛刺。
 *
 * 命令接口（父组件通过 @Prop + @Watch 驱动）：
 *   drawnStrokes  静态绘制前 n 笔
 *   stopToken     自增 → 停止动画、清空顶层
 *   playToken     自增 → 从第 0 笔开始播放；**逐笔接力由画布自己完成**
 *                 （完成一笔后同一 tick 直接开始下一笔，不经过父组件状态往返——
 *                  曾经的"父组件传下一笔序号"方案里，@Prop 按声明顺序同步，
 *                  playToken 的 @Watch 会先于序号属性更新触发，导致每次都重播上一笔）
 */
@Component
export struct StrokeCanvas {
  /** 不可变数据：数据就绪后才创建本组件，之后不再变化 */
  charData: CharStrokeData = { strokes: [], medians: [] };
  @Prop @Watch('onDrawnChanged') drawnStrokes: number = 0;
  @Prop @Watch('onStopToken') stopToken: number = 0;
  @Prop @Watch('onPlayToken') playToken: number = 0;
  @Prop @Watch('onSpeedChanged') speed: number = AppConstants.DEFAULT_SPEED;
  /** 深浅模式切换时重绘（值本身没用，只看变化） */
  @StorageProp('colorModeTick') @Watch('onThemeChanged') colorModeTick: number = 0;

  /** 某一笔开始书写 */
  onStrokeStart: (index: number) => void = (index: number) => {};
  /** 某一笔书写完成（父组件据此接力下一笔） */
  onStrokeDone: (index: number) => void = (index: number) => {};
  /** 超出最后一笔时的兜底事件 */
  onPlayFinished: () => void = () => {};

  private doneCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private animCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private doneReady: boolean = false;
  private animReady: boolean = false;

  private paths: Path2D[] = [];
  private medianLens: number[] = [];

  private timerId: number = -1;
  private animIndex: number = -1;
  private animStartMs: number = 0;
  private animDurMs: number = 0;

  /** 当前笔画进度（0..1） */
  private progress: number = 0;
  /** 是否处于连播中：画布自己负责一笔接一笔（不依赖父组件的状态往返） */
  private chaining: boolean = false;
  /** 落墨过渡：写完的笔画朱砂渐隐，露出底下的墨色 */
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
        // 尺寸变化兜底（onReady 不承诺尺寸变化会重发）。两个重绘函数本来就是
        // 现量现画 + 幂等，且不动动画状态 —— 尺寸变化不会打断正在播的笔顺。
        .onAreaChange((_o: Area, _n: Area) => {
          this.redrawDone();
        })
      Canvas(this.animCtx)
        .width('100%')
        .height('100%')
        .onReady(() => {
          this.animReady = true;
        })
        .onAreaChange((_o: Area, _n: Area) => {
          this.redrawAnimLayer(this.animIndex >= 0 ? this.progress : -1);
        })
    }
    .width('100%')
    .height('100%')
  }

  // ---------- 静态层 ----------

  private onDrawnChanged(): void {
    this.redrawDone();
  }

  private onStopToken(): void {
    this.stopAnim();
  }

  private onThemeChanged(): void {
    this.redrawDone();
    this.redrawAnimLayer(this.animIndex >= 0 ? this.progress : -1);
  }

  private onPlayToken(): void {
    this.chaining = true;
    this.startAnimation(0);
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

  // ---------- 动画 ----------

  private startAnimation(from: number): void {
    // 只停当前笔的计时器，不清动画层：上一笔可能还在落墨淡出
    this.clearTimer();
    this.animIndex = -1;
    if (from < 0 || from >= this.paths.length) {
      this.stopAnim();
      this.onPlayFinished();
      return;
    }
    if (from === 0) {
      // 新一轮播放：清掉落墨临时状态
      this.stopFade();
    }
    this.animIndex = from;
    this.progress = 0;
    this.animStartMs = Date.now();
    const len: number = this.medianLens[from];
    this.animDurMs = AnimTiming.strokeDuration(len, this.speed);
    this.onStrokeStart(from);
    this.redrawAnimLayer(0);
    this.timerId = setInterval(() => {
      const t: number = (Date.now() - this.animStartMs) / this.animDurMs;
      if (t >= 1) {
        this.progress = 1;
        this.redrawAnimLayer(1);
        this.clearTimer();
        const finished: number = this.animIndex;
        this.animIndex = -1;
        this.startFade(finished); // 朱砂淡出，父组件同时把这一笔画成墨色
        this.onStrokeDone(finished);
        // 画布自己接力下一笔：同一 tick 开始，不等父组件状态往返
        if (this.chaining && finished + 1 < this.paths.length) {
          this.startAnimation(finished + 1);
        } else if (this.chaining) {
          this.chaining = false;
          this.onPlayFinished();
        }
      } else {
        this.progress = t;
        this.redrawAnimLayer(t);
      }
    }, AppConstants.FRAME_INTERVAL_MS);
  }

  /**
   * 播放中切配速：当前这一笔按新速度从头重播，chaining 保持，后面的笔继续。
   * 不在动画中（静态笔画/暂停）时什么都不做，下一次播放自然用新速度。
   */
  private onSpeedChanged(): void {
    if (this.animIndex < 0 || !this.animReady) {
      return;
    }
    const idx: number = this.animIndex;
    this.startAnimation(idx);
  }

  private stopAnim(): void {
    this.chaining = false;
    this.clearTimer();
    this.stopFade();
    this.animIndex = -1;
    this.clearAnimLayer();
  }

  // ---------- 落墨过渡 ----------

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
   * 重绘动画层：正在落墨淡出的笔画 + 正在书写的笔画。
   * progress = -1 表示当前没有正在书写的笔画（只画淡出层）。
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

    // 1) 落墨过渡中：朱砂渐隐（底下 done 层已是墨色）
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
    ctx.save();
    ctx.fillStyle = AppConstants.COLOR_STROKE_ANIM;
    ctx.fill(this.paths[this.animIndex]);
    if (progress < AppConstants.ANIM_SNAP_PROGRESS) {
      // 只保留“沿中线已扫过”的部分：destination-in 用粗折线的覆盖范围做遮罩。
      // 带宽按中线长度自适应：短笔画（点、短撇）用固定带宽会一上来就盖住整笔，
      // 看上去像“突然出现”而不是写出来的。
      const band: number = Math.min(AppConstants.STROKE_BAND_WIDTH,
        Math.max(AppConstants.STROKE_BAND_MIN_WIDTH, this.medianLens[this.animIndex] * 0.9));
      ctx.globalCompositeOperation = 'destination-in';
      ctx.strokeStyle = '#000000';
      ctx.lineWidth = band;
      ctx.lineCap = 'round';
      ctx.lineJoin = 'round';
      const pts: number[][] = PathParser.prefixUpTo(this.charData.medians[this.animIndex], progress);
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
