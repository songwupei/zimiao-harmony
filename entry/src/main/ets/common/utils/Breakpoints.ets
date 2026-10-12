import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { AppConstants } from '../constants/AppConstants';
import { Logger } from './Logger';

/**
 * 窗口断点广播：把「窗口够不够宽屏」写进 AppStorage，
 * 各处沿用工程既有的 `@StorageProp + @Watch` 模式消费（同 colorModeTick）。
 *
 * ## 为什么不用 mediaquery（2026-10-12 实测踩过）
 *
 * 第一版用的是 `UIContext.getMediaQuery().matchMediaSync('(min-width: 600vp)')`，
 * 在平板上（窗口实测 1440×960vp）**恒为 false**，且换了五种条件串写法
 * （`(min-width: 600vp)` / `(width>=600vp)` / `(width >= 600vp)` /
 * `(min-width:600vp)` / `(width>600vp)`）全部为 false，之后也没有 change 回调。
 * 看日志能确认窗口就是 1440×960vp，所以不是时机问题 —— `matches` 是
 * **注册那一刻**的快照（aboutToAppear 时 UI 还没排布，量到 0×0），而首帧排布
 * 完成后没人再刷新它。mediaquery 这条路在本工程的用法下不可靠，弃用。
 *
 * ## 现在：window API
 *
 * `window.getLastWindow(ctx)` 拿窗口对象，`getWindowProperties().windowRect`
 * 给当前尺寸（px），`on('windowSizeChange')` 在尺寸变化时回调 —— 折叠展开、
 * 旋转、进/出分栏、拖分屏条都会走到。px2vp 换回 vp 后按 BP_WIDE_VP /
 * BP_MIN_HEIGHT_VP 判定，**顺便把真实尺寸打进日志**，比 mediaquery 的
 * 布尔值好排查得多。
 *
 * 注册点仍是组件里（`Index.aboutToAppear`）—— 要 UI 上下文才能拿窗口。
 */
export class Breakpoints {
  /** AppStorage 里的键：窗口是否够宽屏（宽和高都达标） */
  static readonly KEY_WIDE: string = 'layoutWide';

  private static win: window.Window | undefined = undefined;
  private static onSize: ((size: window.Size) => void) | undefined = undefined;

  /**
   * 注册并广播。幂等：重复调用只注册一次，但每次都会重新广播一次当前值
   * （重进页面时要能拿到准的）。
   */
  static attach(ctx: common.Context): void {
    if (Breakpoints.win === undefined) {
      window.getLastWindow(ctx)
        .then((w: window.Window) => {
          // then 里再判一次：可能有两个 attach 并发进来
          if (Breakpoints.win !== undefined) {
            Breakpoints.publishFrom(w);
            return;
          }
          Breakpoints.win = w;
          const cb: (size: window.Size) => void = (size: window.Size) => {
            Breakpoints.publish(size.width, size.height);
          };
          Breakpoints.onSize = cb;
          try {
            w.on('windowSizeChange', cb);
          } catch (err) {
            Logger.error(`监听窗口尺寸失败：${(err as Error).message}`);
          }
          Breakpoints.publishFrom(w);
        })
        .catch((err: Error) => {
          Logger.error(`拿窗口失败，断点按窄屏处理：${err.message}`);
          AppStorage.setOrCreate<boolean>(Breakpoints.KEY_WIDE, false);
        });
    } else {
      Breakpoints.publishFrom(Breakpoints.win);
    }
  }

  static detach(): void {
    const w: window.Window | undefined = Breakpoints.win;
    const cb: ((size: window.Size) => void) | undefined = Breakpoints.onSize;
    if (w !== undefined && cb !== undefined) {
      try {
        w.off('windowSizeChange', cb);
      } catch (err) {
        Logger.warn(`注销窗口尺寸监听失败：${(err as Error).message}`);
      }
    }
    Breakpoints.win = undefined;
    Breakpoints.onSize = undefined;
  }

  static isWide(): boolean {
    return AppStorage.get<boolean>(Breakpoints.KEY_WIDE) === true;
  }

  /** 读当前窗口属性并广播 */
  private static publishFrom(w: window.Window): void {
    try {
      const rect: window.Rect = w.getWindowProperties().windowRect;
      Breakpoints.publish(rect.width, rect.height);
    } catch (err) {
      Logger.error(`读窗口尺寸失败：${(err as Error).message}`);
    }
  }

  /** px 尺寸 → vp → 判定宽屏 */
  private static publish(pxW: number, pxH: number): void {
    const vpW: number = Math.round(px2vp(pxW));
    const vpH: number = Math.round(px2vp(pxH));
    const wide: boolean = vpW >= AppConstants.BP_WIDE_VP && vpH >= AppConstants.BP_MIN_HEIGHT_VP;
    const prev: boolean | undefined = AppStorage.get<boolean>(Breakpoints.KEY_WIDE);
    if (prev !== wide) {
      // 把真实尺寸打出来：断点不对时一眼能看出是尺寸没拿到还是判定错了
      Logger.info(`断点：窗口 ${vpW}×${vpH}vp → ${wide ? '宽屏' : '窄屏'}`
        + `（阈值 宽≥${AppConstants.BP_WIDE_VP} 高≥${AppConstants.BP_MIN_HEIGHT_VP}）`);
    }
    AppStorage.setOrCreate<boolean>(Breakpoints.KEY_WIDE, wide);
  }
}
