import { common } from '@kit.AbilityKit';
import { Logger } from './Logger';
import { RawFile } from './RawFile';
import { VariantEntry, VariantIndex } from './VariantIndex';
import { TraditionalIndex, TraditionalLibrary } from './TraditionalIndex';

interface RegionJson {
  version: number;
  generated: string;
  source: string;
  count: number;
  entries: VariantEntry[];
  twOnly: Object[];
}

/**
 * 1.4.0 简繁数据单例：variants-region.json + traditional-library.json。
 *
 * 读取失败时 newData=false，页面回退到旧的 VariantLoader/variants.json；
 * 不因为新数据缺失而白屏。
 */
export class VariantStore {
  private static instance: VariantStore | null = null;

  static get(): VariantStore {
    if (VariantStore.instance === null) {
      VariantStore.instance = new VariantStore();
    }
    return VariantStore.instance;
  }

  private index: VariantIndex | null = null;
  private traditional: TraditionalIndex | null = null;
  private newData: boolean = false;
  private loaded: boolean = false;
  private loading: Promise<void> | null = null;

  async ensureLoaded(context: common.Context): Promise<void> {
    if (this.loaded) {
      return;
    }
    if (this.loading === null) {
      this.loading = this.load(context);
    }
    await this.loading;
  }

  private async load(context: common.Context): Promise<void> {
    try {
      const regionText: string = await RawFile.readText(context, 'strokes/variants-region.json');
      const region: RegionJson = JSON.parse(regionText) as RegionJson;
      this.index = new VariantIndex(region.entries);
      const libraryText: string = await RawFile.readText(context, 'strokes/traditional-library.json');
      const library: TraditionalLibrary = JSON.parse(libraryText) as TraditionalLibrary;
      this.traditional = new TraditionalIndex(library);
      this.newData = true;
      Logger.info(`1.4.0 简繁数据加载完成：${region.entries.length} 规范字关系，` +
        `${library.count} 繁体/异体`);
    } catch (err) {
      this.newData = false;
      Logger.warn(`1.4.0 简繁数据加载失败，回退旧 variants.json：${(err as Error).message}`);
    }
    this.loaded = true;
  }

  hasNewData(): boolean {
    return this.newData;
  }

  getIndex(): VariantIndex | undefined {
    return this.index ?? undefined;
  }

  getTraditional(): TraditionalIndex | undefined {
    return this.traditional ?? undefined;
  }
}
