import { AppConstants } from '../constants/AppConstants';

/**
 * 田字格：练字本上的那个绿格子（外框 + 十字虚线）。
 * 铺满父容器，画在自带的 Canvas 上。
 */
@Component
export struct TianZiGe {
  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  /** 深浅模式切换时重绘（值本身没用，只看变化） */
  @StorageProp('colorModeTick') @Watch('onThemeChanged') colorModeTick: number = 0;

  private onThemeChanged(): void {
    this.draw();
  }

  build() {
    Canvas(this.ctx)
      .width('100%')
      .height('100%')
      .onReady(() => {
        this.draw();
      })
      // 尺寸变化兜底：onReady 的文档只说「组件构造完成时」触发，没承诺尺寸变化会重发。
      // 这里本来就是现量现画（draw 里读 ctx.width/height），多触发一次没有代价。
      .onAreaChange((_o: Area, _n: Area) => {
        this.draw();
      })
  }

  private draw(): void {
    const w: number = this.ctx.width;
    const h: number = this.ctx.height;
    if (w <= 0 || h <= 0) {
      return;
    }
    this.ctx.clearRect(0, 0, w, h);

    // 外框
    this.ctx.setLineDash([]);
    this.ctx.strokeStyle = AppConstants.COLOR_GRID_BORDER;
    this.ctx.lineWidth = 1.4;
    this.ctx.strokeRect(0.7, 0.7, w - 1.4, h - 1.4);

    // 十字虚线
    this.ctx.strokeStyle = AppConstants.COLOR_GRID_LINE;
    this.ctx.lineWidth = 1;
    this.ctx.setLineDash([6, 6]);
    this.ctx.beginPath();
    this.ctx.moveTo(w / 2, 0);
    this.ctx.lineTo(w / 2, h);
    this.ctx.moveTo(0, h / 2);
    this.ctx.lineTo(w, h / 2);
    this.ctx.stroke();
    this.ctx.setLineDash([]);
  }
}
