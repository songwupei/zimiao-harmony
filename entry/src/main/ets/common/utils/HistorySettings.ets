import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { Logger } from './Logger';

const STORE_NAME: string = 'history';
const KEY_ENABLED: string = 'enabled';

/**
 * 「设置 → 记录查字历史」开关，默认开。
 *
 * 只存本机，不上传。关掉只停止新增，已有记录不删 —— 用户想清空是另一个
 * 动作（记录页的「清空」），别把两件事绑在一起。
 */
export class HistorySettings {
  private static loaded: boolean = false;
  private static enabled: boolean = true;

  /** 同步读，供详情页记录前判断；读失败按开处理，不因为设置读不到就丢记录 */
  static read(context: common.Context): boolean {
    if (HistorySettings.loaded) {
      return HistorySettings.enabled;
    }
    try {
      const store: preferences.Preferences = preferences.getPreferencesSync(context, { name: STORE_NAME });
      HistorySettings.enabled = store.getSync(KEY_ENABLED, true) === true;
    } catch (err) {
      Logger.error(`读查字记录开关失败，按默认（开）处理：${(err as Error).message}`);
      HistorySettings.enabled = true;
    }
    HistorySettings.loaded = true;
    return HistorySettings.enabled;
  }

  /** 已读过的缓存值；没读过时等于默认（开） */
  static cached(): boolean {
    return HistorySettings.enabled;
  }

  /** 保存并刷新缓存；失败抛出去，调用方负责回退 UI */
  static async save(context: common.Context, enabled: boolean): Promise<void> {
    const store: preferences.Preferences = preferences.getPreferencesSync(context, { name: STORE_NAME });
    store.putSync(KEY_ENABLED, enabled);
    await store.flush();
    HistorySettings.enabled = enabled;
    HistorySettings.loaded = true;
  }
}
