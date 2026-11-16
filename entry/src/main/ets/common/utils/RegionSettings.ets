import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { i18n } from '@kit.LocalizationKit';
import { Logger } from './Logger';

const STORE_NAME: string = 'region';
const KEY_MODE: string = 'mode';

/** 地区模式：auto / cn / tw（香港/澳门预留，1.4.0 不上选项） */
export class RegionMode {
  static readonly AUTO: string = 'auto';
  static readonly CN: string = 'cn';
  static readonly TW: string = 'tw';
}

/**
 * 字形标准：只决定「繁 / 正体」的标注与主字形，不改变界面语言。
 *
 * auto 按系统 locale：zh-Hant-TW/HK/MO → 台湾；zh-Hans 及其他 → 大陆。
 * 手动选择后存 preferences，不再跟随系统。
 */
export class RegionSettings {
  private static loaded: boolean = false;
  private static mode: string = RegionMode.AUTO;

  static normalize(mode: string): string {
    if (mode === RegionMode.CN || mode === RegionMode.TW) {
      return mode;
    }
    return RegionMode.AUTO;
  }

  static read(context: common.Context): string {
    if (RegionSettings.loaded) {
      return RegionSettings.mode;
    }
    try {
      const store: preferences.Preferences = preferences.getPreferencesSync(context, { name: STORE_NAME });
      const value: preferences.ValueType = store.getSync(KEY_MODE, RegionMode.AUTO);
      RegionSettings.mode = RegionSettings.normalize(
        typeof value === 'string' ? value as string : RegionMode.AUTO);
    } catch (err) {
      Logger.error(`读字形标准失败，按跟随系统处理：${(err as Error).message}`);
      RegionSettings.mode = RegionMode.AUTO;
    }
    RegionSettings.loaded = true;
    return RegionSettings.mode;
  }

  static cachedMode(): string {
    return RegionSettings.mode;
  }

  static cachedRegion(): string {
    return RegionSettings.regionForMode(RegionSettings.mode);
  }

  /** 把 mode 解析成 cn/tw；auto 读系统 locale */
  static regionForMode(mode: string): string {
    if (mode === RegionMode.CN) {
      return RegionMode.CN;
    }
    if (mode === RegionMode.TW) {
      return RegionMode.TW;
    }
    return RegionSettings.regionForLocale(RegionSettings.systemLocale());
  }

  static regionForLocale(locale: string): string {
    const lower: string = locale.toLowerCase();
    if (lower.indexOf('hant') >= 0 || lower.indexOf('tw') >= 0 ||
      lower.indexOf('hk') >= 0 || lower.indexOf('mo') >= 0) {
      return RegionMode.TW;
    }
    return RegionMode.CN;
  }

  static systemLocale(): string {
    try {
      return i18n.System.getSystemLocale();
    } catch (err) {
      Logger.warn(`读系统 locale 失败，按大陆处理：${(err as Error).message}`);
      return '';
    }
  }

  static regionLabel(region: string): string {
    return region === RegionMode.TW ? '台湾' : '大陆';
  }

  static async save(context: common.Context, mode: string): Promise<void> {
    const normalized: string = RegionSettings.normalize(mode);
    const store: preferences.Preferences = preferences.getPreferencesSync(context, { name: STORE_NAME });
    store.putSync(KEY_MODE, normalized);
    await store.flush();
    RegionSettings.mode = normalized;
    RegionSettings.loaded = true;
    RegionSettings.bump();
  }

  /** 通知列表/详情/设置页刷新字形标注 */
  static bump(): void {
    const tick: number = AppStorage.get<number>('variantRegionTick') ?? 0;
    AppStorage.setOrCreate('variantRegionTick', tick + 1);
  }
}
