import { AppConstants } from '../constants/AppConstants';

/**
 * 田字格背景：外框 + 十字虚线。铺满父容器，画在自带的 Canvas 上。
 */
@Component
export struct TianZiGe {
  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);

  build() {
    Canvas(this.ctx)
      .width('100%')
      .height('100%')
      .onReady(() => {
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
    this.ctx.lineWidth = 1.5;
    this.ctx.strokeRect(0.75, 0.75, w - 1.5, h - 1.5);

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
