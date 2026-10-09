import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { Logger } from './Logger';

const STORE_NAME: string = 'privacy';
const KEY_AGREED: string = 'privacyAgreed';
const KEY_VERSION: string = 'privacyPolicyVersion';
const KEY_AGREED_AT: string = 'privacyAgreedAt';

/**
 * 隐私政策同意状态：存本机 preferences（不上传，"二、数据在哪里 → 同意记录"
 * 一条同步有说明，见 rawfile/licenses/PRIVACY-POLICY.txt）。
 *
 * 判定 = 已同意 && 记录的版本 === 当前政策版本；政策改版时把 POLICY_VERSION
 * 与 rawfile/licenses/PRIVACY-POLICY.txt 头部的版本号一起改，老用户自动重弹。
 */
export class PrivacyConsent {
  /** 与 rawfile/licenses/PRIVACY-POLICY.txt 头部一致；改政策文本必须同步改这里 */
  static readonly POLICY_VERSION: string = '2026-10-09';

  /** 是否已同意（同步读，供首帧分流；读失败按未同意处理，宁可多问一次） */
  static isAgreed(context: common.Context): boolean {
    try {
      const store: preferences.Preferences = preferences.getPreferencesSync(context, { name: STORE_NAME });
      return store.getSync(KEY_AGREED, false) === true
        && store.getSync(KEY_VERSION, '') === PrivacyConsent.POLICY_VERSION;
    } catch (err) {
      Logger.error(`读同意状态失败，按未同意处理：${(err as Error).message}`);
      return false;
    }
  }

  /** 记录同意（时间 + 政策版本，flush 落盘后返回） */
  static async record(context: common.Context): Promise<void> {
    const store: preferences.Preferences = preferences.getPreferencesSync(context, { name: STORE_NAME });
    store.putSync(KEY_AGREED, true);
    store.putSync(KEY_VERSION, PrivacyConsent.POLICY_VERSION);
    store.putSync(KEY_AGREED_AT, new Date().toISOString());
    await store.flush();
  }
}
