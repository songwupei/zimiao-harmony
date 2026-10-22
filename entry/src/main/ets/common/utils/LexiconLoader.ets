import { common } from '@kit.AbilityKit';
import { Logger } from './Logger';
import { RawFile } from './RawFile';

/** 单字简释与组词（只覆盖《通用规范汉字表》一级字） */
export interface LexEntry {
  char: string;
  /** 常用读音，与 meta.json 的第一个读音一致 */
  pinyin: string;
  /** 一句话简释，10–30 字 */
  gloss: string;
  /** 3–4 个组词 */
  words: string[];
}

/**
 * rawfile/lexicon/level1.json 的结构。
 * 数组与 chars 按下标对齐，和 strokes/dict.json 同一套读法。
 */
interface LexiconJson {
  version: number;
  count: number;
  /** true = 还有未审条目（预览包）；正式包应为 false */
  draft?: boolean;
  chars: string[];
  pinyin: string[];
  glosses: string[];
  words: string[][];
}

/**
 * 一级字简释与组词加载器（单例）。
 *
 * 数据很小（3,500 条，约 400KB），一次全读进内存。
 * 读不到就静默降级：详情页少显示「字义」页，不影响笔画功能。
 */
export class LexiconLoader {
  private static instance: LexiconLoader | null = null;

  static get(): LexiconLoader {
    if (LexiconLoader.instance === null) {
      LexiconLoader.instance = new LexiconLoader();
    }
    return LexiconLoader.instance;
  }

  private entries: Map<string, LexEntry> = new Map();
  private loaded: boolean = false;
  private loading: Promise<void> | null = null;

  /** 加载字义数据；重复调用安全（并发调用共享同一个 Promise），失败不抛 */
  async ensureLoaded(context: common.Context): Promise<void> {
    if (this.loaded) {
      return;
    }
    if (this.loading === null) {
      this.loading = this.read(context);
    }
    await this.loading;
  }

  get(char: string): LexEntry | undefined {
    return this.entries.get(char);
  }

  private async read(context: common.Context): Promise<void> {
    try {
      const text: string = await RawFile.readText(context, 'lexicon/level1.json');
      const json: LexiconJson = JSON.parse(text) as LexiconJson;
      if (json.count !== json.chars.length || json.pinyin.length !== json.count ||
          json.glosses.length !== json.count || json.words.length !== json.count) {
        Logger.warn(`lexicon/level1.json 数组长度不一致：count=${json.count} ` +
          `chars=${json.chars.length} pinyin=${json.pinyin.length} ` +
          `glosses=${json.glosses.length} words=${json.words.length}`);
      }
      const n: number = Math.min(json.count, json.chars.length, json.pinyin.length,
        json.glosses.length, json.words.length);
      for (let i = 0; i < n; i++) {
        const char: string = json.chars[i];
        this.entries.set(char, {
          char: char,
          pinyin: json.pinyin[i],
          gloss: json.glosses[i],
          words: json.words[i]
        });
      }
      this.loaded = true;
      if (json.draft === true) {
        Logger.warn(`lexicon/level1.json 是预览数据（draft=true），不能用于发布包`);
      }
    } catch (err) {
      // rawfile 缺失或 JSON 损坏：当作没有字义数据，详情页照常显示笔顺
      Logger.warn(`字义数据加载失败，本次运行不显示字义：${(err as Error).message}`);
      this.loaded = true;
    }
  }
}
