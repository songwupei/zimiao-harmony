import { common } from '@kit.AbilityKit';
import { Logger } from './Logger';
import { RawFile } from './RawFile';

/** 单字简释与组词（全量数据以 all.json 为准；新字 words 为空） */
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
 * rawfile/lexicon/all.json（或 level1.json）的结构。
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
 * 简释与组词加载器（单例）。
 *
 * 优先读 all.json（全量字义；可能仍在补全），读不到回退 level1.json。
 * 数据一次全读进内存；读不到就静默降级，不影响笔顺功能。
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
    const candidates: string[] = ['lexicon/all.json', 'lexicon/level1.json'];
    for (const file of candidates) {
      try {
        const text: string = await RawFile.readText(context, file);
        this.readJson(text, file);
        this.loaded = true;
        return;
      } catch (err) {
        if (file === candidates[candidates.length - 1]) {
          // rawfile 缺失或 JSON 损坏：当作没有字义数据，详情页照常显示笔顺
          Logger.warn(`字义数据加载失败，本次运行不显示字义：${(err as Error).message}`);
          this.loaded = true;
        }
      }
    }
  }

  private readJson(text: string, file: string): void {
    const json: LexiconJson = JSON.parse(text) as LexiconJson;
    if (json.count !== json.chars.length || json.pinyin.length !== json.count ||
        json.glosses.length !== json.count || json.words.length !== json.count) {
      Logger.warn(`${file} 数组长度不一致：count=${json.count} ` +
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
    if (json.draft === true) {
      Logger.warn(`${file} 是预览数据（draft=true），不能用于发布包`);
    }
  }
}
