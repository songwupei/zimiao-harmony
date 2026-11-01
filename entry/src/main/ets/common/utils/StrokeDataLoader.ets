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
  /** 字形部首：字里实际出现的写法（⺈ 氵 扌 这类） */
  radical: string;
  /** 规范主部首（刀 水 手 这类）；老数据没有时等于 radical */
  radicalMain: string;
  /** true = GF 0012 规范归部；false = 扩展区/Kangxi 康熙部首 */
  radicalStandard: boolean;
}

/**
 * 字典字表（基本区 20,945 字）。扩展包与它同构：
 * `dict-ext-a.json`（扩展 A 区）、`dict-ext-b.json`（扩展 B 区）。
 * `hasStrokes` 标记该字有没有分笔笔顺几何（没有就只能是查字 + 整字描红）。
 */
interface DictJson {
  count: number;
  chars: string[];
  pinyin: string[];
  pinyinSearch: string[];
  radicals: string[];
  /** 规范主部首，与 chars 对齐；老数据没有 */
  radicalMains?: string[];
  /** 与 chars 对齐的来源串：0 = GF 0012，1 = 康熙/Unihan；老数据没有 */
  radicalSources?: string;
  strokeCounts: number[];
  hasStrokes: number[];
  /** 与 chars 对齐的规范级别串：每位 0–3，0 = 未收入《通用规范汉字表》 */
  tghz?: string;
}

/** 各级字库的静态字数（dict-manifest.json，设置页不加载扩展包也能显示） */
interface DictManifest {
  base: number;
  strokes: number;
  extA: number;
  extB: number;
  tier1: number;
  tier2: number;
}

/** 字库范围的累计字数 */
export interface DictCounts {
  /** 基本区字表全部（含无笔顺字） */
  base: number;
  /** 其中带分笔笔顺的字 = 默认（两个开关都关）可见字数 */
  strokes: number;
  /** 扩展 A 区新增字数 */
  extA: number;
  /** 扩展 B 区新增字数 */
  extB: number;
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
/** 扩展包来源标记：0 = 基本区，1 = 扩展 A，2 = 扩展 B */
const ORIGIN_EXT_A: number = 1;
const ORIGIN_EXT_B: number = 2;
/** 字库范围变化广播（AppStorage 键），列表页据此重建 */
const KEY_TIER_TICK: string = 'dictTierTick';

/**
 * rawfile 字库加载器（单例）。
 *
 * 字表（dict.json）一次加载；扩展包按设置按需加载（只在上次保存过对应
 * 开关时才读，默认不碰）。单字数据按码点分片惰性加载，LRU 缓存。
 *
 * 可见字表分三级，与「设置 → 字库范围」的两个开关对应：
 *   tier 0：基本区里有分笔笔顺的 9,574 字 —— 查字、笔顺、练习全可用；
 *   tier 1：基本区全部 + 扩展 A 区（27,506 字）—— 新增字可查、可整字
 *           描红，但没有分笔几何，不能进练习；
 *   tier 2：再加扩展 B 区（70,226 字）—— 系统字体通常无字形，只可查字。
 */
export class StrokeDataLoader {
  private static instance: StrokeDataLoader | null = null;

  static get(): StrokeDataLoader {
    if (StrokeDataLoader.instance === null) {
      StrokeDataLoader.instance = new StrokeDataLoader();
    }
    return StrokeDataLoader.instance;
  }

  /** 基本区原始数组（不可变；可见字表从它筛出来） */
  private baseChars: string[] = [];
  private baseStrokeCounts: number[] = [];
  private baseHasStrokes: number[] = [];
  /** 已加载的扩展包（按包内顺序） */
  private extAChars: string[] = [];
  private extAStrokeCounts: number[] = [];
  private extBChars: string[] = [];
  private extBStrokeCounts: number[] = [];
  /** 当前可见字表（与 getStrokeCounts 平行） */
  private chars: string[] = [];
  private strokeCounts: number[] = [];
  private strokeCountMap: Map<string, number> = new Map();
  private metas: Map<string, CharMeta> = new Map();
  /** 有分笔几何数据的字；不在其中的字不能 loadChar，否则会去读不存在的分片 */
  private strokeChars: Set<string> = new Set();
  /** 扩展字来源：1 = 扩展 A，2 = 扩展 B（基本区字不进来，按 0 处理） */
  private origins: Map<string, number> = new Map();
  /** 《通用规范汉字表》级别：1 一级 / 2 二级 / 3 三级；不在表内的字不进来 */
  private tghzLevels: Map<string, number> = new Map();
  private counts: DictCounts = { base: 0, strokes: 0, extA: 0, extB: 0 };
  private extALoaded: boolean = false;
  private extBLoaded: boolean = false;
  private tier: number = 0;
  private tierTick: number = 0;
  private shards: Map<string, Map<string, CharStrokeData>> = new Map();
  /** 分片访问序，配合 LRU 淘汰 */
  private shardOrder: string[] = [];
  private indexLoaded: boolean = false;
  private indexLoading: Promise<void> | null = null;

  /** 加载基本字表；重复调用安全（并发调用共享同一个 Promise） */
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
    if (json.count !== json.chars.length || json.pinyin.length !== json.count ||
        json.pinyinSearch.length !== json.count || json.radicals.length !== json.count ||
        json.strokeCounts.length !== json.count || json.hasStrokes.length !== json.count) {
      Logger.warn(`dict.json 数组长度不一致：count=${json.count} chars=${json.chars.length} ` +
        `pinyin=${json.pinyin.length} pinyinSearch=${json.pinyinSearch.length} ` +
        `radicals=${json.radicals.length} strokeCounts=${json.strokeCounts.length} ` +
        `hasStrokes=${json.hasStrokes.length}`);
    }
    const mains: string[] = json.radicalMains ?? [];
    const sources: string = json.radicalSources ?? '';
    if (mains.length !== 0 && mains.length !== json.count) {
      Logger.warn(`dict.json 主部首数组长度异常：${mains.length} != ${json.count}`);
    }
    if (sources.length !== 0 && sources.length !== json.count) {
      Logger.warn(`dict.json 部首来源串长度异常：${sources.length} != ${json.count}`);
    }
    this.baseChars = json.chars;
    this.baseStrokeCounts = json.strokeCounts;
    this.baseHasStrokes = json.hasStrokes;
    const tghz: string = json.tghz ?? '';
    if (tghz.length !== json.chars.length) {
      Logger.warn(`dict.json 规范级别串长度异常：${tghz.length} != ${json.chars.length}`);
    }
    let withStrokes: number = 0;
    for (let i = 0; i < json.chars.length; i++) {
      const ch: string = json.chars[i];
      this.metas.set(ch, {
        pinyin: json.pinyin[i],
        pinyinSearch: json.pinyinSearch[i],
        radical: json.radicals[i],
        radicalMain: mains.length === json.count ? mains[i] : json.radicals[i],
        radicalStandard: sources.length === json.count ? sources[i] === '0' : false
      });
      this.strokeCountMap.set(ch, json.strokeCounts[i]);
      if (i < tghz.length) {
        const level: number = tghz.charCodeAt(i) - 48;
        if (level >= 1 && level <= 3) {
          this.tghzLevels.set(ch, level);
        }
      }
      if (json.hasStrokes[i] === 1) {
        this.strokeChars.add(ch);
        withStrokes++;
      }
    }
    this.counts.base = this.baseChars.length;
    this.counts.strokes = withStrokes;
    this.rebuildVisible();

    try {
      const manifestText: string = await RawFile.readText(context, 'strokes/dict-manifest.json');
      const manifest: DictManifest = JSON.parse(manifestText) as DictManifest;
      this.counts.base = manifest.base;
      this.counts.strokes = manifest.strokes;
      this.counts.extA = manifest.extA;
      this.counts.extB = manifest.extB;
    } catch (err) {
      // 老安装包或数据不完整：字数按实际加载结果算，不影响使用
      Logger.warn(`dict-manifest.json 读取失败，按实际字表计数：${(err as Error).message}`);
    }

    this.indexLoaded = true;
    Logger.info(`字表加载完成：基本区 ${this.baseChars.length} 字（分笔 ${this.strokeChars.size}），` +
      `当前可见 ${this.chars.length} 字，元数据 ${this.metas.size} 条`);
  }

  /**
   * 应用「设置 → 字库范围」的两个开关。
   * 二号包含一号：tier2 为 true 时一定加载扩展 A。只在级别变化时重建
   * 可见字表并广播 `dictTierTick`，启动时重复应用不会白刷列表。
   */
  async applyTiers(context: common.Context, tier1: boolean, tier2: boolean): Promise<void> {
    await this.ensureIndex(context);
    const level: number = tier2 ? 2 : (tier1 ? 1 : 0);
    if (level >= ORIGIN_EXT_A && !this.extALoaded) {
      await this.loadPack(context, 'strokes/dict-ext-a.json', ORIGIN_EXT_A);
    }
    if (level >= ORIGIN_EXT_B && !this.extBLoaded) {
      await this.loadPack(context, 'strokes/dict-ext-b.json', ORIGIN_EXT_B);
    }
    if (level === this.tier) {
      return;
    }
    this.tier = level;
    this.rebuildVisible();
    this.tierTick++;
    AppStorage.setOrCreate<number>(KEY_TIER_TICK, this.tierTick);
    Logger.info(`字库范围切换：级别 ${level}，可见 ${this.chars.length} 字`);
  }

  /** 读一个扩展包并入元数据/笔画数表；不碰分笔几何（扩展包没有） */
  private async loadPack(context: common.Context, file: string, tier: number): Promise<void> {
    const text: string = await RawFile.readText(context, file);
    const json: DictJson = JSON.parse(text) as DictJson;
    if (json.count !== json.chars.length || json.strokeCounts.length !== json.count ||
        json.pinyin.length !== json.count || json.pinyinSearch.length !== json.count ||
        json.radicals.length !== json.count) {
      throw new Error(`${file} 数组长度不一致（count=${json.count} chars=${json.chars.length}）`);
    }
    const tghz: string = json.tghz ?? '';
    if (tghz.length !== json.chars.length) {
      Logger.warn(`${file} 规范级别串长度异常：${tghz.length} != ${json.chars.length}`);
    }
    const mains: string[] = json.radicalMains ?? [];
    const sources: string = json.radicalSources ?? '';
    const chars: string[] = [];
    const counts: number[] = [];
    let duplicated: number = 0;
    for (let i = 0; i < json.chars.length; i++) {
      const ch: string = json.chars[i];
      if (this.metas.has(ch)) {
        // 数据管线已排除与基本区重复的字；真撞上也不能在可见表里出现两次
        duplicated++;
        continue;
      }
      this.metas.set(ch, {
        pinyin: json.pinyin[i],
        pinyinSearch: json.pinyinSearch[i],
        radical: json.radicals[i],
        radicalMain: mains.length === json.count ? mains[i] : json.radicals[i],
        radicalStandard: sources.length === json.count ? sources[i] === '0' : false
      });
      this.strokeCountMap.set(ch, json.strokeCounts[i]);
      this.origins.set(ch, tier);
      if (i < tghz.length) {
        const level: number = tghz.charCodeAt(i) - 48;
        if (level >= 1 && level <= 3) {
          this.tghzLevels.set(ch, level);
        }
      }
      chars.push(ch);
      counts.push(json.strokeCounts[i]);
    }
    if (duplicated > 0) {
      Logger.warn(`${file} 有 ${duplicated} 字与已加载字表重复，已跳过`);
    }
    if (tier === ORIGIN_EXT_A) {
      this.extAChars = chars;
      this.extAStrokeCounts = counts;
      this.extALoaded = true;
      this.counts.extA = chars.length;
      Logger.info(`扩展 A 区加载完成：${chars.length} 字`);
    } else {
      this.extBChars = chars;
      this.extBStrokeCounts = counts;
      this.extBLoaded = true;
      this.counts.extB = chars.length;
      Logger.info(`扩展 B 区加载完成：${chars.length} 字`);
    }
  }

  /** 按当前级别拼出可见字表：基本区（tier 0 只留分笔字）→ 扩展 A → 扩展 B */
  private rebuildVisible(): void {
    const chars: string[] = [];
    const counts: number[] = [];
    for (let i = 0; i < this.baseChars.length; i++) {
      if (this.tier === 0 && this.baseHasStrokes[i] !== 1) {
        continue;
      }
      chars.push(this.baseChars[i]);
      counts.push(this.baseStrokeCounts[i]);
    }
    if (this.tier >= ORIGIN_EXT_A) {
      for (let i = 0; i < this.extAChars.length; i++) {
        chars.push(this.extAChars[i]);
        counts.push(this.extAStrokeCounts[i]);
      }
    }
    if (this.tier >= ORIGIN_EXT_B) {
      for (let i = 0; i < this.extBChars.length; i++) {
        chars.push(this.extBChars[i]);
        counts.push(this.extBStrokeCounts[i]);
      }
    }
    this.chars = chars;
    this.strokeCounts = counts;
  }

  /** 当前可见字表（按级别；主 CJK 块在前，按码点升序） */
  getCharList(): string[] {
    return this.chars;
  }

  /** 与可见字表平行的笔画数数组（只读） */
  getStrokeCounts(): number[] {
    return this.strokeCounts;
  }

  /** 各级静态字数（设置页显示用，不依赖扩展包是否已加载） */
  getCounts(): DictCounts {
    return this.counts;
  }

  /** 当前字库级别：0 / 1 / 2 */
  getTier(): number {
    return this.tier;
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

  /** 这个字来自哪一级：0 = 基本区，1 = 扩展 A，2 = 扩展 B */
  getCharTier(char: string): number {
    return this.origins.get(char) ?? 0;
  }

  /** 《通用规范汉字表》级别：1 一级 / 2 二级 / 3 三级；0 = 未收入 */
  getTghzLevel(char: string): number {
    return this.tghzLevels.get(char) ?? 0;
  }

  /**
   * 系统字体是否可能没有这个字的字形。
   * 扩展 B 区实测覆盖率极低（HarmonyOS Sans SC 约 136/42,720），
   * 查字结果里出现方框是字体缺字，不是数据坏了。
   */
  mayLackGlyph(char: string): boolean {
    return this.origins.get(char) === ORIGIN_EXT_B;
  }

  /** 这个字能不能整字描红：有分笔几何，或是基本区/扩展 A 的字 */
  canTrace(char: string): boolean {
    if (this.strokeChars.has(char)) {
      return true;
    }
    if (!this.metas.has(char)) {
      return false;
    }
    return this.getCharTier(char) !== ORIGIN_EXT_B;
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
