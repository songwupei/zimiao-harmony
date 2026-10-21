import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { Logger } from './Logger';

const STORE_NAME: string = 'dict';
const KEY_TIER1: string = 'extendedLibrary';
const KEY_TIER2: string = 'extendedLibraryB';

/** 字库范围开关：二号包含一号（打开 B 区必然也打开扩展 A/基本区） */
export class DictTierState {
  tier1: boolean;
  tier2: boolean;

  constructor(tier1: boolean, tier2: boolean) {
    this.tier1 = tier1;
    this.tier2 = tier2;
  }
}

/**
 * 「设置 → 字库范围」的两个开关，存本机 preferences。
 *
 * 默认两个都关：只显示有分笔笔顺的 9,574 字，查字、笔顺动画、练习打分
 * 全都能正常用。打开一号开关后追加基本区无笔顺的字和扩展 A 区（能正常
 * 显示、能整字描红，但进不了练习打分）；再打开二号开关追加扩展 B 区
 * （系统字体多半没有字形，只能查字）。只存本地布尔值，不联网、不上传。
 */
export class DictSettings {
  /** 同步读，供启动时决定加载哪几级字库；读失败按全关处理 */
  static read(context: common.Context): DictTierState {
    try {
      const store: preferences.Preferences = preferences.getPreferencesSync(context, { name: STORE_NAME });
      const tier1: boolean = store.getSync(KEY_TIER1, false) === true;
      const tier2: boolean = store.getSync(KEY_TIER2, false) === true;
      // 数据自洽：二号是二号的字库范围，不可能绕过一号单独成立
      return new DictTierState(tier1 || tier2, tier2);
    } catch (err) {
      Logger.error(`读字库设置失败，按默认（全关）处理：${(err as Error).message}`);
      return new DictTierState(false, false);
    }
  }

  /** 保存（flush 落盘后返回）。tier2 为 true 时会同时把 tier1 存为 true */
  static async save(context: common.Context, tier1: boolean, tier2: boolean): Promise<void> {
    const store: preferences.Preferences = preferences.getPreferencesSync(context, { name: STORE_NAME });
    store.putSync(KEY_TIER1, tier1 || tier2);
    store.putSync(KEY_TIER2, tier2);
    await store.flush();
  }
}
