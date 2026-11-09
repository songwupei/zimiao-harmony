import { common } from '@kit.AbilityKit';
import { Logger } from './Logger';
import { RawFile } from './RawFile';

/**
 * rawfile/strokes/variants.json 的结构。
 *
 * pairs 是全部「规范字 → 繁体形」对照，按规范字码点排序；
 * traditionalOnly 只放「繁体专用字 → 规范字」，判定在构建管线里做完：
 *   · 本身就是《通用规范汉字表》字的（乾、著、於、瞭），不算繁体专用；
 *   · 本身又是另一个规范字的简化形的（苧），也不算。
 */
interface VariantJson {
  version: number;
  count: number;
  /** 每个元素是 [规范字, 繁体形] */
  pairs: string[][];
  /** 每个元素是 [繁体专用字, 对应规范字] */
  traditionalOnly: string[][];
}

/**
 * 简繁对照加载器（单例）。
 *
 * 数据很小（约 100KB），一次全读进内存。读不到就静默降级：列表里没有
 * 「繁」角标和字形筛选，详情页不显示互链，笔顺功能不受影响。
 */
export class VariantLoader {
  private static instance: VariantLoader | null = null;

  static get(): VariantLoader {
    if (VariantLoader.instance === null) {
      VariantLoader.instance = new VariantLoader();
    }
    return VariantLoader.instance;
  }

  /** 规范字 → 繁体形（可能多个：发 → 發 / 髮） */
  private simpToTrad: Map<string, string[]> = new Map();
  /** 繁体专用字 → 规范字（只有 traditionalOnly 里的字） */
  private tradToSimp: Map<string, string> = new Map();
  /** 繁体专用字集合，角标与筛选按它判断 */
  private tradOnly: Set<string> = new Set();
  private loaded: boolean = false;
  private loading: Promise<void> | null = null;

  /** 加载简繁数据；重复调用安全（并发调用共享同一个 Promise），失败不抛 */
  async ensureLoaded(context: common.Context): Promise<void> {
    if (this.loaded) {
      return;
    }
    if (this.loading === null) {
      this.loading = this.read(context);
    }
    await this.loading;
  }

  /** 规范字的繁体形；没有则空数组 */
  traditionalForms(char: string): string[] {
    return this.simpToTrad.get(char) ?? [];
  }

  /** 繁体专用字对应的规范字；不是繁体专用字则空串 */
  simplifiedForm(char: string): string {
    return this.tradToSimp.get(char) ?? '';
  }

  /** 是否繁体专用字（列表角标、字形筛选、详情页标注都用这一个口径） */
  isTraditionalOnly(char: string): boolean {
    return this.tradOnly.has(char);
  }

  /**
   * 单字搜索的互通范围：规范字带上全部繁体形，繁体专用字带回规范字。
   * 返回数组第一项始终是原字，调用方据此把精确匹配排在最前。
   */
  family(char: string): string[] {
    const out: string[] = [char];
    if (this.tradOnly.has(char)) {
      const simp: string | undefined = this.tradToSimp.get(char);
      if (simp !== undefined && simp !== char) {
        out.push(simp);
      }
      return out;
    }
    const forms: string[] | undefined = this.simpToTrad.get(char);
    if (forms !== undefined) {
      for (const form of forms) {
        if (form !== char) {
          out.push(form);
        }
      }
    }
    return out;
  }

  private async read(context: common.Context): Promise<void> {
    try {
      const text: string = await RawFile.readText(context, 'strokes/variants.json');
      const json: VariantJson = JSON.parse(text) as VariantJson;
      if (json.count !== json.pairs.length) {
        Logger.warn(`variants.json 长度不一致：count=${json.count} pairs=${json.pairs.length}`);
      }
      const n: number = Math.min(json.count, json.pairs.length);
      for (let i = 0; i < n; i++) {
        const pair: string[] = json.pairs[i];
        if (pair.length !== 2 || pair[0].length === 0 || pair[1].length === 0) {
          Logger.warn(`variants.json 第 ${i + 1} 条格式异常，已跳过`);
          continue;
        }
        const simp: string = pair[0];
        const trad: string = pair[1];
        let forms: string[] | undefined = this.simpToTrad.get(simp);
        if (forms === undefined) {
          forms = [];
          this.simpToTrad.set(simp, forms);
        }
        if (forms.indexOf(trad) < 0) {
          forms.push(trad);
        }
      }
      const extras: string[][] = json.traditionalOnly ?? [];
      for (const pair of extras) {
        if (pair.length !== 2 || pair[0].length === 0 || pair[1].length === 0) {
          continue;
        }
        this.tradOnly.add(pair[0]);
        if (!this.tradToSimp.has(pair[0])) {
          this.tradToSimp.set(pair[0], pair[1]);
        }
      }
      this.loaded = true;
      Logger.info(`简繁对照加载完成：${this.simpToTrad.size} 个规范字，` +
        `${this.tradOnly.size} 个繁体专用字`);
    } catch (err) {
      // rawfile 缺失或 JSON 损坏：当作没有简繁数据，笔画/字义照常
      Logger.warn(`简繁对照数据加载失败，本次运行不显示繁体标注：${(err as Error).message}`);
      this.loaded = true;
    }
  }
}
