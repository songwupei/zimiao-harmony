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

interface IndexJson {
  count: number;
  chars: string[];
  strokeCounts: number[];
}

interface MetaJson {
  count: number;
  chars: string[];
  pinyin: string[];
  pinyinSearch: string[];
  radicals: string[];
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
 * 字表（index.json）一次加载；单字数据按码点分片惰性加载，LRU 缓存。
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
  private metas: Map<string, CharMeta> = new Map();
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
    const text: string = await RawFile.readText(context, 'strokes/index.json');
    const json: IndexJson = JSON.parse(text) as IndexJson;
    this.chars = json.chars;
    this.strokeCounts = json.strokeCounts;

    // 元数据（拼音/部首）与字表按下标对齐
    const metaText: string = await RawFile.readText(context, 'strokes/meta.json');
    const meta: MetaJson = JSON.parse(metaText) as MetaJson;
    if (meta.count !== this.chars.length) {
      Logger.warn(`meta.json 与字表数量不一致：${meta.count} vs ${this.chars.length}`);
    }
    for (let i = 0; i < this.chars.length && i < meta.chars.length; i++) {
      if (meta.chars[i] !== this.chars[i]) {
        Logger.warn(`meta.json 第 ${i} 项与字表不对齐：${meta.chars[i]} vs ${this.chars[i]}`);
        break;
      }
    }
    for (let i = 0; i < meta.chars.length; i++) {
      this.metas.set(meta.chars[i], {
        pinyin: meta.pinyin[i],
        pinyinSearch: meta.pinyinSearch[i],
        radical: meta.radicals[i]
      });
    }

    this.indexLoaded = true;
    Logger.info(`字表加载完成：${this.chars.length} 字，元数据 ${this.metas.size} 条`);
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
    const i: number = this.chars.indexOf(char);
    return i < 0 ? 0 : this.strokeCounts[i];
  }

  /** 按字取数据；未命中则加载所在分片 */
  async loadChar(context: common.Context, char: string): Promise<CharStrokeData | undefined> {
    await this.ensureIndex(context);
    if (char.length === 0) {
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
