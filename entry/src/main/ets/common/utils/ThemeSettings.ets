import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { Theme } from '../constants/Theme';
import { Logger } from './Logger';

const STORE_NAME: string = 'theme';
const KEY_MODE: string = 'mode';

/** 主题三档：跟随系统 / 浅色 / 深色 */
export class ThemeMode {
  static readonly SYSTEM: string = 'system';
  static readonly LIGHT: string = 'light';
  static readonly DARK: string = 'dark';
}

/**
 * 主题选择与生效。
 *
 * 为什么用 `UIAbilityContext.setColorMode()` 而不是只换 `Theme` 调色板：
 * 它改的是**应用级配置**，ArkUI 的底部 sheet、AlertDialog、TextInput、Toast
 * 这些系统组件才会跟着换色。只换 Theme 的话，页面黑了、弹层还是白的。
 *
 * 取值：system = 跟随系统（COLOR_MODE_NOT_SET）；light / dark = 固定。
 * 只存本机 preferences，不上传。
 */
export class ThemeSettings {
  private static loaded: boolean = false;
  private static mode: string = ThemeMode.SYSTEM;

  static read(context: common.Context): string {
    if (ThemeSettings.loaded) {
      return ThemeSettings.mode;
    }
    try {
      const store: preferences.Preferences = preferences.getPreferencesSync(context, { name: STORE_NAME });
      const value: preferences.ValueType = store.getSync(KEY_MODE, ThemeMode.SYSTEM);
      ThemeSettings.mode = ThemeSettings.normalize(typeof value === 'string' ? value as string : '');
    } catch (err) {
      Logger.error(`读主题设置失败，按跟随系统处理：${(err as Error).message}`);
      ThemeSettings.mode = ThemeMode.SYSTEM;
    }
    ThemeSettings.loaded = true;
    return ThemeSettings.mode;
  }

  /** 启动时已经读过，配置回调里直接用它 */
  static cached(): string {
    return ThemeSettings.mode;
  }

  /**
   * 在 `setColorMode` 之前把缓存改成新值。
   *
   * `setColorMode` 可能**同步**触发 `EntryAbility.onConfigurationUpdate`，
   * 那里用 `cached()` 决定 palette 和系统栏颜色；如果等 save 之后才更新，
   * 回调会读到旧模式，出现「页面变浅了、状态栏还是黑底白图标」。
   */
  static setCached(mode: string): void {
    ThemeSettings.mode = ThemeSettings.normalize(mode);
    ThemeSettings.loaded = true;
  }

  static normalize(mode: string): string {
    if (mode === ThemeMode.LIGHT || mode === ThemeMode.DARK) {
      return mode;
    }
    return ThemeMode.SYSTEM;
  }

  /** 用户选择 + 系统当前深浅 → 实际该用哪套 */
  static darkForMode(mode: string, systemDark: boolean): boolean {
    if (mode === ThemeMode.DARK) {
      return true;
    }
    if (mode === ThemeMode.LIGHT) {
      return false;
    }
    return systemDark;
  }

  /** 系统当前是不是深色（只在“跟随系统”时有意义） */
  static systemDark(context: common.Context): boolean {
    const ability: common.UIAbilityContext = context as common.UIAbilityContext;
    return ability.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
  }

  /** 只换调色板并通知所有页面重建 / 画布重绘 */
  static applyPalette(dark: boolean): void {
    Theme.setDark(dark);
    AppStorage.setOrCreate<number>('colorModeTick', Date.now());
  }

  /**
   * 把应用配置切到指定模式。system 用 COLOR_MODE_NOT_SET 交还给系统。
   * 可能抛 16000011（上下文不存在），调用方负责兜底。
   */
  static applyColorMode(context: common.Context, mode: string): void {
    const ability: common.UIAbilityContext = context as common.UIAbilityContext;
    const normalized: string = ThemeSettings.normalize(mode);
    if (normalized === ThemeMode.DARK) {
      ability.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    } else if (normalized === ThemeMode.LIGHT) {
      ability.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT);
    } else {
      ability.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    }
  }

  /** 保存并刷新缓存；失败抛出去，调用方回退 UI */
  static async save(context: common.Context, mode: string): Promise<void> {
    const normalized: string = ThemeSettings.normalize(mode);
    const store: preferences.Preferences = preferences.getPreferencesSync(context, { name: STORE_NAME });
    store.putSync(KEY_MODE, normalized);
    await store.flush();
    ThemeSettings.mode = normalized;
    ThemeSettings.loaded = true;
  }
}
