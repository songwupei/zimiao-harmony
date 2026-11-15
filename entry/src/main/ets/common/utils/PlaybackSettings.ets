import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { AppConstants } from '../constants/AppConstants';
import { Logger } from './Logger';

const STORE_NAME: string = 'playback';
const KEY_SPEED: string = 'speed';
const DEFAULT_SPEED: number = 1;

/**
 * 笔顺配速：0.5× / 1× / 1.5× / 2×，默认 1×。
 *
 * 只存本机 preferences，不上传。详情页选择后记住，换字/重启都保持；
 * 练习页的「看示范」也读同一个值。
 */
export class PlaybackSettings {
  private static loaded: boolean = false;
  private static speed: number = DEFAULT_SPEED;

  /** 只接受四档；旧值/坏值回默认 1× */
  static normalize(speed: number): number {
    const levels: number[] = AppConstants.ANIM_SPEED_LEVELS;
    for (let i = 0; i < levels.length; i++) {
      if (Math.abs(levels[i] - speed) < 0.001) {
        return levels[i];
      }
    }
    return DEFAULT_SPEED;
  }

  static read(context: common.Context): number {
    if (PlaybackSettings.loaded) {
      return PlaybackSettings.speed;
    }
    try {
      const store: preferences.Preferences = preferences.getPreferencesSync(context, { name: STORE_NAME });
      const value: preferences.ValueType = store.getSync(KEY_SPEED, DEFAULT_SPEED);
      PlaybackSettings.speed = PlaybackSettings.normalize(
        typeof value === 'number' ? value as number : DEFAULT_SPEED);
    } catch (err) {
      Logger.error(`读配速设置失败，按 1× 处理：${(err as Error).message}`);
      PlaybackSettings.speed = DEFAULT_SPEED;
    }
    PlaybackSettings.loaded = true;
    return PlaybackSettings.speed;
  }

  static cached(): number {
    return PlaybackSettings.speed;
  }

  static async save(context: common.Context, speed: number): Promise<void> {
    const normalized: number = PlaybackSettings.normalize(speed);
    const store: preferences.Preferences = preferences.getPreferencesSync(context, { name: STORE_NAME });
    store.putSync(KEY_SPEED, normalized);
    await store.flush();
    PlaybackSettings.speed = normalized;
    PlaybackSettings.loaded = true;
  }
}
