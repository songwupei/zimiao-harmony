import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { Logger } from './Logger';
import { HistorySettings } from './HistorySettings';
import {
  BackupKeep,
  HistoryConst,
  HistoryFile,
  LookupRecord,
  MergeResult,
  buildHistoryFile,
  mergeImported,
  mergeKeep,
  parseHistoryFile,
  recordView,
  removeRecord
} from './LookupHistory';

const FILE_NAME: string = 'lookup-history.json';

/**
 * 查字记录的本机存储。
 *
 * 为什么不用 preferences：SDK 里 `MAX_VALUE_LENGTH = 8192` 字符，500 条记录
 * 会顶满。为什么不用 SQLite：这个量级（约 25KB）用关系库是杀鸡用牛刀，
 * JSON 文件还能直接看、坏了好排查。
 *
 * 写盘约定：
 *   - 先写 `.tmp` 再 rename，避免半截文件；
 *   - 串行化 + 合并突发：连着点十个字只落一两次盘；
 *   - 读坏了就改名留档、从空开始，不让应用起不来。
 *
 * 时间一律 epoch 毫秒（与备份 payload 的 R5 口径一致）。
 */
export class HistoryStore {
  private static instance: HistoryStore | undefined = undefined;

  static get(): HistoryStore {
    if (HistoryStore.instance === undefined) {
      HistoryStore.instance = new HistoryStore();
    }
    return HistoryStore.instance;
  }

  private ctx: common.Context | undefined = undefined;
  private path: string = '';
  private records: LookupRecord[] = [];
  private keep: BackupKeep = new BackupKeep();
  private loaded: boolean = false;
  private loading: Promise<void> | undefined = undefined;
  private writeChain: Promise<void> = Promise.resolve();
  private dirty: boolean = false;
  private pending: boolean = false;
  /** 上一次写盘的错误：clear/import/remove 要能把它报给用户 */
  private lastError: string = '';

  /** 首次使用时读盘；并发调用共用同一个 Promise */
  async ensureLoaded(context: common.Context): Promise<void> {
    if (this.loaded) {
      return;
    }
    if (this.loading !== undefined) {
      await this.loading;
      return;
    }
    this.ctx = context;
    this.path = `${context.filesDir}/${FILE_NAME}`;
    this.loading = this.load();
    try {
      await this.loading;
    } finally {
      this.loading = undefined;
    }
  }

  private async load(): Promise<void> {
    let exists: boolean = false;
    try {
      exists = fs.accessSync(this.path);
    } catch (err) {
      exists = false;
    }
    if (!exists) {
      this.loaded = true;
      return;
    }
    try {
      const text: string = fs.readTextSync(this.path);
      const file: HistoryFile = parseHistoryFile(text);
      if (!file.valid) {
        Logger.warn(`查字记录文件读不懂，留档后从空开始：${this.path}`);
        this.keepBadFile();
        this.loaded = true;
        return;
      }
      this.records = file.records;
      this.keep = file.keep;
      this.loaded = true;
    } catch (err) {
      Logger.error(`读取查字记录失败：${(err as Error).message}`);
      this.keepBadFile();
      this.loaded = true;
    }
  }

  /** 坏文件改名留档，别让下一次写盘把它悄悄覆盖掉 */
  private keepBadFile(): void {
    try {
      fs.renameSync(this.path, `${this.path}.bad-${Date.now()}`);
    } catch (err) {
      Logger.warn(`查字记录坏文件留档失败：${(err as Error).message}`);
    }
  }

  /** 详情页成功打开一个字后调用；失败只记日志，不影响查字本身 */
  async record(context: common.Context, char: string): Promise<void> {
    if (char.length === 0) {
      return;
    }
    // 开关在设置页；关掉只停止新增，已有记录照旧
    if (!HistorySettings.read(context)) {
      return;
    }
    await this.ensureLoaded(context);
    this.records = recordView(this.records, char, Date.now(), HistoryConst.CAP);
    this.scheduleSave();
  }

  /** 记录页读取（按最近时间倒序） */
  getRecords(): LookupRecord[] {
    return this.records.slice();
  }

  /** 导出备份时带上 R10 的未知字段 */
  getKeep(): BackupKeep {
    return this.keep;
  }

  getCount(): number {
    return this.records.length;
  }

  /** 删除单条。写盘失败就把内存回滚，别让界面显示"删了"而文件里还在 */
  async remove(context: common.Context, char: string): Promise<void> {
    await this.ensureLoaded(context);
    const prevRecords: LookupRecord[] = this.records;
    const prevKeep: BackupKeep = this.keep;

    const nextKeep: BackupKeep = new BackupKeep();
    nextKeep.payload = prevKeep.payload;
    prevKeep.records.forEach((value: Record<string, Object>, key: string) => {
      if (key !== char) {
        nextKeep.records.set(key, value);
      }
    });

    this.records = removeRecord(prevRecords, char, HistoryConst.CAP);
    this.keep = nextKeep;
    this.scheduleSave();
    try {
      await this.waitWrites();
    } catch (err) {
      this.records = prevRecords;
      this.keep = prevKeep;
      this.scheduleSave();
      throw new Error((err as Error).message);
    }
  }

  /** 清空：记录和 R10 的残留一起清，不留看不见的尾巴 */
  async clear(context: common.Context): Promise<void> {
    await this.ensureLoaded(context);
    const prevRecords: LookupRecord[] = this.records;
    const prevKeep: BackupKeep = this.keep;
    this.records = [];
    this.keep = new BackupKeep();
    this.scheduleSave();
    try {
      await this.waitWrites();
    } catch (err) {
      this.records = prevRecords;
      this.keep = prevKeep;
      this.scheduleSave();
      throw new Error((err as Error).message);
    }
  }

  /** 导入备份：合并记录与未知字段，落盘后才返回；失败回滚 */
  async importRecords(context: common.Context, imported: LookupRecord[],
    incomingKeep: BackupKeep): Promise<MergeResult> {
    await this.ensureLoaded(context);
    const prevRecords: LookupRecord[] = this.records;
    const prevKeep: BackupKeep = this.keep;
    const result: MergeResult = mergeImported(prevRecords, imported, HistoryConst.CAP);
    this.records = result.records;
    this.keep = mergeKeep(prevKeep, incomingKeep);
    this.scheduleSave();
    try {
      await this.waitWrites();
    } catch (err) {
      this.records = prevRecords;
      this.keep = prevKeep;
      this.scheduleSave();
      throw new Error((err as Error).message);
    }
    return result;
  }

  /**
   * 标记有改动并排队写盘。
   * `pending` 把连点造成的多次写压成一次：写的时候又来新记录，再排下一轮。
   */
  private scheduleSave(): void {
    this.dirty = true;
    if (this.pending) {
      return;
    }
    this.pending = true;
    this.writeChain = this.writeChain.then(() => {
      this.pending = false;
      this.flush();
    }).catch((err: Error) => {
      Logger.error(`保存查字记录失败：${err.message}`);
      this.lastError = err.message;
      this.dirty = true;
    });
  }

  /** 同步写：临时文件 + rename，保证读到的要么是旧版、要么是新版 */
  private flush(): void {
    if (!this.dirty || this.path.length === 0) {
      return;
    }
    this.dirty = false;
    const text: string = buildHistoryFile(this.records, this.keep);
    const tmp: string = `${this.path}.tmp`;
    const file = fs.openSync(tmp,
      fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
    try {
      fs.writeSync(file.fd, text);
    } finally {
      fs.closeSync(file);
    }
    try {
      fs.renameSync(tmp, this.path);
    } catch (err) {
      // 个别实现目标已存在时 rename 会失败；退一步先删再挪
      try {
        fs.unlinkSync(this.path);
      } catch (ignored) {
        // 目标本来就不存在，正常
      }
      fs.renameSync(tmp, this.path);
    }
    this.lastError = '';
  }

  private async waitWrites(): Promise<void> {
    try {
      await this.writeChain;
    } catch (err) {
      Logger.error(`等待查字记录落盘失败：${(err as Error).message}`);
    }
    if (this.lastError.length > 0) {
      const message: string = this.lastError;
      this.lastError = '';
      throw new Error(message);
    }
  }
}
