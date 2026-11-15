import { bundleManager, common } from '@kit.AbilityKit';
import { fileIo as fs, picker } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { Logger } from './Logger';

/** 备份文件读入上限：查字记录 25KB 量级，4MB 已经非常宽裕 */
const MAX_BACKUP_BYTES: number = 4 * 1024 * 1024;

export class SaveOutcome {
  /** 用户真的把文件存下去了；选择器里点取消时为 false */
  saved: boolean;
  uri: string;

  constructor(saved: boolean, uri: string) {
    this.saved = saved;
    this.uri = uri;
  }
}

/**
 * 导出/导入的文件层：系统「另存为」、文件选择器、URI 读写。
 *
 * **不需要任何权限**：`DocumentViewPicker` 是系统 UI，用户选中的文件由系统
 * 临时授权给本应用。字苗「零权限」的说法继续成立。
 *
 * 选择器给的是 URI（`file://docs/...`），不是沙箱路径；`fs` 的路径接口喂 URI
 * 会报 13900002（"没有那个文件"），所以读写一律 `openSync(uri)` 拿 fd 再操作。
 * 这一段与奁/咿呀毅芽的 FileAccess 同源。
 */
export class HistoryExport {
  /** 让用户选位置并写入一段文本。取消返回 saved=false，失败抛异常 */
  static async saveText(context: common.Context, text: string, fileName: string,
    suffixes: string[]): Promise<SaveOutcome> {
    const opts: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
    opts.newFileNames = [fileName];
    opts.fileSuffixChoices = suffixes;

    let uris: string[] = [];
    try {
      uris = await new picker.DocumentViewPicker(context).save(opts);
    } catch (err) {
      Logger.error(`打开保存位置失败：${describe(err)}`);
      throw new Error(`打不开保存位置：${explainFsError(err as Object)}`);
    }
    if (uris === undefined || uris === null || uris.length === 0) {
      return new SaveOutcome(false, '');
    }

    const uri: string = uris[0];
    try {
      const file = fs.openSync(uri,
        fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      try {
        // 编码成字节再写：CSV 的 UTF-8 BOM 和中文都按我们给的字节落盘
        const bytes: Uint8Array = new util.TextEncoder().encodeInto(text);
        fs.writeSync(file.fd, bytes.buffer as ArrayBuffer);
      } finally {
        fs.closeSync(file);
      }
    } catch (err) {
      Logger.error(`写导出文件失败：${describe(err)}`);
      throw new Error(`写入失败：${explainFsError(err as Object)}`);
    }
    Logger.info(`已导出 ${fileName}`);
    return new SaveOutcome(true, uri);
  }

  /** 选一个 .json 备份；取消返回空串 */
  static async pickBackup(context: common.Context): Promise<string> {
    const opts: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
    opts.maxSelectNumber = 1;
    opts.fileSuffixFilters = ['.json'];

    let uris: string[] = [];
    try {
      uris = await new picker.DocumentViewPicker(context).select(opts);
    } catch (err) {
      Logger.error(`打开文件选择器失败：${describe(err)}`);
      throw new Error(`打不开文件选择器：${explainFsError(err as Object)}`);
    }
    if (uris === undefined || uris === null || uris.length === 0) {
      return '';
    }
    return uris[0];
  }

  /** 读选择器返回的 URI（UTF-8）。超过上限直接拒绝，不为了读一个坏文件把内存撑爆 */
  static readUriText(uri: string): string {
    const file = fs.openSync(uri, fs.OpenMode.READ_ONLY);
    try {
      const size: number = fs.statSync(file.fd).size;
      if (size <= 0) {
        return '';
      }
      if (size > MAX_BACKUP_BYTES) {
        throw new Error('文件太大，不像是查字记录备份');
      }
      const buf: ArrayBuffer = new ArrayBuffer(size);
      fs.readSync(file.fd, buf);
      return new util.TextDecoder().decodeToString(new Uint8Array(buf));
    } finally {
      fs.closeSync(file);
    }
  }

  /** 包版本号进备份信封；读不到给空串（只是排查用的，不该让导出失败） */
  static appVersion(): string {
    try {
      const info = bundleManager.getBundleInfoForSelfSync(
        bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      return info.versionName;
    } catch (err) {
      Logger.warn(`读版本号失败：${(err as Error).message}`);
      return '';
    }
  }

  /** 设备名进信封的 device；R3 里是可选字段，拿不到给空串 */
  static deviceName(): string {
    try {
      return deviceInfo.productModel;
    } catch (err) {
      return '';
    }
  }

  /** ISO 8601 UTC 毫秒带 Z，与 STD-001 R5 一致 */
  static exportedAtIso(): string {
    return new Date().toISOString();
  }
}

function describe(err: Object): string {
  if (err instanceof Error) {
    return err.message;
  }
  return JSON.stringify(err);
}

/** 把系统错误码翻译成人话；界面上不该出现裸错误码 */
function explainFsError(err: Object): string {
  const code: number = (err as BusinessError).code;
  if (code === 13900002) {
    return '读不到这个文件，它可能已被移动或删除';
  }
  if (code === 13900012) {
    return '没有权限读写这个文件';
  }
  if (code === 13900011) {
    return '文件太大，内存不够读进来';
  }
  if (code === 13900020) {
    return '文件内容不是有效的格式';
  }
  if (err instanceof Error) {
    return err.message;
  }
  return JSON.stringify(err);
}
