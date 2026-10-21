import { common } from '@kit.AbilityKit';
import { Logger } from './Logger';
import { RawFile } from './RawFile';

/** 单字笔画数据（字形坐标系 1024×1024，y 轴朝上） */
export interface CharStrokeData {
  /** 每笔的 SVG 轮廓路径 */
  strokes: string[];
  /** 每笔的中线点列，用于动画运笔与（后续的）练习打分 */
  medians: number[][][];
}

/** 单字元数据（搜索/筛选用） */
export interface CharMeta {
  /** 带声调拼音，多音字空格分隔（可能为空） */
  pinyin: string;
  /** 去声调小写拼音，供搜索匹配（多音空格分隔） */
  pinyinSearch: string;
  /** 字形部首（氵 艹 扌 这类） */
  radical: string;
}

/**
 * 字典字表：CJK 基本区 20,902 字 + 原字库保留的 43 个扩展/部件字。
 * `hasStrokes` 标记该字有没有分笔笔顺几何（没有就只能是查字 + 整字描红）。
 */
interface DictJson {
  count: number;
  chars: string[];
  pinyin: string[];
  pinyinSearch: string[];
  radicals: string[];
  strokeCounts: number[];
  hasStrokes: number[];
}

interface ShardJson {
  base: number;
  chars: string[];
  data: CharStrokeData[];
}

/** 分片按 64 个码点一桶，桶名 b<起始码点十六进制> */
const BUCKET_BITS: number = 6;
/** 内存里最多留几个分片，超出丢最久未用的 */
const MAX_CACHED_SHARDS: number = 8;

/**
 * rawfile 笔画数据加载器（单例）。
 * 字表（dict.json）一次加载；单字数据按码点分片惰性加载，LRU 缓存。
 */
export class StrokeDataLoader {
  private static instance: StrokeDataLoader | null = null;

  static get(): StrokeDataLoader {
    if (StrokeDataLoader.instance === null) {
      StrokeDataLoader.instance = new StrokeDataLoader();
    }
    return StrokeDataLoader.instance;
  }

  private chars: string[] = [];
  private strokeCounts: number[] = [];
  private strokeCountMap: Map<string, number> = new Map();
  private metas: Map<string, CharMeta> = new Map();
  /** 有分笔几何数据的字；不在其中的字不能 loadChar，否则会去读不存在的分片 */
  private strokeChars: Set<string> = new Set();
  private shards: Map<string, Map<string, CharStrokeData>> = new Map();
  /** 分片访问序，配合 LRU 淘汰 */
  private shardOrder: string[] = [];
  private indexLoaded: boolean = false;
  private indexLoading: Promise<void> | null = null;

  /** 加载字表；重复调用安全（并发调用共享同一个 Promise） */
  async ensureIndex(context: common.Context): Promise<void> {
    if (this.indexLoaded) {
      return;
    }
    if (this.indexLoading === null) {
      this.indexLoading = this.readIndex(context);
    }
    await this.indexLoading;
  }

  private async readIndex(context: common.Context): Promise<void> {
    const text: string = await RawFile.readText(context, 'strokes/dict.json');
    const json: DictJson = JSON.parse(text) as DictJson;
    this.chars = json.chars;
    this.strokeCounts = json.strokeCounts;
    if (json.count !== this.chars.length || json.pinyin.length !== json.count ||
        json.pinyinSearch.length !== json.count || json.radicals.length !== json.count ||
        json.strokeCounts.length !== json.count || json.hasStrokes.length !== json.count) {
      Logger.warn(`dict.json 数组长度不一致：count=${json.count} chars=${json.chars.length} ` +
        `pinyin=${json.pinyin.length} pinyinSearch=${json.pinyinSearch.length} ` +
        `radicals=${json.radicals.length} strokeCounts=${json.strokeCounts.length} ` +
        `hasStrokes=${json.hasStrokes.length}`);
    }
    for (let i = 0; i < json.chars.length; i++) {
      const ch: string = json.chars[i];
      this.metas.set(ch, {
        pinyin: json.pinyin[i],
        pinyinSearch: json.pinyinSearch[i],
        radical: json.radicals[i]
      });
      this.strokeCountMap.set(ch, json.strokeCounts[i]);
      if (json.hasStrokes[i] === 1) {
        this.strokeChars.add(ch);
      }
    }

    this.indexLoaded = true;
    Logger.info(`字表加载完成：${this.chars.length} 字（分笔 ${this.strokeChars.size}），` +
      `元数据 ${this.metas.size} 条`);
  }

  /** 字表（主 CJK 块在前，按码点升序） */
  getCharList(): string[] {
    return this.chars;
  }

  /** 与字表平行的笔画数数组（只读） */
  getStrokeCounts(): number[] {
    return this.strokeCounts;
  }

  /** 单字元数据（拼音/部首），没有则 undefined */
  getMeta(char: string): CharMeta | undefined {
    return this.metas.get(char);
  }

  getStrokeCount(char: string): number {
    return this.strokeCountMap.get(char) ?? 0;
  }

  /** 这个字有没有分笔笔顺几何数据（没有就只能整字描红） */
  hasStrokeData(char: string): boolean {
    return this.strokeChars.has(char);
  }

  /** 按字取数据；未命中则加载所在分片 */
  async loadChar(context: common.Context, char: string): Promise<CharStrokeData | undefined> {
    await this.ensureIndex(context);
    if (char.length === 0 || !this.strokeChars.has(char)) {
      return undefined;
    }
    const cp: number = char.codePointAt(0) as number;
    const base: number = (cp >> BUCKET_BITS) << BUCKET_BITS;
    const name: string = `b${base.toString(16)}`;
    let shard: Map<string, CharStrokeData> | undefined = this.shards.get(name);
    if (shard === undefined) {
      shard = await this.loadShard(context, name);
    } else {
      // 命中：刷新 LRU 顺序
      this.shards.delete(name);
      this.shards.set(name, shard);
      this.touchOrder(name);
    }
    return shard.get(char);
  }

  private async loadShard(context: common.Context, name: string): Promise<Map<string, CharStrokeData>> {
    const text: string = await RawFile.readText(context, `strokes/${name}.json`);
    const json: ShardJson = JSON.parse(text) as ShardJson;
    const map: Map<string, CharStrokeData> = new Map();
    for (let i = 0; i < json.chars.length; i++) {
      map.set(json.chars[i], json.data[i]);
    }
    this.shards.set(name, map);
    this.touchOrder(name);
    while (this.shardOrder.length > MAX_CACHED_SHARDS) {
      const oldest: string = this.shardOrder[0];
      this.shardOrder.splice(0, 1);
      this.shards.delete(oldest);
    }
    return map;
  }

  private touchOrder(name: string): void {
    const i: number = this.shardOrder.indexOf(name);
    if (i >= 0) {
      this.shardOrder.splice(i, 1);
    }
    this.shardOrder.push(name);
  }
}
