import { common } from '@kit.AbilityKit';
import { Logger } from './Logger';
import { RawFile } from './RawFile';

/** 一个字关联的一两句名句（含出处） */
export interface PoemLine {
  /** 名句正文，可能是一联（两句） */
  text: string;
  /** 篇名，不含书名号 */
  title: string;
  /** 作者，已去掉朝代前缀 */
  author: string;
  /** 朝代，如「唐」「宋」 */
  dynasty: string;
  /** 诗在诵读本里的稳定 ID，用于去重 */
  poemId: string;
}

/**
 * rawfile/lexicon/poem-lines.json 的结构。
 * chars 与 lines 按下标对齐；只有在一级字诵读书里出现过的字才有条目。
 */
interface PoemLineJson {
  version: number;
  count: number;
  chars: string[];
  lines: PoemLine[][];
}

/**
 * 一级字名句加载器（单例）。
 *
 * 数据只覆盖一年级诵读本里出现过的字（约 1,280 字），一次全读进内存。
 * 读不到就静默降级：详情页少显示「名句」卡，不影响字义与笔画。
 */
export class PoemLineLoader {
  private static instance: PoemLineLoader | null = null;

  static get(): PoemLineLoader {
    if (PoemLineLoader.instance === null) {
      PoemLineLoader.instance = new PoemLineLoader();
    }
    return PoemLineLoader.instance;
  }

  private entries: Map<string, PoemLine[]> = new Map();
  private loaded: boolean = false;
  private loading: Promise<void> | null = null;

  /** 加载诗句数据；重复调用安全（并发调用共享同一个 Promise），失败不抛 */
  async ensureLoaded(context: common.Context): Promise<void> {
    if (this.loaded) {
      return;
    }
    if (this.loading === null) {
      this.loading = this.read(context);
    }
    await this.loading;
  }

  get(char: string): PoemLine[] {
    return this.entries.get(char) || [];
  }

  private async read(context: common.Context): Promise<void> {
    try {
      const text: string = await RawFile.readText(context, 'lexicon/poem-lines.json');
      const json: PoemLineJson = JSON.parse(text) as PoemLineJson;
      if (json.count !== json.chars.length || json.lines.length !== json.count) {
        Logger.warn(`lexicon/poem-lines.json 数组长度不一致：count=${json.count} ` +
          `chars=${json.chars.length} lines=${json.lines.length}`);
      }
      const n: number = Math.min(json.count, json.chars.length, json.lines.length);
      for (let i = 0; i < n; i++) {
        this.entries.set(json.chars[i], json.lines[i]);
      }
      this.loaded = true;
    } catch (err) {
      // rawfile 缺失或 JSON 损坏：当作没有名句数据，详情页照常显示字义和笔顺
      Logger.warn(`名句数据加载失败，本次运行不显示名句：${(err as Error).message}`);
      this.loaded = true;
    }
  }
}
