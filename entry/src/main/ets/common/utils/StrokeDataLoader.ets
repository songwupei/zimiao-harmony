import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { Logger } from './Logger';

/** 单字笔画数据（字形坐标系 1024×1024，y 轴朝上） */
export interface CharStrokeData {
  /** 每笔的 SVG 轮廓路径 */
  strokes: string[];
  /** 每笔的中线点列，用于动画运笔与（后续的）练习打分 */
  medians: number[][][];
}

interface IndexJson {
  count: number;
  chars: string[];
  strokeCounts: number[];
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
    const text: string = await StrokeDataLoader.readRawText(context, 'strokes/index.json');
    const json: IndexJson = JSON.parse(text) as IndexJson;
    this.chars = json.chars;
    this.strokeCounts = json.strokeCounts;
    this.indexLoaded = true;
    Logger.info(`字表加载完成：${this.chars.length} 字`);
  }

  /** 字表（主 CJK 块在前，按码点升序） */
  getCharList(): string[] {
    return this.chars;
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
    const text: string = await StrokeDataLoader.readRawText(context, `strokes/${name}.json`);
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

  private static async readRawText(context: common.Context, path: string): Promise<string> {
    const bytes: Uint8Array = await context.resourceManager.getRawFileContent(path);
    const decoder: util.TextDecoder = util.TextDecoder.create('utf-8', { ignoreBOM: true });
    return decoder.decodeToString(bytes);
  }
}
