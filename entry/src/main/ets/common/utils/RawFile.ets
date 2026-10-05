import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';

/** rawfile 读取工具 */
export class RawFile {
  /** 读取 rawfile 文本（UTF-8） */
  static async readText(context: common.Context, path: string): Promise<string> {
    const bytes: Uint8Array = await context.resourceManager.getRawFileContent(path);
    const decoder: util.TextDecoder = util.TextDecoder.create('utf-8', { ignoreBOM: true });
    return decoder.decodeToString(bytes);
  }
}
